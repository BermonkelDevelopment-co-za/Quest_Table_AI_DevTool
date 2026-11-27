import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:yaml/yaml.dart';

import '../chat/chat_item.dart';

/// The board's columns, left to right.
enum BoardColumn {
  ideas('Ideas'),
  todo('To do'),
  inProgress('In progress'),
  done('Done'),

  /// Bugs the testers found; shown in its own panel beside the columns.
  issues('Issues');

  const BoardColumn(this.label);
  final String label;

  /// The kanban columns, left to right (Issues has its own panel).
  static const kanban = [ideas, todo, inProgress, done];
}

/// One task on the board: a title and optional details.
class TaskCard {
  TaskCard({
    required this.id,
    required this.title,
    this.text = '',
    this.column = BoardColumn.todo,
    this.agent,
    this.questId,
    this.badge,
    List<String>? photos,
    this.cloudId,
    this.cloudPhotos = const [],
    this.stakeholder,
  }) : photos = photos ?? [];

  final String id;
  String title;
  String text;
  BoardColumn column;

  /// Who got it (Codey or Clyde), once it was started.
  AgentTool? agent;

  /// The saved quest it ran in.
  String? questId;

  /// "Queued", "Needs fix", "Blocked" or "Not finished".
  String? badge;

  /// Full paths of attached photos (copies kept by the board).
  final List<String> photos;

  /// The phone card it came from (Supabase row id and its photo paths),
  /// until it's done and removed from the cloud.
  String? cloudId;
  List<String> cloudPhotos;

  /// Email of the stakeholder who sent it from the portal; null for your
  /// own cards.
  String? stakeholder;

  static const queued = 'Queued';

  /// What the agent gets when the card is started. Photos are listed by
  /// path; the app also attaches them to the run (see QuestSession).
  String get prompt => [
    title,
    if (text.trim().isNotEmpty) text.trim(),
    if (photos.isNotEmpty)
      'Photos for this task (look at them before you start):\n'
          '${photos.map((p) => '- $p').join('\n')}',
  ].join('\n\n');

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    if (text.isNotEmpty) 'text': text,
    'column': column.name,
    if (agent != null) 'agent': agent!.name,
    if (questId != null) 'questId': questId,
    if (badge != null) 'badge': badge,
    if (photos.isNotEmpty) 'photos': photos,
    if (cloudId != null) 'cloudId': cloudId,
    if (cloudPhotos.isNotEmpty) 'cloudPhotos': cloudPhotos,
    if (stakeholder != null) 'stakeholder': stakeholder,
  };

  static TaskCard? fromJson(Object? json) {
    if (json is! Map || json['id'] is! String || json['title'] is! String) {
      return null;
    }
    return TaskCard(
      id: json['id'] as String,
      title: json['title'] as String,
      text: json['text'] is String ? json['text'] as String : '',
      column:
          BoardColumn.values
              .where((c) => c.name == json['column'])
              .firstOrNull ??
          BoardColumn.todo,
      agent: AgentTool.values.where((t) => t.name == json['agent']).firstOrNull,
      questId: json['questId'] is String ? json['questId'] as String : null,
      badge: json['badge'] is String ? json['badge'] as String : null,
      photos: [
        if (json['photos'] case final List list)
          for (final p in list)
            if (p is String) p,
      ],
      cloudId: json['cloudId'] is String ? json['cloudId'] as String : null,
      cloudPhotos: [
        if (json['cloudPhotos'] case final List list)
          for (final p in list)
            if (p is String) p,
      ],
      stakeholder: json['stakeholder'] is String
          ? json['stakeholder'] as String
          : null,
    );
  }
}

/// One project's task board. Every change is saved straight away.
class Board extends ChangeNotifier {
  Board({
    List<TaskCard>? cards,
    this.autoStart = false,
    this.qaCheck = false,
    this.onSave,
    this.photoDir,
  }) : cards = cards ?? [];

  /// Where attached photos are copied to; null keeps the original paths
  /// (tests, web preview).
  final Directory? photoDir;

  /// Done only keeps this many cards; older ones are dropped (their quests
  /// stay in the history).
  static const doneLimit = 25;

  final List<TaskCard> cards;

  /// Start cards dropped on an agent without asking first.
  bool autoStart;

  /// After a card's run, follow the roles' `on_pass` / `on_fail` (Developer
  /// DONE → QA Engineer; QA NEEDS_FIX → back to the Developer).
  bool qaCheck;

  final void Function(Board board)? onSave;

  List<TaskCard> inColumn(BoardColumn column) =>
      cards.where((c) => c.column == column).toList();

  TaskCard? byId(String id) => cards.where((c) => c.id == id).firstOrNull;

  TaskCard add(
    String title, {
    String text = '',
    BoardColumn column = BoardColumn.todo,
  }) {
    final card = TaskCard(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      title: title.trim(),
      text: text.trim(),
      column: column,
    );
    cards.add(card);
    changed();
    return card;
  }

  /// Moves [card] to the end of [column]. A card moved by hand loses its
  /// badge; Done is trimmed to the last [doneLimit].
  void move(TaskCard card, BoardColumn column, {String? badge}) {
    cards
      ..remove(card)
      ..add(card);
    card
      ..column = column
      ..badge = badge;
    if (column == BoardColumn.done) {
      final done = inColumn(BoardColumn.done);
      if (done.length > doneLimit) {
        for (final old in done.take(done.length - doneLimit)) {
          cards.remove(old);
          _deletePhotos(old);
        }
      }
    }
    changed();
  }

  /// Adds issues a tester reported, skipping titles already open in Issues.
  /// Returns how many were added.
  int addIssues(List<({String title, String text})> issues) {
    final open = {
      for (final c in inColumn(BoardColumn.issues)) c.title.toLowerCase(),
    };
    var added = 0;
    for (final issue in issues) {
      final title = issue.title.trim();
      if (title.isEmpty || !open.add(title.toLowerCase())) continue;
      cards.add(
        TaskCard(
          id: '${DateTime.now().microsecondsSinceEpoch}-$added',
          title: title,
          text: issue.text.trim(),
          column: BoardColumn.issues,
        ),
      );
      added++;
    }
    if (added > 0) changed();
    return added;
  }

  void remove(TaskCard card) {
    cards.remove(card);
    _deletePhotos(card);
    changed();
  }

  /// Attaches the photo at [source]: copied into [photoDir] so it still works
  /// if the original moves. False when it couldn't be read.
  bool addPhoto(TaskCard card, String source) {
    var path = source;
    final dir = photoDir;
    if (dir != null) {
      try {
        dir.createSync(recursive: true);
        final dot = source.lastIndexOf('.');
        final ext = dot > source.lastIndexOf(RegExp(r'[\\/]'))
            ? source.substring(dot).toLowerCase()
            : '';
        path =
            '${dir.path}${Platform.pathSeparator}'
            '${card.id}-${DateTime.now().microsecondsSinceEpoch}$ext';
        File(source).copySync(path);
      } on FileSystemException {
        return false;
      }
    }
    card.photos.add(path);
    changed();
    return true;
  }

  void removePhoto(TaskCard card, String path) {
    card.photos.remove(path);
    _deleteCopy(path);
    changed();
  }

  void _deletePhotos(TaskCard card) {
    for (final path in card.photos) {
      _deleteCopy(path);
    }
  }

  /// Deletes [path] only if it's one of the board's own copies.
  void _deleteCopy(String path) {
    final dir = photoDir;
    if (dir == null || !path.startsWith(dir.path)) return;
    try {
      File(path).deleteSync();
    } on FileSystemException {
      // Already gone or in use: harmless.
    }
  }

  void setAutoStart(bool on) {
    autoStart = on;
    changed();
  }

  void setQaCheck(bool on) {
    qaCheck = on;
    changed();
  }

  /// Saves and redraws after a change made directly on a card.
  void changed() {
    onSave?.call(this);
    notifyListeners();
  }

  Map<String, Object?> toJson() => {
    'autoStart': autoStart,
    'qaCheck': qaCheck,
    'cards': [for (final card in cards) card.toJson()],
  };

  static Board fromJson(
    Object? json, {
    void Function(Board board)? onSave,
    Directory? photoDir,
  }) {
    final map = json is Map ? json : const {};
    return Board(
      photoDir: photoDir,
      autoStart: map['autoStart'] == true,
      qaCheck: map['qaCheck'] == true,
      cards: [
        if (map['cards'] case final List list)
          for (final item in list) ?TaskCard.fromJson(item),
      ],
      onSave: onSave,
    );
  }
}

/// Where each project's board is kept.
abstract class BoardStore {
  Board load(String project);
}

/// One JSON file per project in `%LOCALAPPDATA%\QuestTable\board`.
class FileBoardStore implements BoardStore {
  FileBoardStore(this.dir);

  final Directory dir;

  File fileFor(String project) {
    final normal = project.replaceAll('/', '\\').toLowerCase();
    var hash = 0x811c9dc5;
    for (final unit in normal.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    final name = normal
        .split('\\')
        .lastWhere((p) => p.isNotEmpty, orElse: () => 'project')
        .replaceAll(RegExp(r'[^a-z0-9_.-]'), '_');
    return File(
      '${dir.path}${Platform.pathSeparator}'
      '$name-${hash.toRadixString(16).padLeft(8, '0')}.json',
    );
  }

  @override
  Board load(String project) {
    final file = fileFor(project);
    Object? json;
    try {
      if (file.existsSync()) json = jsonDecode(file.readAsStringSync());
    } on Object {
      json = null; // a broken file starts an empty board instead of crashing
    }
    final name = file.uri.pathSegments.last.replaceAll('.json', '');
    return Board.fromJson(
      json,
      photoDir: Directory(
        '${dir.path}${Platform.pathSeparator}photos'
        '${Platform.pathSeparator}$name',
      ),
      onSave: (board) {
        dir.createSync(recursive: true);
        file.writeAsStringSync(jsonEncode(board.toJson()));
      },
    );
  }
}

/// Keeps boards in memory: for tests and the web preview.
class MemoryBoardStore implements BoardStore {
  final Map<String, Board> boards = {};

  @override
  Board load(String project) => boards[project.toLowerCase()] ??= Board();
}

/// The Branch Master: the character who keeps the dev team's board. Not an
/// agent; read from `config/board.yaml`.
class BoardManager {
  const BoardManager({
    this.title = 'Branch Master',
    this.name = 'Branch Master',
    String? short,
    this.avatar,
  }) : short = short ?? name;

  final String title;
  final String name;

  /// Used in short lines, e.g. "Merlin: 3 tasks waiting".
  final String short;
  final String? avatar;

  /// Reads the character under [key] (`manager` in board.yaml, `hr` in
  /// hr.yaml); [fallbackTitle] when the file has none.
  static BoardManager parse(
    String yaml, {
    String key = 'manager',
    String fallbackTitle = 'Branch Master',
  }) {
    final doc = loadYaml(yaml);
    final manager = doc is Map ? doc[key] : null;
    if (manager is! Map) {
      return BoardManager(title: fallbackTitle, name: fallbackTitle);
    }
    String? text(String key) {
      final value = manager[key];
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }

    final title = text('title') ?? fallbackTitle;
    return BoardManager(
      title: title,
      name: text('name') ?? title,
      short: text('short'),
      avatar: text('avatar'),
    );
  }
}
