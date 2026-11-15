import 'package:flutter/foundation.dart';

import '../agents/agent_event.dart';
import '../agents/status_line.dart';
import '../roles/role_config.dart';
import 'chat_item.dart';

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

  LimitNotice? _limitNotice;
  LimitNotice? get limitNotice => _limitNotice;

  final Map<AgentTool, double?> _usagePercent = {};

  /// The latest known usage for [tool], or null when unknown.
  double? usagePercent(AgentTool tool) => _usagePercent[tool];

  void setUsagePercent(AgentTool tool, double? percent) {
    _usagePercent[tool] = percent;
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
    if (_limitNotice?.agent == from) _limitNotice = null;
    notifyListeners();
  }

  void dismissLimitNotice() {
    _limitNotice = null;
    notifyListeners();
  }

  /// Adds one event from [agent]'s run to the chat, as the character that
  /// tool plays in the current role.
  void applyEvent(AgentTool agent, AgentEvent event) {
    final speaker = _role.speaker(agent);
    switch (event) {
      case SessionStarted():
        _isRunning = true;
      case AssistantText(:final text):
        _items.add(AgentReply(speaker: speaker, text: text));
      case ToolUse():
        _currentStepGroup(speaker).steps.add(AgentStep(event));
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
        _items.add(_summary(speaker, event));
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
