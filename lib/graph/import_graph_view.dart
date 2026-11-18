import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/galaxy_backdrop.dart';
import 'graph_index.dart';

/// Fixed palette: this view is always a dark starfield, whatever the app's
/// own light/dark theme is (like the terminal keeps its own theme).
const _dotColor = Color(0xFFB98CFF);
const _highlightColor = Color(0xFFFFD166);
const _labelColor = Colors.white70;

/// A force-directed diagram of the project's Dart import graph, styled like
/// a star field: every indexed file is a glowing dot sized by how connected
/// it is, with faint threads to what it imports. Labels stay hidden until
/// you hover, select or touch a node, so dense projects don't turn into a
/// wall of crossing lines and text. Tap a node to highlight its neighbours;
/// tap it again to open the file.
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
  String? _hovered;
  late Size _area;
  late Map<String, Offset> _positions;
  late Map<String, int> _degree;

  @override
  void initState() {
    super.initState();
    _layout();
  }

  @override
  void didUpdateWidget(covariant ImportGraphView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.graph, widget.graph)) _layout();
  }

  void _layout() {
    final nodes = widget.graph.nodes;
    // Same overall canvas size as before, so panning/zooming still feels
    // right; the layout itself is what clusters connected files together.
    final radius = max(220.0, nodes.length * 6.0);
    _area = Size.square(radius * 2 + 160);
    _positions = forceDirectedLayout(nodes, widget.graph.edges, area: _area);
    _degree = {for (final n in nodes) n: 0};
    for (final edge in widget.graph.edges) {
      _degree[edge.from] = (_degree[edge.from] ?? 0) + 1;
      _degree[edge.to] = (_degree[edge.to] ?? 0) + 1;
    }
  }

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

  double _dotRadius(String node) =>
      (5 + (_degree[node] ?? 0) * 0.7).clamp(5.0, 18.0);

  @override
  Widget build(BuildContext context) {
    final nodes = widget.graph.nodes;
    if (nodes.isEmpty) {
      return const Center(
        child: Text(
          'No Dart files indexed yet.',
          style: TextStyle(color: _labelColor),
        ),
      );
    }
    return GalaxyBackdrop(
      child: InteractiveViewer(
        constrained: false,
        minScale: 0.15,
        maxScale: 3,
        boundaryMargin: const EdgeInsets.all(200),
        child: SizedBox(
          width: _area.width,
          height: _area.height,
          child: Stack(
            children: [
              CustomPaint(
                size: _area,
                painter: _GalaxyEdgePainter(
                  edges: widget.graph.edges,
                  positions: _positions,
                  highlight: _selected,
                ),
              ),
              for (final node in nodes)
                _StarNode(
                  label: node.split('/').last,
                  path: node,
                  position: _positions[node]!,
                  radius: _dotRadius(node),
                  showLabel:
                      node == _selected || node == _hovered || _connected(node),
                  dimmed: _selected != null && !_connected(node),
                  highlighted: node == _selected || _connected(node),
                  onHover: (hovering) =>
                      setState(() => _hovered = hovering ? node : null),
                  onTap: () => _tap(node),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A deterministic Fruchterman-Reingold layout: nodes repel each other but
/// edges pull their two ends together, so connected files settle near each
/// other instead of every edge crossing a ring through the centre.
Map<String, Offset> forceDirectedLayout(
  List<String> nodes,
  List<ImportEdge> edges, {
  required Size area,
  int iterations = 150,
}) {
  if (nodes.isEmpty) return {};
  final center = Offset(area.width / 2, area.height / 2);
  if (nodes.length == 1) return {nodes.first: center};

  final random = Random(7); // fixed seed: the same layout every time
  final pos = {
    for (final n in nodes)
      n:
          center +
          Offset.fromDirection(
            random.nextDouble() * 2 * pi,
            random.nextDouble() * area.shortestSide / 2,
          ),
  };
  final margin = max(20.0, area.shortestSide * 0.02);
  final k = sqrt((area.width * area.height) / nodes.length);
  var temp = area.shortestSide / 10;

  for (var iter = 0; iter < iterations; iter++) {
    final disp = {for (final n in nodes) n: Offset.zero};

    // Every pair of nodes repels, like same-charge particles.
    for (var i = 0; i < nodes.length; i++) {
      for (var j = i + 1; j < nodes.length; j++) {
        final a = nodes[i];
        final b = nodes[j];
        var delta = pos[a]! - pos[b]!;
        var dist = delta.distance;
        if (dist < 0.01) {
          delta = Offset(random.nextDouble() - 0.5, random.nextDouble() - 0.5);
          dist = 0.01;
        }
        final d = delta / dist * (k * k / dist);
        disp[a] = disp[a]! + d;
        disp[b] = disp[b]! - d;
      }
    }

    // An edge pulls its two files together, like a spring.
    for (final edge in edges) {
      final a = pos[edge.from];
      final b = pos[edge.to];
      if (a == null || b == null || edge.from == edge.to) continue;
      final delta = a - b;
      final dist = max(0.01, delta.distance);
      final d = delta / dist * (dist * dist / k);
      disp[edge.from] = disp[edge.from]! - d;
      disp[edge.to] = disp[edge.to]! + d;
    }

    // Apply the move, capped by a cooling "temperature" so it settles.
    for (final n in nodes) {
      final d = disp[n]!;
      final dist = max(0.01, d.distance);
      final moved = pos[n]! + d / dist * min(dist, temp);
      pos[n] = Offset(
        moved.dx.clamp(margin, area.width - margin),
        moved.dy.clamp(margin, area.height - margin),
      );
    }
    temp *= 0.95;
  }
  return pos;
}

class _GalaxyEdgePainter extends CustomPainter {
  const _GalaxyEdgePainter({
    required this.edges,
    required this.positions,
    required this.highlight,
  });

  final List<ImportEdge> edges;
  final Map<String, Offset> positions;
  final String? highlight;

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
              ? _highlightColor.withValues(alpha: 0.85)
              : Colors.white.withValues(alpha: highlight == null ? 0.10 : 0.03)
          ..strokeWidth = touches ? 1.6 : 0.8,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GalaxyEdgePainter oldDelegate) =>
      oldDelegate.highlight != highlight ||
      oldDelegate.edges != edges ||
      oldDelegate.positions != positions;
}

/// One file as a glowing dot; its label only shows up when it matters.
class _StarNode extends StatelessWidget {
  const _StarNode({
    required this.label,
    required this.path,
    required this.position,
    required this.radius,
    required this.showLabel,
    required this.dimmed,
    required this.highlighted,
    required this.onHover,
    required this.onTap,
  });

  final String label;
  final String path;
  final Offset position;
  final double radius;
  final bool showLabel;
  final bool dimmed;
  final bool highlighted;
  final ValueChanged<bool> onHover;
  final VoidCallback onTap;

  static const _hitSize = 30.0;
  static const _labelWidth = 120.0;

  @override
  Widget build(BuildContext context) {
    final color = highlighted ? _highlightColor : _dotColor;
    return Positioned(
      left: position.dx - _labelWidth / 2,
      top: position.dy - _hitSize / 2,
      width: _labelWidth,
      child: Opacity(
        opacity: dimmed ? 0.2 : 1,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MouseRegion(
              onEnter: (_) => onHover(true),
              onExit: (_) => onHover(false),
              child: Tooltip(
                message: path,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTap,
                  child: SizedBox(
                    width: _hitSize,
                    height: _hitSize,
                    child: Center(
                      child: Container(
                        width: radius * 2,
                        height: radius * 2,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: color,
                          boxShadow: [
                            BoxShadow(
                              color: color.withValues(alpha: 0.75),
                              blurRadius: radius * 1.8,
                              spreadRadius: radius * 0.2,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (showLabel)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: highlighted ? _highlightColor : _labelColor,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
