import '../agents/status_line.dart';

/// What one tool did in this project, for the insights panel.
class AgentStats {
  /// Finished runs (quests and follow-ups).
  int runs = 0;

  /// Tokens across all runs, as the tool reported them.
  int totalTokens = 0;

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
