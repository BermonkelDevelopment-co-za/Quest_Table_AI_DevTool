import 'package:flutter/material.dart';

import '../chat/quest_session.dart';
import '../theme/app_theme.dart';
import 'graph_index.dart';
import 'import_graph_view.dart';

/// The Quest Graph map on the prompt bar, like Stimulation II: the bar's
/// width, flush on top of it, square corners. Opened from the jutsu scroll,
/// Insights or /jutsuQuestGraph.
class QuestGraphPanel extends StatefulWidget {
  const QuestGraphPanel({
    required this.session,
    required this.open,
    required this.maxHeight,
    super.key,
  });

  final QuestSession session;
  final bool open;
  final double maxHeight;

  @override
  State<QuestGraphPanel> createState() => _QuestGraphPanelState();
}

class _QuestGraphPanelState extends State<QuestGraphPanel> {
  Future<ImportGraph>? _graph;

  @override
  void didUpdateWidget(QuestGraphPanel old) {
    super.didUpdateWidget(old);
    // Read the map fresh each time it opens.
    if (widget.open && !old.open) _graph = null;
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final height = widget.maxHeight.clamp(220.0, 520.0);
    final graph = widget.session.graph;
    if (widget.open && graph != null) _graph ??= graph.importGraph();
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      height: widget.open ? height : 0,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: height,
          maxHeight: height,
          child: !widget.open
              ? const SizedBox()
              : Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: quest.border),
                  ),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: graph == null
                            ? Center(
                                child: Text(
                                  'Open a project to see its map.',
                                  style: TextStyle(color: quest.muted),
                                ),
                              )
                            : FutureBuilder<ImportGraph>(
                                future: _graph,
                                builder: (context, snapshot) =>
                                    switch (snapshot) {
                                      AsyncSnapshot(:final data?) =>
                                        ImportGraphView(
                                          graph: data,
                                          onOpen: widget.session.openOutput,
                                        ),
                                      AsyncSnapshot(:final error?) => Center(
                                        child: Text(
                                          "Couldn't read the map: $error",
                                        ),
                                      ),
                                      _ => const Center(
                                        child: CircularProgressIndicator(),
                                      ),
                                    },
                              ),
                      ),
                      Positioned(
                        right: 4,
                        top: 4,
                        child: IconButton.filledTonal(
                          tooltip: 'Close the map',
                          onPressed: () => widget.session.setGraphOpen(false),
                          icon: const Icon(Icons.close, size: 18),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
