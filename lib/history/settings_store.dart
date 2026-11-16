import 'dart:convert';
import 'dart:io';

/// Keeps the prompt bar's and Insights' choices between app restarts.
abstract class SettingsStore {
  Map<String, Object?> load();
  void save(Map<String, Object?> settings);
}

/// `%LOCALAPPDATA%\QuestTable\settings.json`.
class FileSettingsStore implements SettingsStore {
  FileSettingsStore(this.file);

  final File file;

  @override
  Map<String, Object?> load() {
    try {
      if (!file.existsSync()) return {};
      final json = jsonDecode(file.readAsStringSync());
      return json is Map<String, Object?> ? json : {};
    } on Object {
      return {}; // a broken file means defaults, not a crash
    }
  }

  @override
  void save(Map<String, Object?> settings) {
    try {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(settings),
      );
    } on FileSystemException {
      // Not saved this time; the app keeps working with what's in memory.
    }
  }
}

/// For tests and the web preview.
class MemorySettingsStore implements SettingsStore {
  MemorySettingsStore([Map<String, Object?>? initial]) : saved = initial ?? {};

  Map<String, Object?> saved;

  @override
  Map<String, Object?> load() => saved;

  @override
  void save(Map<String, Object?> settings) =>
      saved = jsonDecode(jsonEncode(settings)) as Map<String, Object?>;
}
