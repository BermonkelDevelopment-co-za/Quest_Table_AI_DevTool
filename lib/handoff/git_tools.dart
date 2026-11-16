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
    return GitResult(result.exitCode, '${result.stdout}'.trimRight());
  } on ProcessException catch (error) {
    return GitResult(-1, error.message);
  }
}

final _secretName = RegExp(
  r'(^|[\\/])(\.env(\..*)?|id_rsa|id_ed25519|credentials\.json)$|'
  r'\.(key|pem|p12|pfx|keystore|jks)$',
  caseSensitive: false,
);

/// Untracked files in `git status --short` output that look like secrets.
/// Ignored files never show up there, so these would be committed.
List<String> untrackedSecrets(String statusShort) => [
  for (final line in statusShort.split('\n'))
    if (line.startsWith('?? ') &&
        _secretName.hasMatch(line.substring(3).trim()))
      line.substring(3).trim(),
];

/// Commits all changes for a handoff, unless secrets would go along.
/// Returns a short note for the chat.
Future<String> commitHandoff(GitRunner git, String dir, String message) async {
  final status = await git(dir, ['status', '--short']);
  if (!status.ok) return 'Not committed: this folder is not a git repository.';
  if (status.output.trim().isEmpty) return 'Nothing new to commit.';
  final secrets = untrackedSecrets(status.output);
  if (secrets.isNotEmpty) {
    return 'Not committed: ${secrets.join(', ')} would be included. '
        'Add ${secrets.length == 1 ? 'it' : 'them'} to .gitignore first.';
  }
  final add = await git(dir, ['add', '-A']);
  if (!add.ok) return 'Not committed: git add failed (${add.output}).';
  final commit = await git(dir, ['commit', '-m', message]);
  if (!commit.ok) return 'Not committed: ${commit.output}';
  final hash = await git(dir, ['rev-parse', '--short', 'HEAD']);
  return 'Committed ${hash.ok ? hash.output : ''}: $message'.trim();
}
