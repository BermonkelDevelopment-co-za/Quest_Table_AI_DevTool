/// The status every role must end its reply with (see config/roles/_common.yaml).
enum RoleStatus { done, needsFix, blocked }

final _statusLine = RegExp(r'^STATUS: (DONE|NEEDS_FIX|BLOCKED)$');

/// Reads the role's status from the last non-empty line of its final reply.
/// Returns null when the line is missing or malformed, which the app treats
/// as "not done".
RoleStatus? parseStatusLine(String reply) {
  final lines = reply
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty);
  if (lines.isEmpty) return null;

  final match = _statusLine.firstMatch(lines.last);
  return switch (match?.group(1)) {
    'DONE' => RoleStatus.done,
    'NEEDS_FIX' => RoleStatus.needsFix,
    'BLOCKED' => RoleStatus.blocked,
    _ => null,
  };
}

/// [reply] without its final STATUS line and QUESTION/OPTION lines, for
/// showing in the chat (the badge and the answer card show those).
String withoutStatusLine(String reply) {
  final lines = reply
      .trimRight()
      .split(RegExp(r'\r?\n'))
      .where((line) => !AgentQuestion.isMarker(line))
      .toList();
  if (lines.isNotEmpty && _statusLine.hasMatch(lines.last.trim())) {
    lines.removeLast();
  }
  return lines.join('\n').trimRight();
}

/// A decision an agent needs from Bernard, written at the end of its reply
/// (see config/roles/_common.yaml):
///
///     QUESTION: Which storage should the app use?
///     OPTION: sqflite (recommended)
///     OPTION: shared_preferences
///     STATUS: BLOCKED
class AgentQuestion {
  const AgentQuestion(this.text, this.options);

  final String text;

  /// The answers to offer as buttons; may be empty (then only typing works).
  final List<String> options;

  static final _question = RegExp(r'^QUESTION:\s*(.+)$');
  static final _option = RegExp(r'^OPTION:\s*(.+)$');

  /// The question in [reply], or null when there is none.
  static AgentQuestion? parse(String reply) {
    String? text;
    final options = <String>[];
    for (final raw in reply.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (_question.firstMatch(line)?.group(1) case final q?) text = q.trim();
      if (_option.firstMatch(line)?.group(1) case final o?) {
        options.add(o.trim());
      }
    }
    return text == null ? null : AgentQuestion(text, options);
  }

  /// Whether [line] is one of the QUESTION/OPTION lines (hidden in the chat;
  /// the answer card shows them).
  static bool isMarker(String line) =>
      _question.hasMatch(line.trim()) || _option.hasMatch(line.trim());
}

/// Issues a tester found, one per line anywhere in its reply (see
/// config/roles/qa.yaml); the app puts them on the board's Issues panel:
///
///     ISSUE: Login button does nothing offline | lib/auth/login.dart:42, test/auth/login_test.dart fails
List<({String title, String text})> parseIssues(String reply) => [
  for (final raw in reply.split(RegExp(r'\r?\n')))
    if (_issue.firstMatch(raw.trim())?.group(1) case final body?)
      (
        title: body.split('|').first.trim(),
        text: body.contains('|')
            ? body.substring(body.indexOf('|') + 1).trim()
            : '',
      ),
];

final _issue = RegExp(r'^ISSUE:\s*(.+)$');
