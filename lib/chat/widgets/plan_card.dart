import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../plan.dart';

/// The working agent's step list above the prompt bar: open circles for
/// steps to come, a spinner for the current one, a tick (and strike-through)
/// for done ones. The chat screen removes it when the run ends.
class PlanCard extends StatelessWidget {
  const PlanCard({required this.plan, super.key});

  final AgentPlan plan;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: quest.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: quest.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final step in plan.steps) _StepRow(step)],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow(this.step);

  final PlanStep step;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final done = step.status == StepStatus.completed;
    final icon = switch (step.status) {
      StepStatus.completed => Icon(
        Icons.check_circle,
        key: const ValueKey('done'),
        size: 17,
        color: quest.added,
      ),
      StepStatus.inProgress => SizedBox.square(
        key: const ValueKey('active'),
        dimension: 15,
        child: CircularProgressIndicator(strokeWidth: 1.8, color: quest.accent),
      ),
      StepStatus.pending => Icon(
        Icons.radio_button_unchecked,
        key: const ValueKey('todo'),
        size: 17,
        color: quest.muted,
      ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox.square(
            dimension: 19,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: icon,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: TextStyle(
                fontSize: 13.5,
                height: 1.35,
                color: done
                    ? quest.muted
                    : Theme.of(context).colorScheme.onSurface,
                decoration: done ? TextDecoration.lineThrough : null,
                decorationColor: quest.muted,
                fontWeight: step.status == StepStatus.inProgress
                    ? FontWeight.w600
                    : FontWeight.normal,
              ),
              child: Text(step.text),
            ),
          ),
        ],
      ),
    );
  }
}
