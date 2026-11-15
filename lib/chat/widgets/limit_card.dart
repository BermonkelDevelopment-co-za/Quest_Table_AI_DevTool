import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../chat_item.dart';
import '../step_labels.dart';

/// Shown above the composer when a tool is out of usage, with the reset time
/// and a button to hand the quest to the other tool.
class LimitCard extends StatelessWidget {
  const LimitCard({
    required this.notice,
    required this.from,
    required this.to,
    required this.onHandOver,
    required this.onDismiss,
    super.key,
  });

  final LimitNotice notice;

  /// The character who ran out, e.g. Codey.
  final Speaker from;

  /// Who takes over, e.g. Clyde; null when the role has no backup.
  final Speaker? to;
  final VoidCallback onHandOver;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final agent = notice.agent;
    final resets = notice.resetsAt == null
        ? 'It resets later.'
        : 'It resets on ${formatResetTime(notice.resetsAt!)}.';

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
      decoration: BoxDecoration(
        color: quest.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: quest.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final message = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.hourglass_bottom,
                  size: 20,
                  color: quest.warning,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${agent.label} is out of usage',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(switch (to) {
                      final to? =>
                        '$resets Hand the quest from ${from.name} to '
                            '${to.name}, or wait.',
                      null =>
                        '$resets ${from.name} has no backup, so wait '
                            'for the reset.',
                    }, style: TextStyle(fontSize: 13.5, color: quest.muted)),
                  ],
                ),
              ),
            ],
          );
          final buttons = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton(onPressed: onDismiss, child: const Text('Wait')),
              if (to case final to?) ...[
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: onHandOver,
                  icon: const Icon(Icons.swap_horiz, size: 18),
                  label: Text('Hand over to ${to.name}'),
                ),
              ],
            ],
          );

          // Side by side when there's room, buttons underneath otherwise.
          if (constraints.maxWidth >= 640) {
            return Row(
              children: [
                Expanded(child: message),
                const SizedBox(width: 16),
                buttons,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              message,
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerRight, child: buttons),
            ],
          );
        },
      ),
    );
  }
}
