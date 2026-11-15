import 'dart:io';

/// Finds the Claude Code and Codex executables on this PC.
///
/// Both are started directly, never through a shell, so prompts with quotes,
/// `&` or `%` reach the tool unchanged.
class ToolLocator {
  ToolLocator({Map<String, String>? environment}) : _override = environment;

  final Map<String, String>? _override;

  /// Read only when a tool is looked up, so creating a locator also works
  /// where there's no process environment (the web preview).
  Map<String, String> get _env => _override ?? Platform.environment;

  /// npm installs a `claude.cmd` shim; the real program is the `claude.exe`
  /// it calls. Returns null when Claude Code isn't installed through npm.
  String? claude() {
    final appData = _env['APPDATA'];
    if (appData == null) return null;
    final exe =
        '$appData\\npm\\node_modules\\@anthropic-ai\\claude-code\\bin\\claude.exe';
    return File(exe).existsSync() ? exe : null;
  }

  /// The Codex desktop app's install folder changes with every update, so the
  /// path is read from `CODEX_CLI_PATH` in `~/.codex/config.toml`.
  String? codex() {
    final home = _env['USERPROFILE'] ?? _env['HOME'];
    if (home == null) return null;
    final config = File('$home\\.codex\\config.toml');
    if (!config.existsSync()) return null;
    final exe = codexPathFromConfig(config.readAsStringSync());
    return exe != null && File(exe).existsSync() ? exe : null;
  }
}

/// Reads `CODEX_CLI_PATH = '...'` (or with double quotes) from config.toml.
String? codexPathFromConfig(String toml) {
  final match = RegExp(
    r'''^\s*CODEX_CLI_PATH\s*=\s*(?:'([^']*)'|"((?:[^"\\]|\\.)*)")''',
    multiLine: true,
  ).firstMatch(toml);
  if (match == null) return null;
  return match.group(1) ?? match.group(2)!.replaceAll(r'\\', r'\');
}
