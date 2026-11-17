import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'graph_index.dart';

/// A circular diagram of the project's Dart import graph: every indexed
/// Dart file on a ring, with a line to each file it imports. Tap a file to
/// highlight what it touches; tap again to open it.
class ImportGraphView extends StatefulWidget {
  const ImportGraphView({required this.graph, this.onOpen, super.key});

  final ImportGraph graph;

  /// Opens the file (relative path); null when there's nowhere to open it.
  final ValueChanged<String>? onOpen;

  @override
  State<ImportGraphView> createState() => _ImportGraphViewState();
}

class _ImportGraphViewState extends State<ImportGraphView> {
  String? _selected;

  bool _connected(String node) {
    final selected = _selected;
    if (selected == null) return false;
    if (node == selected) return true;
    return widget.graph.edges.any(
      (e) =>
          (e.from == selected && e.to == node) ||
          (e.to == selected && e.from == node),
    );
  }

  void _tap(String node) {
    if (_selected == node) {
      widget.onOpen?.call(node);
      return;
    }
    setState(() => _selected = node);
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final nodes = widget.graph.nodes;
    if (nodes.isEmpty) {
      return Center(
        child: Text(
          'No Dart files indexed yet.',
          style: TextStyle(color: quest.muted),
        ),
      );
    }
    // One ring; it grows with the file count so labels don't crowd.
    final radius = max(220.0, nodes.length * 6.0);
    final size = radius * 2 + 160;
    final center = Offset(size / 2, size / 2);
    final positions = {
      for (final (i, node) in nodes.indexed)
        node:
            center +
            Offset.fromDirection(2 * pi * i / nodes.length - pi / 2, radius),
    };

    return InteractiveViewer(
      constrained: false,
      minScale: 0.15,
      maxScale: 3,
      boundaryMargin: const EdgeInsets.all(200),
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          children: [
            CustomPaint(
              size: Size(size, size),
              painter: _EdgePainter(
                edges: widget.graph.edges,
                positions: positions,
                highlight: _selected,
                lineColor: quest.border,
                highlightColor: quest.accent,
              ),
            ),
            for (final node in nodes)
              _NodeTag(
                label: node.split('/').last,
                path: node,
                position: positions[node]!,
                selected: _selected == node,
                dimmed: _selected != null && !_connected(node),
                onTap: () => _tap(node),
              ),
          ],
        ),
      ),
    );
  }
}

class _EdgePainter extends CustomPainter {
  _EdgePainter({
    required this.edges,
    required this.positions,
    required this.highlight,
    required this.lineColor,
    required this.highlightColor,
  });

  final List<ImportEdge> edges;
  final Map<String, Offset> positions;
  final String? highlight;
  final Color lineColor;
  final Color highlightColor;

  @override
  void paint(Canvas canvas, Size size) {
    for (final edge in edges) {
      final from = positions[edge.from];
      final to = positions[edge.to];
      if (from == null || to == null) continue;
      final touches =
          highlight != null && (edge.from == highlight || edge.to == highlight);
      canvas.drawLine(
        from,
        to,
        Paint()
          ..color = touches
              ? highlightColor
              : lineColor.withValues(alpha: highlight == null ? 0.45 : 0.08)
          ..strokeWidth = touches ? 1.6 : 1,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EdgePainter oldDelegate) =>
      oldDelegate.highlight != highlight || oldDelegate.edges != edges;
}

class _NodeTag extends StatelessWidget {
  const _NodeTag({
    required this.label,
    required this.path,
    required this.position,
    required this.selected,
    required this.dimmed,
    required this.onTap,
  });

  final String label;
  final String path;
  final Offset position;
  final bool selected;
  final bool dimmed;
  final VoidCallback onTap;

  static const _width = 128.0;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Positioned(
      left: position.dx - _width / 2,
      top: position.dy - 13,
      width: _width,
      child: Opacity(
        opacity: dimmed ? 0.25 : 1,
        child: Tooltip(
          message: path,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: selected
                    ? quest.accent.withValues(alpha: 0.18)
                    : quest.surface,
                border: Border.all(
                  color: selected ? quest.accent : quest.border,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: selected ? quest.accent : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
