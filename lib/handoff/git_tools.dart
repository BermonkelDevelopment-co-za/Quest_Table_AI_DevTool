import 'dart:io';

/// The result of one git command.
class GitResult {
  const GitResult(this.exitCode, this.output);

  final int exitCode;
  final String output;

  bool get ok => exitCode == 0;
}

/// Runs git in a folder. Swapped for a fake in tests.
typedef GitRunner = Future<GitResult> Function(String dir, List<String> args);

Future<GitResult> runGit(String dir, List<String> args) async {
  try {
    final result = await Process.run('git', args, workingDirectory: dir);
    return GitResult(
      result.exitCode,
      result.exitCode == 0
          ? '${result.stdout}'.trimRight()
          : '${result.stderr}'.trimRight(),
    );
  } on ProcessException catch (error) {
    return GitResult(-1, error.message);
  }
}

final _secretName = RegExp(
  r'(^|[\\/])(\.env(\..*)?|id_rsa|id_ed25519|credentials\.json)$|'
  r'\.(key|pem|p12|pfx|keystore|jks)$',
  caseSensitive: false,
);

/// Changed secret paths in `git status --short -z --untracked-files=all
/// --no-renames`. NUL separators preserve spaces and quoted filenames.
List<String> changedSecrets(String statusShort) => [
  for (final line in statusShort.split('\x00'))
    if (line.length > 3 &&
        !line.substring(0, 2).contains('D') &&
        _secretName.hasMatch(line.substring(3)))
      line.substring(3),
];

/// Commits all changes for a handoff, unless secrets would go along.
/// Returns a short note for the chat.
Future<String> commitHandoff(GitRunner git, String dir, String message) async {
  final status = await git(dir, [
    'status',
    '--short',
    '-z',
    '--untracked-files=all',
    '--no-renames',
  ]);
  if (!status.ok) return 'Not committed: this folder is not a git repository.';
  if (status.output.trim().isEmpty) return 'Nothing new to commit.';
  final secrets = changedSecrets(status.output);
  if (secrets.isNotEmpty) {
    return 'Not committed: ${secrets.join(', ')} would be included. '
        'Exclude these paths from tracking and add them to .gitignore first.';
  }
  final add = await git(dir, ['add', '-A']);
  if (!add.ok) return 'Not committed: git add failed (${add.output}).';
  final commit = await git(dir, ['commit', '-m', message]);
  if (!commit.ok) return 'Not committed: ${commit.output}';
  final hash = await git(dir, ['rev-parse', '--short', 'HEAD']);
  return 'Committed ${hash.ok ? hash.output : ''}: $message'.trim();
}
