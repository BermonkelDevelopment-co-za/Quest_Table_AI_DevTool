import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:quest_table/agents/agent_run.dart';
import 'package:quest_table/agents/tool_locator.dart';

/// Deletes a temp folder, retrying while a background search or index update
/// still has a SQLite file in it open (Windows won't delete files in use).
Future<void> deleteWhenFree(Directory dir) async {
  for (var attempt = 0; ; attempt++) {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      return;
    } on FileSystemException {
      if (attempt == 20) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }
}

/// A process that plays back fixed output, or keeps running until killed.
class FakeProcess implements Process {
  FakeProcess({
    List<String> stdoutLines = const [],
    String stderrText = '',
    int exitCode = 0,
    bool runUntilKilled = false,
  }) {
    if (runUntilKilled) {
      _stdout.add(utf8.encode(stdoutLines.map((l) => '$l\n').join()));
    } else {
      _stdout
        ..add(utf8.encode(stdoutLines.map((l) => '$l\n').join()))
        ..close();
      _exitCode.complete(exitCode);
    }
    _stderr
      ..add(utf8.encode(stderrText))
      ..close();
  }

  /// Plays back a captured fixture file from test/fixtures.
  factory FakeProcess.fixture(String name, {int exitCode = 0}) => FakeProcess(
    stdoutLines: File('test/fixtures/$name').readAsLinesSync(),
    exitCode: exitCode,
  );

  final _stdout = StreamController<List<int>>();
  final _stderr = StreamController<List<int>>();
  final _exitCode = Completer<int>();
  bool killed = false;

  @override
  Stream<List<int>> get stdout => _stdout.stream;

  @override
  Stream<List<int>> get stderr => _stderr.stream;

  @override
  IOSink get stdin => IOSink(StreamController<List<int>>());

  @override
  Future<int> get exitCode => _exitCode.future;

  @override
  int get pid => 1;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killed = true;
    if (!_exitCode.isCompleted) {
      _stdout.close();
      _exitCode.complete(-1);
    }
    return true;
  }
}

/// One recorded process start.
class StartedProcess {
  StartedProcess(
    this.executable,
    this.arguments,
    this.workingDirectory, [
    this.environment,
  ]);

  final String executable;
  final List<String> arguments;
  final String? workingDirectory;
  final Map<String, String>? environment;
}

/// A [ProcessStarter] that records each start and returns what [respond]
/// gives for it.
class FakeStarter {
  FakeStarter(this.respond);

  final FakeProcess Function(String executable, List<String> arguments) respond;
  final List<StartedProcess> started = [];

  ProcessStarter get start =>
      (executable, arguments, {workingDirectory, environment}) async {
        started.add(
          StartedProcess(executable, arguments, workingDirectory, environment),
        );
        return respond(executable, arguments);
      };
}

/// Pretends both tools are installed.
class FakeLocator extends ToolLocator {
  FakeLocator({this.hasClaude = true, this.hasCodex = true});

  final bool hasClaude;
  final bool hasCodex;

  @override
  String? claude() => hasClaude ? 'claude.exe' : null;

  @override
  String? codex() => hasCodex ? 'codex.exe' : null;
}
