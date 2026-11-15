import 'dart:convert';
import 'dart:io';

/// A project folder Bernard has opened.
class ProjectEntry {
  const ProjectEntry({required this.path, required this.lastOpened});

  final String path;
  final DateTime lastOpened;

  String get name {
    final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
    return parts.isEmpty ? path : parts.last;
  }
}

/// One saved quest (a conversation) in a project.
class QuestSummary {
  const QuestSummary({
    required this.id,
    required this.project,
    required this.title,
    required this.updated,
  });

  final String id;
  final String project;
  final String title;
  final DateTime updated;

  QuestSummary touched(DateTime when) =>
      QuestSummary(id: id, project: project, title: title, updated: when);
}

/// Projects, quests and each quest's log of entries (prompts, events,
/// handovers…). The log is replayed to reopen a quest.
abstract class QuestStore {
  /// Most recently opened first.
  List<ProjectEntry> get projects;

  /// Most recently updated first.
  List<QuestSummary> get quests;

  void touchProject(String path);
  QuestSummary createQuest({required String project, required String title});

  /// Adds one entry to a quest's log. Prompts also bump the quest to the top.
  void append(String questId, Map<String, Object?> entry);

  List<Map<String, Object?>> load(String questId);

  /// Quests in [project], most recent first.
  List<QuestSummary> questsIn(String project) => [
    for (final quest in quests)
      if (samePath(quest.project, project)) quest,
  ];
}

/// Windows paths are case-insensitive and may mix slashes.
bool samePath(String a, String b) =>
    a.replaceAll('/', '\\').toLowerCase() ==
    b.replaceAll('/', '\\').toLowerCase();

/// Keeps everything in memory: for tests and the web preview.
class MemoryQuestStore extends QuestStore {
  MemoryQuestStore({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final List<ProjectEntry> _projects = [];
  final List<QuestSummary> _quests = [];
  final Map<String, List<Map<String, Object?>>> _logs = {};
  int _counter = 0;

  @override
  List<ProjectEntry> get projects => List.unmodifiable(_projects);

  @override
  List<QuestSummary> get quests => List.unmodifiable(_quests);

  @override
  void touchProject(String path) {
    _projects
      ..removeWhere((p) => samePath(p.path, path))
      ..insert(0, ProjectEntry(path: path, lastOpened: _clock()));
    changed();
  }

  @override
  QuestSummary createQuest({required String project, required String title}) {
    final now = _clock();
    final quest = QuestSummary(
      id: '${now.microsecondsSinceEpoch.toRadixString(36)}${_counter++}',
      project: project,
      title: title,
      updated: now,
    );
    _quests.insert(0, quest);
    _logs[quest.id] = [];
    changed();
    return quest;
  }

  @override
  void append(String questId, Map<String, Object?> entry) {
    (_logs[questId] ??= []).add(entry);
    if (entry['t'] == 'prompt') {
      final index = _quests.indexWhere((q) => q.id == questId);
      if (index >= 0) {
        final quest = _quests.removeAt(index).touched(_clock());
        _quests.insert(0, quest);
        changed();
      }
    }
  }

  @override
  List<Map<String, Object?>> load(String questId) =>
      List.unmodifiable(_logs[questId] ?? const []);

  /// Called when projects or the quest list change; [FileQuestStore] saves.
  void changed() {}

  /// For subclasses restoring saved data.
  void restore(List<ProjectEntry> projects, List<QuestSummary> quests) {
    _projects
      ..clear()
      ..addAll(projects);
    _quests
      ..clear()
      ..addAll(quests);
  }
}

/// Saves to a folder: `index.json` (projects and quest list) and one
/// `quests/<id>.jsonl` log per quest, appended line by line.
class FileQuestStore extends MemoryQuestStore {
  FileQuestStore(this.root, {super.clock}) {
    _readIndex();
  }

  final Directory root;

  File get _index => File('${root.path}${Platform.pathSeparator}index.json');

  File _log(String questId) => File(
    '${root.path}${Platform.pathSeparator}quests'
    '${Platform.pathSeparator}$questId.jsonl',
  );

  void _readIndex() {
    if (!_index.existsSync()) return;
    try {
      final json = jsonDecode(_index.readAsStringSync());
      if (json is! Map) return;
      restore(
        [
          for (final p in (json['projects'] as List? ?? const []))
            if (p is Map && p['path'] is String)
              ProjectEntry(
                path: p['path'] as String,
                lastOpened:
                    DateTime.tryParse('${p['lastOpened']}') ?? DateTime(2000),
              ),
        ],
        [
          for (final q in (json['quests'] as List? ?? const []))
            if (q is Map && q['id'] is String && q['project'] is String)
              QuestSummary(
                id: q['id'] as String,
                project: q['project'] as String,
                title: '${q['title'] ?? 'Quest'}',
                updated: DateTime.tryParse('${q['updated']}') ?? DateTime(2000),
              ),
        ],
      );
    } on FormatException {
      // A damaged index starts empty rather than crashing the app.
    }
  }

  @override
  void changed() {
    root.createSync(recursive: true);
    _index.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        'projects': [
          for (final p in projects)
            {'path': p.path, 'lastOpened': p.lastOpened.toIso8601String()},
        ],
        'quests': [
          for (final q in quests)
            {
              'id': q.id,
              'project': q.project,
              'title': q.title,
              'updated': q.updated.toIso8601String(),
            },
        ],
      }),
    );
  }

  @override
  void append(String questId, Map<String, Object?> entry) {
    super.append(questId, entry);
    final log = _log(questId);
    log.parent.createSync(recursive: true);
    log.writeAsStringSync('${jsonEncode(entry)}\n', mode: FileMode.append);
  }

  @override
  List<Map<String, Object?>> load(String questId) {
    final log = _log(questId);
    if (!log.existsSync()) return const [];
    return [for (final line in log.readAsLinesSync()) ?_decode(line)];
  }

  static Map<String, Object?>? _decode(String line) {
    if (line.trim().isEmpty) return null;
    try {
      final json = jsonDecode(line);
      return json is Map ? Map<String, Object?>.from(json) : null;
    } on FormatException {
      return null; // a line cut off when the app closed mid-write
    }
  }
}
