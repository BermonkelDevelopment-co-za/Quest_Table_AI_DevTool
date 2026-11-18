import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// Your installed VS Code, served as a local web page (`code serve-web`) so
/// Quest Table can show it in a tab: real VS Code with your extensions.
///
/// Listens on 127.0.0.1 only, on a random port, with a random secret token
/// that every request must carry, so other programs on the PC can't use it.
class VsCodeServer {
  VsCodeServer(this.cli);

  /// `code-tunnel.exe` from the VS Code install (the CLI behind `code`).
  final String cli;

  Process? _process;
  String? folder;

  /// The page to load, once the server says it's ready.
  Uri? url;

  /// Lines it printed, for the tab to show while starting or on failure.
  final List<String> log = [];

  /// The VS Code CLI, from the usual per-user or machine-wide install.
  static String? findCli() {
    final env = Platform.environment;
    for (final base in [
      '${env['LOCALAPPDATA']}\\Programs\\Microsoft VS Code',
      '${env['ProgramFiles']}\\Microsoft VS Code',
    ]) {
      final exe = File('$base\\bin\\code-tunnel.exe');
      if (exe.existsSync()) return exe.path;
    }
    return null;
  }

  /// The arguments for [folder] with [token]. Only called once Bernard has
  /// accepted the VS Code Server licence in the app.
  static List<String> arguments(String folder, String token) => [
    'serve-web',
    '--host',
    '127.0.0.1',
    '--port',
    '0', // a free port
    '--connection-token',
    token,
    '--accept-server-license-terms',
    '--disable-telemetry',
    '--default-folder',
    folder,
  ];

  /// The address it prints when ready, e.g.
  /// "Web UI available at http://127.0.0.1:52341?tkn=…".
  ///
  /// Only this exact line counts: earlier lines in the licence/privacy
  /// banner also contain a URL (e.g. https://aka.ms/vscode-server-license),
  /// and picking up the first URL seen in any line would load that instead
  /// of the real server address.
  static Uri? readyUrl(String line) {
    final match = RegExp(
      r'Web UI available at\s+(\S+)',
      caseSensitive: false,
    ).firstMatch(line);
    return match == null ? null : Uri.tryParse(match.group(1)!);
  }

  /// Starts it on [folder] and waits until it's ready. The first start
  /// downloads VS Code's web server from Microsoft, which can take minutes.
  Future<Uri> start(
    String folder, {
    void Function()? onLog,
    Duration timeout = const Duration(minutes: 6),
  }) async {
    await stop();
    this.folder = folder;
    log.clear();
    final random = Random.secure();
    final token = [
      for (var i = 0; i < 24; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    final process = _process = await Process.start(
      cli,
      arguments(folder, token),
    );
    unawaited(process.stdin.close());
    final ready = Completer<Uri>();
    void read(String line) {
      log.add(line);
      if (log.length > 40) log.removeAt(0);
      onLog?.call();
      final found = readyUrl(line);
      if (found != null && !ready.isCompleted) {
        // Always send the token, even if the printed address left it out.
        ready.complete(
          found.replace(
            queryParameters: {...found.queryParameters, 'tkn': token},
          ),
        );
      }
    }

    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(read);
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(read);
    unawaited(
      process.exitCode.then((code) {
        if (!ready.isCompleted) {
          ready.completeError(
            StateError('VS Code stopped (exit $code):\n${log.join('\n')}'),
          );
        }
      }),
    );
    return url = await ready.future.timeout(timeout);
  }

  Future<void> stop() async {
    _process?.kill();
    _process = null;
    url = null;
  }
}
