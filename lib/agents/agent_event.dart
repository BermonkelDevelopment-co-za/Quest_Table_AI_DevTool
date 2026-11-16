/// Events from one agent run, independent of which tool (Claude Code or Codex)
/// produced them. Each tool has its own parser that turns its JSON output into
/// these events, so the UI and the handover logic only deal with one format.
sealed class AgentEvent {
  const AgentEvent();
}

/// The run started. [sessionId] is what `--resume` needs to continue it.
class SessionStarted extends AgentEvent {
  const SessionStarted({required this.sessionId, this.model});

  final String sessionId;
  final String? model;
}

/// Text the agent wrote (Markdown).
class AssistantText extends AgentEvent {
  const AssistantText(this.text);

  final String text;
}

/// The agent called a tool, for example reading a file or running a command.
class ToolUse extends AgentEvent {
  const ToolUse({required this.id, required this.name, required this.input});

  final String id;
  final String name;
  final Map<String, dynamic> input;
}

/// The result of a [ToolUse], matched by [toolUseId].
class ToolResult extends AgentEvent {
  const ToolResult({
    required this.toolUseId,
    required this.content,
    required this.isError,
  });

  final String toolUseId;
  final String content;
  final bool isError;
}

/// The tool's rate-limit state during a run. Says whether the run may continue
/// and when the window resets, but carries no percentage (see the usage report
/// parsers for that).
class RateLimitStatus extends AgentEvent {
  const RateLimitStatus({required this.status, this.resetsAt, this.windowType});

  /// As reported by the tool, e.g. `allowed`.
  final String status;
  final DateTime? resetsAt;

  /// e.g. `five_hour`.
  final String? windowType;

  /// Only `allowed` has been seen in real output so far; any status that
  /// doesn't start with `allowed` is treated as limited.
  bool get isLimited => !status.startsWith('allowed');
}

/// How much of the context window the latest model call used (Claude:
/// input plus cached tokens of its newest message).
class ContextSnapshot extends AgentEvent {
  const ContextSnapshot(this.tokens, {this.window});

  final int tokens;
  final int? window;
}

/// The run ended. Check [isError]: a failed Claude run can still report
/// `subtype: "success"`.
class RunFinished extends AgentEvent {
  const RunFinished({
    required this.isError,
    required this.text,
    required this.usage,
    this.costUsd,
    this.sessionId,
    this.contextWindow,
    this.durationMs,
  });

  final bool isError;

  /// The final reply, or the error message when [isError] is true.
  final String text;
  final TokenUsage usage;

  /// The tool's own cost estimate for the run (Claude only).
  final double? costUsd;
  final String? sessionId;

  /// The model's context window in tokens (Claude only).
  final int? contextWindow;

  /// How long the run took. Claude reports it; otherwise the runner measures
  /// wall-clock time.
  final int? durationMs;

  /// The same result with [durationMs] filled in.
  RunFinished withDuration(int ms) => RunFinished(
    isError: isError,
    text: text,
    usage: usage,
    costUsd: costUsd,
    sessionId: sessionId,
    contextWindow: contextWindow,
    durationMs: ms,
  );
}

/// Token counts for a run.
class TokenUsage {
  const TokenUsage({
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.cacheReadTokens = 0,
    this.cacheWriteTokens = 0,
  });

  static const zero = TokenUsage();

  final int inputTokens;
  final int outputTokens;
  final int cacheReadTokens;
  final int cacheWriteTokens;

  int get total =>
      inputTokens + outputTokens + cacheReadTokens + cacheWriteTokens;
}
