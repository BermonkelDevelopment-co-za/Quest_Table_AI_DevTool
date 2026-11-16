import 'dart:convert';
import 'dart:io';

import '../chat/chat_item.dart';

/// Whether Ponytail's plugin is installed and enabled for each tool, read
/// from the tools' own config. Installing the marketplace alone isn't enough:
/// the `ponytail@…` plugin must be enabled.
class PonytailInstall {
  const PonytailInstall({required this.claude, required this.codex});

  final bool claude;
  final bool codex;

  bool forTool(AgentTool tool) => tool == AgentTool.claude ? claude : codex;

  /// Reads `~/.claude/settings.json` and `~/.codex/config.toml`.
  static PonytailInstall detect({Map<String, String>? environment}) {
    final env = environment ?? Platform.environment;
    final home = env['USERPROFILE'] ?? env['HOME'];
    if (home == null) return const PonytailInstall(claude: false, codex: false);
    String? read(String path) {
      try {
        final file = File(path);
        return file.existsSync() ? file.readAsStringSync() : null;
      } on FileSystemException {
        return null;
      }
    }

    return PonytailInstall(
      claude: claudeHasPonytail(read('$home\\.claude\\settings.json')),
      codex: codexHasPonytail(read('$home\\.codex\\config.toml')),
    );
  }
}

/// True when Claude Code's settings enable a `ponytail@…` plugin.
bool claudeHasPonytail(String? settingsJson) {
  if (settingsJson == null) return false;
  try {
    final settings = jsonDecode(settingsJson);
    final enabled = settings is Map ? settings['enabledPlugins'] : null;
    return enabled is Map &&
        enabled.entries.any(
          (e) => '${e.key}'.startsWith('ponytail@') && e.value == true,
        );
  } on FormatException {
    return false;
  }
}

/// True when Codex's config has an enabled `[plugins."ponytail@…"]` table.
bool codexHasPonytail(String? configToml) {
  if (configToml == null) return false;
  final table = RegExp(
    // The table's body runs to the next "[" table or the end of the file.
    r'^\[plugins\."ponytail@[^"]+"\]\s*$([\s\S]*?)(?=^\[|(?![\s\S]))',
    multiLine: true,
  ).firstMatch(configToml);
  if (table == null) return false;
  return !RegExp(
    r'^\s*enabled\s*=\s*false',
    multiLine: true,
  ).hasMatch(table.group(1)!);
}
