/// One usage window from Claude's `/usage` report, for example
/// "Current session: 20% used · resets Nov 16, 1:39am (Africa/Johannesburg)".
class UsageWindow {
  const UsageWindow({
    required this.label,
    required this.percentUsed,
    this.resetsText,
  });

  /// e.g. "Current session" or "Current week (all models)".
  final String label;
  final double percentUsed;

  /// The reset time exactly as Claude wrote it. Kept as text because the
  /// report uses a human-readable local time, not a timestamp.
  final String? resetsText;
}

/// The percentages from `claude -p "/usage"`. That command is answered locally
/// (no model call, zero tokens) and returns plain text in the result event.
///
/// The text format isn't a stable API, so [parse] reads it loosely and returns
/// null when it finds nothing; the UI should then show "unknown" rather than a
/// wrong number.
class ClaudeUsageReport {
  const ClaudeUsageReport(this.windows);

  final List<UsageWindow> windows;

  static final _windowLine = RegExp(
    r'^\s*(Current [^:\n]+):\s*(\d+(?:\.\d+)?)\s*%\s*used'
    r'(?:\s*[^\w\s]\s*resets\s+(.+?))?\s*$',
    multiLine: true,
    caseSensitive: false,
  );

  static ClaudeUsageReport? parse(String text) {
    final windows = [
      for (final match in _windowLine.allMatches(text))
        UsageWindow(
          label: match.group(1)!.trim(),
          percentUsed: double.parse(match.group(2)!),
          resetsText: match.group(3)?.trim(),
        ),
    ];
    return windows.isEmpty ? null : ClaudeUsageReport(windows);
  }

  /// The 5-hour session window: the one that runs out first.
  UsageWindow? get session => _find('session');

  /// The weekly window across all models.
  UsageWindow? get weekAllModels => _find('week (all');

  UsageWindow? _find(String labelPart) {
    for (final window in windows) {
      if (window.label.toLowerCase().contains(labelPart)) return window;
    }
    return null;
  }
}
