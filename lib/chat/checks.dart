import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// The result of one `done_when` command, e.g. `flutter test`.
class CheckResult {
  const CheckResult({
    required this.command,
    required this.exitCode,
    required this.output,
    required this.duration,
  });

  final String command;

  /// The process's exit code; -1 when it couldn't start or timed out.
  final int exitCode;

  /// The last lines of stdout and stderr, for the chat and a retry prompt.
  final String output;
  final Duration duration;

  bool get passed => exitCode == 0;
}

/// Runs one check command in a project folder.
typedef CheckRunner = Future<CheckResult> Function(String command, String dir);

/// Lines of output kept for the retry prompt, at most.
const checkOutputLines = 60;

/// Longest a single check may run before it counts as failed.
const checkTimeout = Duration(minutes: 10);

/// Runs [command] in [dir] without a shell: the first word is looked up on
/// PATH (`flutter` is `flutter.bat` on Windows), the rest are its arguments.
/// Batch files are the one case Windows needs `cmd` for; the commands come
/// from the bundled role files, never from an agent.
Future<CheckResult> runCheck(String command, String dir) async {
  final watch = Stopwatch()..start();
  final parts = command.trim().split(RegExp(r'\s+'));
  final executable = findOnPath(parts.first) ?? parts.first;
  final isBatch = RegExp(
    r'\.(bat|cmd)$',
    caseSensitive: false,
  ).hasMatch(executable);
  final Process process;
  try {
    process = await Process.start(
      executable,
      parts.skip(1).toList(),
      workingDirectory: dir,
      runInShell: isBatch,
    );
  } on ProcessException catch (error) {
    return CheckResult(
      command: command,
      exitCode: -1,
      output: "Couldn't start it: ${error.message}",
      duration: watch.elapsed,
    );
  }
  unawaited(process.stdin.close());
  final lines = <String>[];
  void keep(String line) {
    lines.add(line);
    if (lines.length > checkOutputLines) lines.removeAt(0);
  }

  final done = Future.wait([
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .forEach(keep),
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .forEach(keep),
  ]);
  var exitCode = -1;
  try {
    exitCode = await process.exitCode.timeout(checkTimeout);
    await done;
  } on TimeoutException {
    process.kill();
    keep('Stopped after ${checkTimeout.inMinutes} minutes.');
  }
  return CheckResult(
    command: command,
    exitCode: exitCode,
    output: lines.join('\n'),
    duration: watch.elapsed,
  );
}

/// The full path of [name] on PATH, trying Windows' PATHEXT endings.
String? findOnPath(String name) {
  if (name.contains(r'\') || name.contains('/')) return name;
  final env = Platform.environment;
  final exts = Platform.isWindows
      ? (env['PATHEXT'] ?? '.EXE;.BAT;.CMD').split(';')
      : [''];
  for (final dir in (env['PATH'] ?? '').split(Platform.isWindows ? ';' : ':')) {
    if (dir.isEmpty) continue;
    for (final ext in exts) {
      final file = File('$dir${Platform.pathSeparator}$name$ext');
      if (file.existsSync()) return file.path;
    }
  }
  return null;
}

/// What the agent gets when a check failed after it said DONE.
String retryPrompt(CheckResult failed) =>
    'The app ran `${failed.command}` in the project after you reported '
    'STATUS: DONE, and it failed (exit code ${failed.exitCode}). '
    'The last lines of its output:\n\n```\n${failed.output}\n```\n\n'
    'Fix the cause (not the check), run `${failed.command}` yourself to '
    'confirm, and end with a STATUS line.';
