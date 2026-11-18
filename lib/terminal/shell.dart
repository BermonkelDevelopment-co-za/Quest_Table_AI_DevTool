import 'shell_stub.dart' if (dart.library.io) 'shell_io.dart' as platform;

/// A shell running in a pseudo-terminal, as the terminal panel sees it.
abstract class ShellProcess {
  /// What the shell prints, as text.
  Stream<String> get output;

  /// Completes when the shell exits.
  Future<int> get exitCode;

  /// Sends keystrokes or pasted text.
  void write(String data);

  void resize(int rows, int columns);

  void kill();
}

/// Starts a shell; returns null where there are none (the web preview).
typedef ShellStarter =
    ShellProcess? Function({
      required String? workingDirectory,
      required int rows,
      required int columns,
    });

/// PowerShell (or [executable]) in a Windows pseudo-console. Swapped for a
/// fake in tests.
ShellProcess? startShell({
  required String? workingDirectory,
  required int rows,
  required int columns,
  String executable = 'powershell.exe',
  List<String> arguments = const ['-NoLogo'],
  Map<String, String> environment = const {},
}) => platform.startShell(
  workingDirectory: workingDirectory,
  rows: rows,
  columns: columns,
  executable: executable,
  arguments: arguments,
  environment: environment,
);
