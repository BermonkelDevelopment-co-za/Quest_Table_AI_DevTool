import 'shell.dart';

/// The web preview has no shells.
ShellProcess? startShell({
  required String? workingDirectory,
  required int rows,
  required int columns,
  String executable = 'powershell.exe',
  List<String> arguments = const ['-NoLogo'],
  Map<String, String> environment = const {},
}) => null;
