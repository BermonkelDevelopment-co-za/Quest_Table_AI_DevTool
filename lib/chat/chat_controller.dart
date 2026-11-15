import 'package:flutter/foundation.dart';

import '../agents/agent_event.dart';
import '../agents/status_line.dart';
import 'chat_item.dart';

/// Holds the chat for one project and turns agent events into chat items.
/// Both tools feed the same chat, so a handover continues in the same window.
class ChatController extends ChangeNotifier {
  ChatController({this.role = 'Developer', this.isPreview = false});

  /// The role the agents play in this chat.
  final String role;

  /// True while the chat shows sample data instead of real runs.
  final bool isPreview;

  final List<ChatItem> _items = [];
  List<ChatItem> get items => List.unmodifiable(_items);

  AgentTool _activeAgent = AgentTool.codex;
  AgentTool get activeAgent => _activeAgent;

  bool _isRunning = false;
  bool get isRunning => _isRunning;

  LimitNotice? _limitNotice;
  LimitNotice? get limitNotice => _limitNotice;

  final Map<AgentTool, double?> _usagePercent = {};

  /// The latest known usage for [tool], or null when unknown.
  double? usagePercent(AgentTool tool) => _usagePercent[tool];

  void setUsagePercent(AgentTool tool, double? percent) {
    _usagePercent[tool] = percent;
    notifyListeners();
  }

  void selectAgent(AgentTool agent) {
    if (agent == _activeAgent) return;
    _activeAgent = agent;
    notifyListeners();
  }

  void addPrompt(String text) {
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
    _items.add(HandoverNote(from: from, to: to, reason: reason));
    _activeAgent = to;
    if (_limitNotice?.agent == from) _limitNotice = null;
    notifyListeners();
  }

  void dismissLimitNotice() {
    _limitNotice = null;
    notifyListeners();
  }

  /// Adds one event from [agent]'s run to the chat.
  void applyEvent(AgentTool agent, AgentEvent event) {
    switch (event) {
      case SessionStarted():
        _isRunning = true;
      case AssistantText(:final text):
        _items.add(AgentReply(agent: agent, text: text));
      case ToolUse():
        _currentStepGroup(agent).steps.add(AgentStep(event));
      case ToolResult():
        _findStep(event.toolUseId)?.result = event;
      case RateLimitStatus():
        if (event.isLimited) {
          _limitNotice = LimitNotice(agent: agent, resetsAt: event.resetsAt);
        } else if (_limitNotice?.agent == agent) {
          _limitNotice = null;
        }
      case RunFinished():
        _isRunning = false;
        _items.add(_summary(agent, event));
    }
    notifyListeners();
  }

  /// Tool calls that follow each other go into one group.
  StepGroup _currentStepGroup(AgentTool agent) {
    final last = _items.isEmpty ? null : _items.last;
    if (last is StepGroup && last.agent == agent) return last;
    final group = StepGroup(agent: agent);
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

  RunSummary _summary(AgentTool agent, RunFinished event) {
    final last = _items.isEmpty ? null : _items.last;
    final alreadyShown = last is AgentReply && last.text == event.text;
    return RunSummary(
      agent: agent,
      role: role,
      isError: event.isError,
      usage: event.usage,
      status: event.isError ? null : parseStatusLine(event.text),
      errorText: event.isError && !alreadyShown ? event.text : null,
    );
  }
}
