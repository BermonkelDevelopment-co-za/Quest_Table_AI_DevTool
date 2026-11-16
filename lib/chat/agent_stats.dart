import '../agents/status_line.dart';

/// What one tool did in the current quest, for the insights panel. These
/// per-quest numbers are the baseline for measuring optimizations later.
class AgentStats {
  /// Finished runs (quests and follow-ups).
  int runs = 0;

  /// Runs that ended in an error (limit, crash, stop).
  int failedRuns = 0;

  /// Tokens across all runs, as the tool reported them.
  int totalTokens = 0;

  /// New input tokens (not from the cache).
  int inputTokens = 0;

  /// Input tokens read from or written to the prompt cache.
  int cachedTokens = 0;
  int outputTokens = 0;

  /// Tool calls (reads, edits, commands…).
  int toolCalls = 0;

  /// Tool calls that edited or created files (Edit, Write, Codex file changes).
  int fileEdits = 0;

  /// Of those, calls to Quest Graph's MCP tools.
  int graphCalls = 0;

  /// Runs where the app gave the agent Quest Graph's related files up front.
  int graphContexts = 0;

  /// Ponytail level of the latest run ("full", "off", "not installed"…).
  String? ponytail;

  /// Time spent in runs.
  int durationMs = 0;

  /// Context used by the latest model call, when the tool reports it.
  int? contextTokens;

  /// The model's context window, when the tool reports it.
  int? contextWindow;

  String? model;
  String? sessionId;

  /// Files the tool created or edited, newest last, as the tool named them.
  final Set<String> outputs = {};

  bool? lastFailed;
  RoleStatus? lastStatus;

  /// Share of the context window in use (0–100), or null when unknown.
  double? get contextPercent {
    final used = contextTokens;
    final window = contextWindow;
    if (used == null || window == null || window <= 0) return null;
    return used / window * 100;
  }
}
