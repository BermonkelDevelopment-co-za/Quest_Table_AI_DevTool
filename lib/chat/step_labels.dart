import 'chat_item.dart';

/// What kind of work a tool call did. Covers Claude Code's tool names and
/// Codex's item types (`command`, `file_change`).
enum StepKind { read, edit, command, web, other }

StepKind stepKind(AgentStep step) => switch (step.use.name) {
  'Read' || 'Glob' || 'Grep' || 'LS' => StepKind.read,
  'Edit' ||
  'MultiEdit' ||
  'Write' ||
  'NotebookEdit' ||
  'file_change' => StepKind.edit,
  'Bash' || 'PowerShell' || 'command' => StepKind.command,
  'WebSearch' || 'WebFetch' => StepKind.web,
  _ => StepKind.other,
};

/// One line for a collapsed group, e.g. "Read 2 files, ran a command".
String summarizeSteps(List<AgentStep> steps) {
  final counts = <StepKind, int>{};
  for (final step in steps) {
    counts.update(stepKind(step), (n) => n + 1, ifAbsent: () => 1);
  }

  String plural(int n, String one, String many) => n == 1 ? one : many;
  final parts = [
    for (final MapEntry(key: kind, value: n) in counts.entries)
      switch (kind) {
        StepKind.read => 'read ${plural(n, 'a file', '$n files')}',
        StepKind.edit => 'edited ${plural(n, 'a file', '$n files')}',
        StepKind.command => 'ran ${plural(n, 'a command', '$n commands')}',
        StepKind.web => 'searched the web',
        StepKind.other => 'used ${plural(n, 'a tool', '$n tools')}',
      },
  ];
  if (parts.isEmpty) return '';
  final text = parts.join(', ');
  return text[0].toUpperCase() + text.substring(1);
}

/// The line for a single step inside an expanded group.
String stepTitle(AgentStep step) {
  final input = step.use.input;
  String? field(String key) {
    final value = input[key];
    return value is String && value.isNotEmpty ? value : null;
  }

  return switch (step.use.name) {
    'Bash' || 'PowerShell' || 'command' => field('command') ?? 'Ran a command',
    'Read' => 'Read ${field('file_path') ?? 'a file'}',
    'Edit' || 'MultiEdit' => 'Edited ${field('file_path') ?? 'a file'}',
    'Write' => 'Wrote ${field('file_path') ?? 'a file'}',
    'Glob' || 'Grep' => 'Searched for ${field('pattern') ?? 'files'}',
    'WebSearch' => 'Searched the web for ${field('query') ?? '…'}',
    'WebFetch' => 'Fetched ${field('url') ?? 'a page'}',
    'file_change' => 'Changed ${_changedPaths(input['changes'])}',
    final name => name,
  };
}

String _changedPaths(Object? changes) {
  if (changes is! List) return 'files';
  final paths = [
    for (final change in changes)
      if (change is Map && change['path'] is String) change['path'] as String,
  ];
  return paths.isEmpty ? 'files' : paths.join(', ');
}

/// The files a step created or changed, as the tool named them.
List<String> editedPaths(AgentStep step) {
  final input = step.use.input;
  return switch (step.use.name) {
    'Edit' ||
    'MultiEdit' ||
    'Write' => [if (input['file_path'] case final String path) path],
    'NotebookEdit' => [if (input['notebook_path'] case final String path) path],
    'file_change' => [
      if (input['changes'] case final List changes)
        for (final change in changes)
          if (change case {'path': final String path}) path,
    ],
    _ => const [],
  };
}

/// Lines added and removed by the edits in [steps], from what the tool calls
/// themselves contain (Claude's Edit/Write). Codex file changes carry no line
/// counts, so they add nothing here.
({int added, int removed}) lineChanges(List<AgentStep> steps) {
  var added = 0;
  var removed = 0;
  int lines(Object? text) =>
      text is String && text.isNotEmpty ? '\n'.allMatches(text).length + 1 : 0;

  for (final step in steps) {
    final input = step.use.input;
    switch (step.use.name) {
      case 'Edit':
        added += lines(input['new_string']);
        removed += lines(input['old_string']);
      case 'MultiEdit':
        final edits = input['edits'];
        if (edits is List) {
          for (final edit in edits.whereType<Map>()) {
            added += lines(edit['new_string']);
            removed += lines(edit['old_string']);
          }
        }
      case 'Write':
        added += lines(input['content']);
    }
  }
  return (added: added, removed: removed);
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Nov 16, 00:26" in local time.
String formatResetTime(DateTime time) {
  final local = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${_months[local.month - 1]} ${local.day}, '
      '${two(local.hour)}:${two(local.minute)}';
}

/// "31.9k tokens".
String formatTokens(int tokens) {
  if (tokens < 1000) return '$tokens tokens';
  final k = tokens / 1000;
  return '${k.toStringAsFixed(k < 100 ? 1 : 0)}k tokens';
}
