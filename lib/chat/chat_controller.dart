import 'package:flutter/foundation.dart';

import '../agents/agent_event.dart';
import '../agents/status_line.dart';
import '../roles/role_config.dart';
import 'agent_stats.dart';
import 'chat_item.dart';
import 'plan.dart';
import 'step_labels.dart';

/// Holds the chat for one project and turns agent events into chat items.
/// Both tools feed the same chat, so a handover continues in the same window.
class ChatController extends ChangeNotifier {
  ChatController({RoleConfig role = RoleConfig.basic, this.isPreview = false})
    : _role = role,
      _activeAgent = role.order.first;

  /// True while the chat shows sample data instead of real runs.
  final bool isPreview;

  RoleConfig _role;

  /// The role the agents currently play in this chat.
  RoleConfig get role => _role;

  final List<ChatItem> _items = [];
  List<ChatItem> get items => List.unmodifiable(_items);

  AgentTool _activeAgent;
  AgentTool get activeAgent => _activeAgent;

  /// Who the active tool is in the current role, e.g. Codey.
  Speaker get activeSpeaker => _role.speaker(_activeAgent);

  bool _isRunning = false;
  bool get isRunning => _isRunning;

  /// The running agent's own step list (empty when it keeps none).
  final AgentPlan plan = AgentPlan();

  /// A decision the last reply asked Bernard for, shown with answer buttons.
  AgentQuestion? get question => _question;
  AgentQuestion? _question;

  void dismissQuestion() {
    _question = null;
    notifyListeners();
  }

  LimitNotice? _limitNotice;
  LimitNotice? get limitNotice => _limitNotice;

  final Map<AgentTool, double?> _usagePercent = {};
  final Map<AgentTool, String?> _usageResets = {};
  final Map<AgentTool, AgentStats> _stats = {};

  /// The latest known usage for [tool], or null when unknown.
  double? usagePercent(AgentTool tool) => _usagePercent[tool];

  /// When [tool]'s usage window resets, as text, or null when unknown.
  String? usageResets(AgentTool tool) => _usageResets[tool];

  void setUsagePercent(AgentTool tool, double? percent, {String? resets}) {
    _usagePercent[tool] = percent;
    _usageResets[tool] = resets;
    notifyListeners();
  }

  /// What [tool] did in this chat: runs, tokens, context, outputs.
  AgentStats stats(AgentTool tool) => _stats.putIfAbsent(tool, AgentStats.new);

  /// Forgets the stats, e.g. when another project is opened.
  void resetStats() {
    _stats.clear();
    notifyListeners();
  }

  /// Empties the chat for a new or reopened quest. Usage stays: it belongs
  /// to the tools, not to a quest.
  void clear() {
    plan.clear();
    _question = null;
    _items.clear();
    _stats.clear();
    _handovers = 0;
    _limitNotice = null;
    _isRunning = false;
    notifyListeners();
  }

  /// After replaying a saved quest: nothing is running any more, and an old
  /// usage-limit notice is out of date.
  void finishReplay() {
    plan.clear();
    _isRunning = false;
    _limitNotice = null;
    notifyListeners();
  }

  /// Switches the role; the role's first tool becomes active.
  void setRole(RoleConfig role) {
    if (identical(role, _role)) return;
    _role = role;
    _activeAgent = role.order.first;
    notifyListeners();
  }

  /// Only tools that play the current role can be chosen.
  void selectAgent(AgentTool agent) {
    if (agent == _activeAgent || !_role.order.contains(agent)) return;
    _activeAgent = agent;
    notifyListeners();
  }

  void addPrompt(String text) {
    plan.clear(); // a new message starts a new list
    _question = null; // ...and answers (or replaces) the question
    _items.add(UserPrompt(text: text, agent: _activeAgent));
    notifyListeners();
  }

  void addSystemNote(String text) {
    _items.add(SystemNote(text));
    notifyListeners();
  }

  /// Records a handover and makes [to] the active tool. A limit notice for
  /// [from] is cleared, because the handover is the answer to it; the usage
  /// bar in the header still shows that tool is out.
  void handOver({
    required AgentTool from,
    required AgentTool to,
    required String reason,
  }) {
    _items.add(
      HandoverNote(
        from: _role.speaker(from),
        to: _role.speaker(to),
        reason: reason,
      ),
    );
    _activeAgent = to;
    _handovers += 1;
    if (_limitNotice?.agent == from) _limitNotice = null;
    notifyListeners();
  }

  int _handovers = 0;

  /// Handovers in the current quest.
  int get handovers => _handovers;

  void dismissLimitNotice() {
    _limitNotice = null;
    notifyListeners();
  }

  /// Adds one event from [agent]'s run to the chat, as the character that
  /// tool plays in the current role.
  void applyEvent(AgentTool agent, AgentEvent event) {
    final speaker = _role.speaker(agent);
    final stats = this.stats(agent);
    switch (event) {
      case SessionStarted():
        _isRunning = true;
        stats.sessionId = event.sessionId;
        if (event.model != null) stats.model = event.model;
      case AssistantText(:final text):
        _items.add(AgentReply(speaker: speaker, text: text));
      case ToolUse() when plan.use(event):
        break; // the step list, shown above the prompt bar
      case ToolResult() when plan.result(event):
        break;
      case ToolUse():
        final step = AgentStep(event);
        _currentStepGroup(speaker).steps.add(step);
        stats.toolCalls += 1;
        if (event.name.startsWith('mcp__quest_graph')) stats.graphCalls += 1;
        if (editedPaths(step).isNotEmpty) stats.fileEdits += 1;
        for (final path in editedPaths(step)) {
          stats.outputs
            ..remove(path)
            ..add(path);
        }
      case ToolResult():
        _findStep(event.toolUseId)?.result = event;
      case ContextSnapshot(:final tokens):
        stats.contextTokens = tokens;
        if (event.window != null) stats.contextWindow = event.window;
      case RateLimitStatus():
        if (event.isLimited) {
          _limitNotice = LimitNotice(agent: agent, resetsAt: event.resetsAt);
          if (event.resetsAt case final resets?) {
            _usageResets[agent] = formatResetTime(resets);
          }
        } else if (_limitNotice?.agent == agent) {
          _limitNotice = null;
        }
      case RunFinished():
        _isRunning = false;
        _question = event.isError ? null : AgentQuestion.parse(event.text);
        final summary = _summary(speaker, event);
        _items.add(summary);
        stats
          ..runs += 1
          ..failedRuns += event.isError ? 1 : 0
          ..totalTokens += event.usage.total
          ..inputTokens += event.usage.inputTokens
          ..cachedTokens +=
              event.usage.cacheReadTokens + event.usage.cacheWriteTokens
          ..outputTokens += event.usage.outputTokens
          ..durationMs += event.durationMs ?? 0
          ..lastFailed = event.isError
          ..lastStatus = summary.status;
        if (event.contextWindow != null) {
          stats.contextWindow = event.contextWindow;
        }
    }
    notifyListeners();
  }

  /// Tool calls that follow each other go into one group.
  StepGroup _currentStepGroup(Speaker speaker) {
    final last = _items.isEmpty ? null : _items.last;
    if (last is StepGroup &&
        last.agent == speaker.tool &&
        last.speaker.role == speaker.role) {
      return last;
    }
    final group = StepGroup(speaker: speaker);
    _items.add(group);
    return group;
  }

  AgentStep? _findStep(String toolUseId) {
    for (final item in _items.reversed) {
      if (item is! StepGroup) continue;
      for (final step in item.steps) {
        if (step.use.id == toolUseId) return step;
      }
    }
    return null;
  }

  RunSummary _summary(Speaker speaker, RunFinished event) {
    final last = _items.isEmpty ? null : _items.last;
    final alreadyShown = last is AgentReply && last.text == event.text;
    return RunSummary(
      speaker: speaker,
      isError: event.isError,
      usage: event.usage,
      status: event.isError ? null : parseStatusLine(event.text),
      errorText: event.isError && !alreadyShown ? event.text : null,
    );
  }
}
