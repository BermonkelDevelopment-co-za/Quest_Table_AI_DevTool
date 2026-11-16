// Indexes real project folders and prints file counts and timings. Reads only;
// the index goes to a temp folder. Opt-in:
//
//   QT_BENCH="C:\flutterapps\quest_table;C:\flutterapps\other" flutter test test/real/graph_benchmark_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/graph/graph_index.dart';

void main() {
  final paths = (Platform.environment['QT_BENCH'] ?? '')
      .split(';')
      .where((p) => p.trim().isNotEmpty)
      .toList();

  test('index real projects', () {
    final store = Directory.systemTemp.createTempSync('qt_bench_');
    addTearDown(() => store.deleteSync(recursive: true));
    for (final (i, root) in paths.indexed) {
      final index = GraphIndex.open('${store.path}/$i.sqlite');
      final first = index.update(root);
      final second = index.update(root);
      final clock = Stopwatch()..start();
      final hits = index.search('main');
      final searchMs = clock.elapsedMilliseconds;
      final dbKb = File('${store.path}/$i.sqlite').lengthSync() ~/ 1024;
      index.close();
      stdout.writeln(
        '$root: ${first.files} files (${first.skipped} skipped) '
        'first ${first.milliseconds} ms, unchanged ${second.milliseconds} ms, '
        'search $searchMs ms (${hits.length} hits), db ~$dbKb KB',
      );
    }
  }, skip: paths.isEmpty ? 'Set QT_BENCH to run' : false);
}
