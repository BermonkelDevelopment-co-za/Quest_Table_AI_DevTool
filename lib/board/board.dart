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
  done('Done');

  const BoardColumn(this.label);
  final String label;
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
  });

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

  static const queued = 'Queued';

  /// What the agent gets when the card is started.
  String get prompt => text.trim().isEmpty ? title : '$title\n\n${text.trim()}';

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    if (text.isNotEmpty) 'text': text,
    'column': column.name,
    if (agent != null) 'agent': agent!.name,
    if (questId != null) 'questId': questId,
    if (badge != null) 'badge': badge,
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
    );
  }
}

/// One project's task board. Every change is saved straight away.
class Board extends ChangeNotifier {
  Board({List<TaskCard>? cards, this.autoStart = false, this.onSave})
    : cards = cards ?? [];

  /// Done only keeps this many cards; older ones are dropped (their quests
  /// stay in the history).
  static const doneLimit = 25;

  final List<TaskCard> cards;

  /// Start cards dropped on an agent without asking first.
  bool autoStart;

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
        }
      }
    }
    changed();
  }

  void remove(TaskCard card) {
    cards.remove(card);
    changed();
  }

  void setAutoStart(bool on) {
    autoStart = on;
    changed();
  }

  /// Saves and redraws after a change made directly on a card.
  void changed() {
    onSave?.call(this);
    notifyListeners();
  }

  Map<String, Object?> toJson() => {
    'autoStart': autoStart,
    'cards': [for (final card in cards) card.toJson()],
  };

  static Board fromJson(Object? json, {void Function(Board board)? onSave}) {
    final map = json is Map ? json : const {};
    return Board(
      autoStart: map['autoStart'] == true,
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
    return Board.fromJson(
      json,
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
