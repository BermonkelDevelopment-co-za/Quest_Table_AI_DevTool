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

/// [reply] without its final STATUS line, for showing in the chat (the
/// status badge under the reply already says it).
String withoutStatusLine(String reply) {
  final lines = reply.trimRight().split(RegExp(r'\r?\n'));
  if (lines.isNotEmpty && _statusLine.hasMatch(lines.last.trim())) {
    lines.removeLast();
  }
  return lines.join('\n').trimRight();
}
