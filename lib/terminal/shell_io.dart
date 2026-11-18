import 'dart:convert';
import 'dart:io';

import 'package:flutter_pty/flutter_pty.dart';

import 'shell.dart';

/// PowerShell in a Windows pseudo-console (ConPTY) through flutter_pty.
ShellProcess? startShell({
  required String? workingDirectory,
  required int rows,
  required int columns,
  String executable = 'powershell.exe',
  List<String> arguments = const ['-NoLogo'],
  Map<String, String> environment = const {},
}) {
  if (!Platform.isWindows) return null;
  final pty = Pty.start(
    executable,
    arguments: arguments,
    workingDirectory: workingDirectory,
    environment: {...Platform.environment, ...environment},
    rows: rows,
    columns: columns,
  );
  return _PtyShell(pty);
}

class _PtyShell implements ShellProcess {
  _PtyShell(this._pty);

  final Pty _pty;

  @override
  late final Stream<String> output = _pty.output.cast<List<int>>().transform(
    const Utf8Decoder(allowMalformed: true),
  );

  @override
  Future<int> get exitCode => _pty.exitCode;

  @override
  void write(String data) => _pty.write(const Utf8Encoder().convert(data));

  @override
  void resize(int rows, int columns) => _pty.resize(rows, columns);

  @override
  void kill() => _pty.kill();
}
