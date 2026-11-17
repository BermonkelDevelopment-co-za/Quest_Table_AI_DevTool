import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'graph_index.dart';

/// Quest Graph for one open project: keeps the [GraphIndex] up to date in
/// the background and answers searches. All SQLite work runs in a separate
/// isolate, so the UI never waits on it.
class QuestGraph extends ChangeNotifier {
  QuestGraph({required this.root, required this.dbPath});

  /// The project folder.
  final String root;

  /// Where the index lives (outside the project).
  final String dbPath;

  /// Changes are collected for this long before re-indexing.
  static const debounce = Duration(milliseconds: 750);

  IndexReport? _lastReport;
  IndexReport? get lastReport => _lastReport;

  DateTime? _updatedAt;
  DateTime? get updatedAt => _updatedAt;

  bool _indexing = false;
  bool get isIndexing => _indexing;

  String? _error;
  String? get error => _error;

  bool _paused = false;
  bool _dirty = false;
  bool _closed = false;
  Future<void>? _running;
  Timer? _debounceTimer;
  StreamSubscription<FileSystemEvent>? _watch;

  /// The index's file for [root] in [graphDir]: the folder's name plus a
  /// short hash of its full path, so two folders called "app" don't clash.
  static String dbPathFor(String root, String graphDir) {
    final normal = root.replaceAll('/', '\\').toLowerCase();
    var hash = 0x811c9dc5;
    for (final unit in normal.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    final name = normal
        .split('\\')
        .lastWhere((p) => p.isNotEmpty, orElse: () => 'project')
        .replaceAll(RegExp(r'[^a-z0-9_.-]'), '_');
    return '$graphDir${Platform.pathSeparator}'
        '$name-${hash.toRadixString(16).padLeft(8, '0')}.sqlite';
  }

  /// Indexes once, then follows changes in the folder.
  void start() {
    unawaited(refresh());
    try {
      _watch = Directory(root)
          .watch(recursive: true)
          .where((event) => !_isIgnored(event.path))
          .listen((_) => _changed(), onError: (_) {});
    } on FileSystemException {
      // No watching: the index still updates after each agent run.
    }
  }

  /// While an agent runs, changes are only remembered; [resume] catches up.
  /// A re-index that was about to start waits too.
  void pause() {
    _paused = true;
    if (_debounceTimer?.isActive ?? false) _dirty = true;
    _debounceTimer?.cancel();
  }

  void resume() {
    _paused = false;
    if (_dirty) unawaited(refresh());
  }

  void _changed() {
    _dirty = true;
    if (_paused || _closed) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, () {
      if (!_paused) unawaited(refresh());
    });
  }

  /// Brings the index up to date. Calls during a running update wait for it
  /// and then run once more, so no change is missed. If the graph was paused
  /// meanwhile, that extra run is left to [resume].
  Future<void> refresh() async {
    if (_closed) return;
    final running = _running;
    if (running != null) {
      _dirty = true;
      await running;
      if (!_dirty || _closed || _paused) return;
    }
    _dirty = false;
    final update = _update();
    _running = update;
    await update;
    if (identical(_running, update)) _running = null;
  }

  Future<void> _update() async {
    _indexing = true;
    notifyListeners();
    final root = this.root, dbPath = this.dbPath;
    try {
      final report = await Isolate.run(() {
        final index = GraphIndex.open(dbPath);
        try {
          return index.update(root);
        } finally {
          index.close();
        }
      });
      _lastReport = report;
      _updatedAt = DateTime.now();
      _error = null;
    } on Object catch (error) {
      _error = '$error';
      _dirty = true; // try again on the next change or resume
    } finally {
      _indexing = false;
      if (!_closed) notifyListeners();
    }
  }

  /// Searches the index (in the background isolate).
  Future<List<SearchHit>> search(String query, {int limit = 10}) {
    final dbPath = this.dbPath;
    return Isolate.run(() {
      final index = GraphIndex.open(dbPath);
      try {
        return index.search(query, limit: limit);
      } finally {
        index.close();
      }
    });
  }

  /// Ranked search where files may match only some of the words (for task
  /// descriptions). In the background isolate.
  Future<List<SearchHit>> searchAny(String task, {int limit = 8}) {
    final dbPath = this.dbPath;
    return Isolate.run(() {
      final index = GraphIndex.open(dbPath);
      try {
        return index.searchAny(task, limit: limit);
      } finally {
        index.close();
      }
    });
  }

  /// The Dart import graph, for the import graph view. In the background
  /// isolate.
  Future<ImportGraph> importGraph() {
    final dbPath = this.dbPath;
    return Isolate.run(() {
      final index = GraphIndex.open(dbPath);
      try {
        return index.importGraph();
      } finally {
        index.close();
      }
    });
  }

  /// Changes inside ignored folders (.git, build…) don't trigger indexing.
  static bool _isIgnored(String path) =>
      path.split(RegExp(r'[\\/]')).any(GraphIndex.ignoredDirs.contains);

  void close() {
    _closed = true;
    _debounceTimer?.cancel();
    unawaited(_watch?.cancel());
  }

  @override
  void dispose() {
    close();
    super.dispose();
  }
}

/// Creates the Quest Graph for a project folder; null keeps it off.
typedef GraphFactory = QuestGraph? Function(String projectDir);
