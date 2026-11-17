import 'package:flutter/material.dart';

import '../../agents/status_line.dart';
import '../../graph/graph_index.dart';
import '../../graph/import_graph_view.dart';
import '../../graph/quest_graph.dart';
import '../../theme/app_theme.dart';
import '../agent_stats.dart';
import '../chat_item.dart';
import '../quest_session.dart';
import 'speaker_avatar.dart';

/// The panel that slides in from the right: the environment, then for each
/// agent its usage, context, tokens, runs and the files it changed.
class InsightsPanel extends StatelessWidget {
  const InsightsPanel({required this.session, required this.open, super.key});

  final QuestSession session;
  final bool open;

  static const width = 300.0;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    // The content keeps its full width while the panel slides, so nothing
    // reflows mid-animation; the clip hides what's outside.
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: open ? width : 0,
      decoration: BoxDecoration(
        gradient: quest.panelGradient,
        border: Border(left: BorderSide(color: quest.border)),
      ),
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.centerLeft,
          minWidth: width,
          maxWidth: width,
          // Only built while open, so a closed panel costs nothing.
          // A Material layer above the gradient, so hover and press
          // highlights (InkWell) show instead of being painted under it.
          child: open
              ? Material(
                  type: MaterialType.transparency,
                  child: _content(context),
                )
              : const SizedBox(),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final chat = session.chat;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
      children: [
        Row(
          children: [
            const Expanded(child: _SectionTitle('Environment')),
            IconButton(
              tooltip: 'Refresh account usage',
              onPressed: session.refreshUsage,
              icon: const Icon(Icons.refresh, size: 19),
            ),
          ],
        ),
        const _Row(icon: Icons.laptop_windows_outlined, text: 'This computer'),
        _Row(
          icon: Icons.folder_outlined,
          text: session.projectName ?? 'No project open',
          detail: _parentFolder(session.projectDir),
        ),
        _Row(
          icon: Icons.account_tree_outlined,
          text:
              session.branch ??
              (session.projectDir == null ? '–' : 'No git branch'),
        ),
        const _Divider(),
        _QuestSummary(
          stats: [for (final tool in AgentTool.values) chat.stats(tool)],
          handovers: chat.handovers,
        ),
        Row(
          children: [
            const Expanded(
              child: Text('Automatic handover', style: TextStyle(fontSize: 13)),
            ),
            Transform.scale(
              scale: 0.75,
              child: Switch(
                value: session.autoHandover,
                onChanged: session.setAutoHandover,
              ),
            ),
          ],
        ),
        if (session.graph case final graph?) ...[
          const _Divider(),
          _GraphSection(
            key: ValueKey(graph.root),
            session: session,
            graph: graph,
            projectDir: session.projectDir,
            onOpen: session.openOutput,
          ),
        ],
        const _Divider(),
        const _SectionTitle('Ponytail'),
        for (final tool in AgentTool.values)
          _Row(
            icon: Icons.content_cut,
            text: chat.role.speaker(tool).name,
            detail: session.ponytail.forTool(tool)
                ? session.settingsFor(tool).ponytail.label
                : 'not installed: ${tool == AgentTool.claude ? 'claude plugin install' : 'codex plugin add'} ponytail@ponytail',
          ),
        for (final tool in AgentTool.values) ...[
          const _Divider(),
          _AgentSection(
            speaker: chat.role.speaker(tool),
            stats: chat.stats(tool),
            usagePercent: chat.usagePercent(tool),
            usageResets: chat.usageResets(tool),
            usageHint:
                session.usageStatus[tool] ??
                'Use refresh to check account usage',
            projectDir: session.projectDir,
            onOpen: session.openOutput,
          ),
        ],
      ],
    );
  }

  static String? _parentFolder(String? dir) {
    if (dir == null) return null;
    final cut = dir.replaceAll('/', '\\').lastIndexOf('\\');
    return cut > 0 ? dir.substring(0, cut) : null;
  }
}

class _AgentSection extends StatelessWidget {
  const _AgentSection({
    required this.speaker,
    required this.stats,
    required this.usagePercent,
    required this.usageResets,
    required this.usageHint,
    required this.projectDir,
    required this.onOpen,
  });

  final Speaker speaker;
  final AgentStats stats;
  final double? usagePercent;
  final String? usageResets;
  final String usageHint;
  final String? projectDir;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final muted = TextStyle(fontSize: 12.5, color: quest.muted);
    final context0 = stats.contextPercent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SpeakerAvatar(speaker, size: 26),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                speaker.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                speaker.tool.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: muted,
              ),
            ),
            if (stats.runs > 0) _StatusChip(stats),
          ],
        ),
        const SizedBox(height: 12),
        _Meter(
          label: 'Usage',
          percent: usagePercent,
          detail: usageResets == null
              ? usageHint
              : '$usageHint · resets $usageResets',
          unknownHint: usageHint,
        ),
        const SizedBox(height: 10),
        _Meter(
          label: 'Context',
          percent: context0,
          detail: stats.contextTokens == null || stats.contextWindow == null
              ? null
              : '${formatCount(stats.contextTokens!)} of '
                    '${formatCount(stats.contextWindow!)}',
          emptyLabel: stats.sessionId == null ? 'Not started' : 'Unavailable',
          unknownHint: stats.sessionId == null
              ? 'Start a quest to measure its context'
              : 'Waiting for context data from this quest',
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: _Figure('Tokens', formatCount(stats.totalTokens))),
            Expanded(child: _Figure('Runs', '${stats.runs}')),
            Expanded(child: _Figure('Tool calls', '${stats.toolCalls}')),
          ],
        ),
        if (stats.runs > 0) ...[
          const SizedBox(height: 4),
          Text(
            '${formatCount(stats.inputTokens)} new · '
            '${formatCount(stats.cachedTokens)} cached · '
            '${formatCount(stats.outputTokens)} out · '
            '${formatDuration(stats.durationMs)}'
            '${stats.graphContexts > 0 ? ' · Quest Graph context ×${stats.graphContexts}' : ''}'
            '${stats.graphCalls > 0 ? ' · ${stats.graphCalls} Quest Graph calls' : ''}'
            '${stats.failedRuns > 0 ? ' · ${stats.failedRuns} failed' : ''}',
            style: TextStyle(fontSize: 11.5, color: context.quest.muted),
          ),
        ],
        const SizedBox(height: 14),
        Text(
          'Outputs',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: quest.muted,
          ),
        ),
        const SizedBox(height: 4),
        if (stats.outputs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text('No files changed yet', style: muted),
          )
        else
          for (final path in stats.outputs.toList().reversed)
            _OutputRow(
              label: displayOutputPath(path, projectDir: projectDir),
              onTap: () => onOpen(path),
            ),
      ],
    );
  }
}

/// A small ring with "Usage 38%" and "resets Nov 16, 1:39am", or a hint when unknown.
class _Meter extends StatelessWidget {
  const _Meter({
    required this.label,
    required this.percent,
    required this.unknownHint,
    this.detail,
    this.emptyLabel = 'Unavailable',
  });

  final String label;
  final double? percent;
  final String unknownHint;
  final String? detail;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final value = percent;
    final color = value == null
        ? quest.muted
        : value >= 90
        ? quest.removed
        : value >= 70
        ? quest.warning
        : quest.accent;
    final shown = value == null
        ? emptyLabel
        : value > 0 && value < 1
        ? '<1%'
        : '${value.round()}%';

    return Row(
      children: [
        SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(
            value: (value ?? 0) / 100,
            strokeWidth: 3,
            strokeCap: StrokeCap.round,
            color: color,
            backgroundColor: quest.border,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    shown,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ],
              ),
              Text(
                value == null ? unknownHint : detail ?? '',
                style: TextStyle(fontSize: 11.5, color: quest.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Quest Graph: how up to date the project's index is, and a search box to
/// try it. Results open the file.
class _GraphSection extends StatefulWidget {
  const _GraphSection({
    required this.session,
    required this.graph,
    required this.projectDir,
    required this.onOpen,
    super.key,
  });

  final QuestSession session;
  final QuestGraph graph;
  final String? projectDir;
  final ValueChanged<String> onOpen;

  @override
  State<_GraphSection> createState() => _GraphSectionState();
}

class _GraphSectionState extends State<_GraphSection> {
  final _query = TextEditingController();
  List<SearchHit>? _hits;
  String? _error;
  int _searchId = 0;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search(String text) async {
    final id = ++_searchId;
    if (text.trim().isEmpty) {
      setState(() => _hits = null);
      return;
    }
    try {
      final hits = await widget.graph.search(text, limit: 8);
      if (mounted && id == _searchId) {
        setState(() {
          _hits = hits;
          _error = null;
        });
      }
    } on Object catch (error) {
      if (mounted && id == _searchId) setState(() => _error = '$error');
    }
  }

  String _status() {
    final graph = widget.graph;
    if (graph.error != null) return 'Indexing failed: ${graph.error}';
    final report = graph.lastReport;
    if (report == null) return 'Indexing the project…';
    final time = graph.updatedAt;
    String two(int n) => n.toString().padLeft(2, '0');
    final at = time == null
        ? ''
        : ' · updated ${two(time.hour)}:${two(time.minute)}';
    return '${graph.isIndexing ? 'Updating… · ' : ''}'
        '${report.files} files$at · ${report.milliseconds} ms'
        '${report.skipped > 0 ? ' · ${report.skipped} skipped' : ''}';
  }

  Future<void> _openImportGraph(BuildContext context) async {
    final graph = await widget.graph.importGraph();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(32),
        child: SizedBox(
          width: 900,
          height: 650,
          child: Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: ImportGraphView(graph: graph, onOpen: widget.onOpen),
              ),
              Positioned(
                right: 4,
                top: 4,
                child: IconButton.filledTonal(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final muted = TextStyle(fontSize: 12, color: quest.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: _SectionTitle('Quest Graph')),
            IconButton(
              tooltip: 'View the import graph',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              onPressed: () => _openImportGraph(context),
              icon: const Icon(Icons.account_tree_outlined),
            ),
          ],
        ),
        Text(_status(), style: muted),
        for (final tool in AgentTool.values)
          Row(
            children: [
              Expanded(
                child: Text(
                  '${widget.session.chat.role.speaker(tool).name} uses it',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              Transform.scale(
                scale: 0.75,
                child: Switch(
                  value: widget.session.questGraphFor(tool),
                  onChanged: (on) => widget.session.setQuestGraph(tool, on),
                ),
              ),
            ],
          ),
        const SizedBox(height: 8),
        TextField(
          controller: _query,
          onChanged: _search,
          style: const TextStyle(fontSize: 13.5),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search the project…',
            prefixIcon: const Icon(Icons.search, size: 18),
            prefixIconConstraints: const BoxConstraints(minWidth: 34),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(error, style: muted.copyWith(color: quest.removed)),
          )
        else if (_hits case final hits?) ...[
          const SizedBox(height: 6),
          if (hits.isEmpty) Text('No matches', style: muted),
          for (final hit in hits)
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => widget.onOpen(hit.path),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hit.path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                    Text(
                      hit.snippet.replaceAll(RegExp(r'\s+'), ' '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// Totals for the open quest, across both agents: the baseline for
/// measuring optimizations such as Quest Graph later.
class _QuestSummary extends StatelessWidget {
  const _QuestSummary({required this.stats, required this.handovers});

  final List<AgentStats> stats;
  final int handovers;

  @override
  Widget build(BuildContext context) {
    int sum(int Function(AgentStats s) pick) =>
        stats.fold(0, (total, s) => total + pick(s));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle('This quest'),
        Row(
          children: [
            Expanded(
              child: _Figure('Tokens', formatCount(sum((s) => s.totalTokens))),
            ),
            Expanded(
              child: _Figure('Tool calls', '${sum((s) => s.toolCalls)}'),
            ),
            Expanded(
              child: _Figure('Time', formatDuration(sum((s) => s.durationMs))),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _Figure('Runs', '${sum((s) => s.runs)}')),
            Expanded(child: _Figure('Failed', '${sum((s) => s.failedRuns)}')),
            Expanded(child: _Figure('Handovers', '$handovers')),
          ],
        ),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: TextStyle(fontSize: 12, color: context.quest.muted)),
      Text(
        value,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ],
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip(this.stats);

  final AgentStats stats;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final (String label, Color color) = stats.lastFailed == true
        ? ('Failed', quest.removed)
        : switch (stats.lastStatus) {
            RoleStatus.done => ('Done', quest.added),
            RoleStatus.needsFix => ('Needs fix', quest.warning),
            RoleStatus.blocked => ('Blocked', quest.removed),
            null => ('No status', quest.muted),
          };
    return Tooltip(
      message: 'Last run',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ),
    );
  }
}

class _OutputRow extends StatelessWidget {
  const _OutputRow({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Tooltip(
        message: 'Open $label',
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Icon(Icons.description_outlined, size: 16, color: quest.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.icon, required this.text, this.detail});

  final IconData icon;
  final String text;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 17, color: quest.muted),
          const SizedBox(width: 12),
          Flexible(
            child: Text.rich(
              TextSpan(
                text: text,
                children: [
                  if (detail != null)
                    TextSpan(
                      text: ' · $detail',
                      style: TextStyle(color: quest.muted),
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Divider(height: 1, color: context.quest.border),
  );
}

/// "0s", "42s", "3m 05s", "1h 02m".
String formatDuration(int ms) {
  final seconds = ms ~/ 1000;
  String two(int n) => n.toString().padLeft(2, '0');
  if (seconds < 60) return '${seconds}s';
  final minutes = seconds ~/ 60;
  if (minutes < 60) return '${minutes}m ${two(seconds % 60)}s';
  return '${minutes ~/ 60}h ${two(minutes % 60)}m';
}

/// "950", "31.8k", "1M", "1.5M".
String formatCount(int n) {
  String trim(double value) {
    final text = value.toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  if (n < 1000) return '$n';
  if (n < 1000000) return '${trim(n / 1000)}k';
  return '${trim(n / 1000000)}M';
}
