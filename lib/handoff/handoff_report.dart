/// The handoff Quest Table writes itself when one agent passes a quest to
/// another: what the next agent needs, from facts the app already has.
class HandoffReport {
  const HandoffReport({
    required this.project,
    required this.questTitle,
    required this.from,
    required this.to,
    required this.reason,
    required this.objective,
    required this.time,
    this.questId,
    this.lastReply,
    this.lastStatus,
    this.changedFiles = const [],
    this.branch,
    this.gitStatus,
    this.diffStat,
    this.lastCheck,
  });

  final String project;
  final String? questId;
  final String questTitle;

  /// e.g. "Codey (Codex)".
  final String from;
  final String to;
  final String reason;

  /// The quest as Bernard wrote it.
  final String objective;
  final DateTime time;

  /// The previous agent's latest reply, shortened.
  final String? lastReply;

  /// Its STATUS line, or a note that there wasn't one.
  final String? lastStatus;

  /// Files the previous agent created or edited in this quest.
  final List<String> changedFiles;

  final String? branch;

  /// `git status --short`, `git diff --stat`.
  final String? gitStatus;
  final String? diffStat;

  /// The last test or analyze command the agent ran, and how it went.
  final String? lastCheck;

  static const maxReply = 1500;

  String toMarkdown() {
    // Keeps leading spaces: in `git status --short` they carry meaning.
    String code(String? text) => text == null || text.trim().isEmpty
        ? '_none_'
        : '```\n${text.replaceAll(RegExp(r'^\n+'), '').trimRight()}\n```';
    final reply = lastReply?.trim();
    return [
      '## Quest Table handoff (automatic)',
      '- Project: $project',
      '- Quest: $questTitle${questId == null ? '' : ' (`$questId`)'}',
      '- From: $from → To: $to',
      '- Why: $reason',
      '- When: ${_stamp(time)}',
      '',
      '### Objective',
      objective.trim(),
      '',
      '### Where the previous agent stopped',
      '- Last status: ${lastStatus ?? 'no STATUS line'}',
      '- Last check: ${lastCheck ?? 'no test or analyze command in this quest'}',
      if (reply != null && reply.isNotEmpty) ...[
        '- Latest reply:',
        '',
        reply.length > maxReply
            ? '> ${reply.substring(0, maxReply).replaceAll('\n', '\n> ')}…'
            : '> ${reply.replaceAll('\n', '\n> ')}',
      ],
      '',
      '### Files changed in this quest',
      if (changedFiles.isEmpty) '_none recorded_',
      for (final file in changedFiles) '- `$file`',
      '',
      '### Git',
      '- Branch: ${branch ?? 'unknown'}',
      '',
      'Status (`git status --short`):',
      code(gitStatus),
      '',
      'Diff (`git diff --stat`):',
      code(diffStat),
      '',
      '### Next',
      '1. Read the rest of HANDOFF.md and check the files above with `git diff`.',
      '2. Continue the objective from where the previous agent stopped.',
      '3. Run the project\'s checks (see AGENTS.md) before finishing.',
    ].join('\n');
  }

  static String _stamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }
}

const _start = '<!-- quest-table:handoff:start -->';
const _end = '<!-- quest-table:handoff:end -->';

/// Puts [section] into a HANDOFF.md, replacing the app's previous section
/// and keeping everything the agents wrote. A new section goes right after
/// the file's first heading, or at the top.
String withHandoffSection(String? existing, String section) {
  final block = '$_start\n$section\n$_end';
  final text = existing ?? '';
  final start = text.indexOf(_start);
  final end = text.indexOf(_end);
  if (start >= 0 && end > start) {
    return text.replaceRange(start, end + _end.length, block);
  }
  if (text.trim().isEmpty) return '# Handoff\n\n$block\n';
  final lines = text.split('\n');
  final heading = lines.indexWhere((line) => line.startsWith('# '));
  if (heading < 0) return '$block\n\n$text';
  lines.insert(heading + 1, '\n$block\n');
  return lines.join('\n');
}
