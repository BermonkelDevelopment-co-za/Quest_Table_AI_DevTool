import 'dart:convert';
import 'dart:io';

/// The token-saving mods pack (Claude Code plugins from the
/// `token-saving-mods` marketplace) and their on/off switches.
class ClaudeMods {
  const ClaudeMods({this.installed = const [], this.off = const {}});

  static const marketplace = 'token-saving-mods';

  /// Enabled mods from the pack, by plugin name.
  final List<String> installed;

  /// Mods switched off in `~/.claude/mods/switches.json` (`"name": false`).
  final Set<String> off;

  bool isOn(String mod) => !off.contains(mod);
}

/// Names of the pack's plugins that Claude Code's settings enable.
List<String> enabledMods(String? settingsJson) {
  final enabled = _object(settingsJson)['enabledPlugins'];
  if (enabled is! Map) return const [];
  const suffix = '@${ClaudeMods.marketplace}';
  return [
    for (final e in enabled.entries)
      if ('${e.key}'.endsWith(suffix) && e.value == true)
        '${e.key}'.substring(0, '${e.key}'.length - suffix.length),
  ];
}

/// Mods switched off in a switches.json; anything unreadable counts as on.
Set<String> offMods(String? switchesJson) => {
  for (final e in _object(switchesJson).entries)
    if (e.value == false) e.key,
};

Map<String, dynamic> _object(String? json) {
  if (json == null) return const {};
  try {
    final value = jsonDecode(json);
    return value is Map<String, dynamic> ? value : const {};
  } on FormatException {
    return const {};
  }
}

/// Reads and writes the files in one Claude config folder.
class ClaudeModsFiles {
  const ClaudeModsFiles(String this._dir);

  /// `~/.claude` (or `CLAUDE_CONFIG_DIR`), as the mods themselves find it.
  /// Read on first use, so the web preview never touches Platform.
  const ClaudeModsFiles.home() : _dir = null;

  final String? _dir;

  String get claudeDir {
    if (_dir case final dir?) return dir;
    final env = Platform.environment;
    final set = env['CLAUDE_CONFIG_DIR'];
    if (set != null && set.trim().isNotEmpty) return set;
    return '${env['USERPROFILE'] ?? env['HOME'] ?? ''}\\.claude';
  }

  File get _settings =>
      File('$claudeDir${Platform.pathSeparator}settings.json');
  File get _switches => File(
    '$claudeDir${Platform.pathSeparator}mods${Platform.pathSeparator}switches.json',
  );

  ClaudeMods read() => ClaudeMods(
    installed: enabledMods(_text(_settings)),
    off: offMods(_text(_switches)),
  );

  /// Turns a mod on or off in every Claude chat; other switches are kept.
  void setOn(String mod, bool on) {
    final json = Map<String, dynamic>.of(_object(_text(_switches)));
    json[mod] = on;
    _switches.parent.createSync(recursive: true);
    _switches.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(json)}\n',
    );
  }

  static String? _text(File file) {
    try {
      return file.existsSync() ? file.readAsStringSync() : null;
    } on FileSystemException {
      return null;
    }
  }
}
