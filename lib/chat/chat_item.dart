import '../agents/agent_event.dart';
import '../agents/status_line.dart';

/// The two tools that can play a role.
enum AgentTool {
  codex('Codex'),
  claude('Claude');

  const AgentTool(this.label);

  final String label;

  AgentTool get other => this == codex ? claude : codex;
}

/// Who is talking: a tool playing a role, usually as a named character
/// (e.g. Codey, the Codex Developer).
class Speaker {
  const Speaker({
    required this.tool,
    required this.name,
    required this.role,
    this.avatar,
  });

  final AgentTool tool;

  /// The character's name, or the tool's name when the role has none.
  final String name;
  final String role;

  /// Asset path of the avatar, if the character has one.
  final String? avatar;
}

/// One entry in the chat list.
sealed class ChatItem {
  const ChatItem();
}

/// What Bernard typed.
class UserPrompt extends ChatItem {
  const UserPrompt({required this.text, required this.agent});

  final String text;
  final AgentTool agent;
}

/// Text an agent wrote (Markdown).
class AgentReply extends ChatItem {
  const AgentReply({required this.speaker, required this.text});

  final Speaker speaker;
  final String text;

  AgentTool get agent => speaker.tool;
}

/// Consecutive tool calls, shown as one collapsible row like
/// "Read 2 files, ran a command".
class StepGroup extends ChatItem {
  StepGroup({required this.speaker});

  final Speaker speaker;
  final List<AgentStep> steps = [];

  AgentTool get agent => speaker.tool;

  bool get isRunning => steps.any((step) => step.isRunning);
}

/// One tool call and, once it arrives, its result.
class AgentStep {
  AgentStep(this.use);

  final ToolUse use;
  ToolResult? result;

  bool get isRunning => result == null;
  bool get failed => result?.isError ?? false;
}

/// The quest moved from one character to another.
class HandoverNote extends ChatItem {
  const HandoverNote({
    required this.from,
    required this.to,
    required this.reason,
  });

  final Speaker from;
  final Speaker to;
  final String reason;
}

/// A short line from the app itself, not from an agent.
class SystemNote extends ChatItem {
  const SystemNote(this.text);

  final String text;
}

/// The end of a run: tokens used and the role's STATUS line.
class RunSummary extends ChatItem {
  const RunSummary({
    required this.speaker,
    required this.isError,
    required this.usage,
    this.status,
    this.errorText,
  });

  final Speaker speaker;
  final bool isError;
  final TokenUsage usage;

  AgentTool get agent => speaker.tool;

  /// Null when the reply had no valid STATUS line.
  final RoleStatus? status;

  /// Only set for a failed run whose message wasn't already shown as a reply.
  final String? errorText;
}

/// Shown above the composer while a tool is out of usage.
class LimitNotice {
  const LimitNotice({required this.agent, this.resetsAt});

  final AgentTool agent;
  final DateTime? resetsAt;
}
