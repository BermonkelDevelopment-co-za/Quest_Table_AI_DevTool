import 'shell.dart';

/// The web preview has no shells.
ShellProcess? startShell({
  required String? workingDirectory,
  required int rows,
  required int columns,
}) => null;
