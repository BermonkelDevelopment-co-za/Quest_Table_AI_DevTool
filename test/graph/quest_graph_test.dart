import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/graph/quest_graph.dart';

void main() {
  late Directory project;
  late Directory store;
  late QuestGraph graph;

  void write(String path, String content) {
    final file = File('${project.path}/$path');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
  }

  /// Waits until [check] passes, or fails after [timeout].
  Future<void> eventually(
    Future<bool> Function() check, {
    // Generous: the whole suite runs in parallel and slows things down.
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      if (await check()) return;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    fail('condition not reached within $timeout');
  }

  setUp(() {
    project = Directory.systemTemp.createTempSync('qt_qg_project_');
    store = Directory.systemTemp.createTempSync('qt_qg_store_');
    write('lib/main.dart', 'void main() => runApp(QuestApp());');
    graph = QuestGraph(
      root: project.path,
      dbPath: QuestGraph.dbPathFor(project.path, store.path),
    );
  });

  tearDown(() async {
    graph.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    project.deleteSync(recursive: true);
    store.deleteSync(recursive: true);
  });

  test('indexes and searches in the background', () async {
    await graph.refresh();
    expect(graph.lastReport?.files, 1);
    expect(graph.updatedAt, isNotNull);
    expect(graph.isIndexing, isFalse);
    expect((await graph.search('QuestApp')).single.path, 'lib/main.dart');
  });

  test(
    'picks up a saved file through the folder watcher',
    () async {
      graph.start();
      await eventually(() async => graph.lastReport != null);

      write('lib/settings.dart', 'class SettingsScreen {}');
      await eventually(
        () async => (await graph.search('SettingsScreen')).isNotEmpty,
      );
      expect(graph.lastReport?.files, 2);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'waits while paused and catches up on resume',
    () async {
      graph.start();
      // Pausing stops new scans, not one already running, so start from idle:
      // no scan running for a full debounce period plus margin.
      var idleSince = DateTime.now();
      await eventually(() async {
        if (graph.isIndexing || graph.lastReport == null) {
          idleSince = DateTime.now();
        }
        return DateTime.now().difference(idleSince) >
            const Duration(seconds: 2);
      });

      graph.pause(); // an agent run starts
      write('lib/agent_work.dart', 'class AgentWork {}');
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(await graph.search('AgentWork'), isEmpty);

      graph.resume(); // the run ended
      await eventually(
        () async => (await graph.search('AgentWork')).isNotEmpty,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('index files are named per project and kept apart', () {
    final a = QuestGraph.dbPathFor(r'C:\apps\demo', r'D:\graph');
    final b = QuestGraph.dbPathFor(r'C:\other\demo', r'D:\graph');
    expect(a, startsWith(r'D:\graph\demo-'));
    expect(a, endsWith('.sqlite'));
    expect(a, isNot(b));
    expect(QuestGraph.dbPathFor('c:/APPS/demo', r'D:\graph'), a);
  });
}
