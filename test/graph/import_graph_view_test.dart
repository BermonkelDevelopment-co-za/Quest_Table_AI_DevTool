import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/graph/graph_index.dart';
import 'package:quest_table/graph/import_graph_view.dart';

void main() {
  test('every node gets a distinct position inside the canvas', () {
    const nodes = [
      'lib/a.dart',
      'lib/b.dart',
      'lib/c.dart',
      'lib/d.dart',
      'lib/isolated.dart',
    ];
    const edges = [
      ImportEdge('lib/a.dart', 'lib/b.dart'),
      ImportEdge('lib/b.dart', 'lib/c.dart'),
      ImportEdge('lib/a.dart', 'lib/c.dart'),
      ImportEdge('lib/c.dart', 'lib/d.dart'),
    ];
    const area = Size(800, 800);

    final positions = forceDirectedLayout(nodes, edges, area: area);

    expect(positions.keys.toSet(), nodes.toSet());
    for (final p in positions.values) {
      expect(p.dx, inInclusiveRange(0, area.width));
      expect(p.dy, inInclusiveRange(0, area.height));
    }
    // No two files land on exactly the same spot.
    final distinct = positions.values.map((p) => '${p.dx},${p.dy}').toSet();
    expect(distinct, hasLength(nodes.length));
  });

  test('the same graph always lays out the same way (fixed seed)', () {
    const nodes = ['lib/a.dart', 'lib/b.dart', 'lib/c.dart'];
    const edges = [ImportEdge('lib/a.dart', 'lib/b.dart')];
    const area = Size(600, 600);

    final first = forceDirectedLayout(nodes, edges, area: area);
    final second = forceDirectedLayout(nodes, edges, area: area);

    for (final node in nodes) {
      expect(second[node], first[node]);
    }
  });

  test('connected files end up closer together than to an unrelated one', () {
    const nodes = ['lib/a.dart', 'lib/b.dart', 'lib/unrelated.dart'];
    const edges = [ImportEdge('lib/a.dart', 'lib/b.dart')];
    const area = Size(900, 900);

    final positions = forceDirectedLayout(nodes, edges, area: area);
    final ab = (positions['lib/a.dart']! - positions['lib/b.dart']!).distance;
    final aUnrelated =
        (positions['lib/a.dart']! - positions['lib/unrelated.dart']!).distance;

    expect(ab, lessThan(aUnrelated));
  });

  test('a single node sits at the centre', () {
    const area = Size(400, 400);
    final positions = forceDirectedLayout(
      const ['lib/only.dart'],
      const [],
      area: area,
    );
    expect(positions['lib/only.dart'], const Offset(200, 200));
  });

  test('no nodes gives no positions', () {
    expect(
      forceDirectedLayout(const [], const [], area: const Size(400, 400)),
      isEmpty,
    );
  });
}
