import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../chat_item.dart';
import '../step_labels.dart';

/// A collapsed row like "Read 2 files, ran a command +11 −5 ›" that opens to
/// show each step, and each step opens to show its output.
class StepGroupTile extends StatefulWidget {
  const StepGroupTile(this.group, {super.key});

  final StepGroup group;

  @override
  State<StepGroupTile> createState() => _StepGroupTileState();
}

class _StepGroupTileState extends State<StepGroupTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final steps = widget.group.steps;
    final changes = lineChanges(steps);
    final label = TextStyle(color: quest.muted, fontSize: 14);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: Text(summarizeSteps(steps), style: label)),
                if (changes.added > 0)
                  Text(
                    '  +${changes.added}',
                    style: label.copyWith(color: quest.added),
                  ),
                if (changes.removed > 0)
                  Text(
                    '  −${changes.removed}',
                    style: label.copyWith(color: quest.removed),
                  ),
                const SizedBox(width: 4),
                if (widget.group.isRunning)
                  const _Spinner()
                else
                  Icon(
                    _expanded ? Icons.expand_more : Icons.chevron_right,
                    size: 18,
                    color: quest.muted,
                  ),
              ],
            ),
          ),
        ),
        if (_expanded)
          Container(
            margin: const EdgeInsets.only(left: 6, top: 4, bottom: 4),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: quest.border, width: 2)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (final step in steps) _StepTile(step)],
            ),
          ),
      ],
    );
  }
}

class _StepTile extends StatefulWidget {
  const _StepTile(this.step);

  final AgentStep step;

  @override
  State<_StepTile> createState() => _StepTileState();
}

class _StepTileState extends State<_StepTile> {
  bool _showOutput = false;

  static const _maxOutputChars = 4000;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final step = widget.step;
    final isCommand = stepKind(step) == StepKind.command;
    final output = step.result?.content ?? '';
    final hasOutput = output.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: hasOutput
              ? () => setState(() => _showOutput = !_showOutput)
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Icon(_icon(stepKind(step)), size: 15, color: quest.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    stepTitle(step),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: isCommand
                        ? monoStyle(
                            context,
                            size: 12.5,
                          ).copyWith(color: quest.muted)
                        : TextStyle(color: quest.muted, fontSize: 13.5),
                  ),
                ),
                const SizedBox(width: 8),
                if (step.isRunning)
                  const _Spinner()
                else if (step.failed)
                  Icon(Icons.close, size: 15, color: quest.removed)
                else
                  Icon(Icons.check, size: 15, color: quest.added),
              ],
            ),
          ),
        ),
        if (_showOutput)
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 240),
            margin: const EdgeInsets.only(left: 23, top: 2, bottom: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: quest.codeBackground,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: quest.border),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                output.length > _maxOutputChars
                    ? '${output.substring(0, _maxOutputChars)}\n…'
                    : output,
                style: monoStyle(context, size: 12),
              ),
            ),
          ),
      ],
    );
  }

  IconData _icon(StepKind kind) => switch (kind) {
    StepKind.read => Icons.description_outlined,
    StepKind.edit => Icons.edit_outlined,
    StepKind.command => Icons.terminal,
    StepKind.web => Icons.public,
    StepKind.other => Icons.build_outlined,
  };
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 13,
    height: 13,
    child: CircularProgressIndicator(
      strokeWidth: 1.8,
      color: context.quest.muted,
    ),
  );
}
