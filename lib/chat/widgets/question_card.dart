import 'package:flutter/material.dart';

import '../../agents/status_line.dart';
import '../../theme/app_theme.dart';
import '../chat_item.dart';
import 'speaker_avatar.dart';

/// "Clyde asks: Which storage…?" with one button per answer, above the
/// prompt bar. A click sends that answer to the agent; typing your own
/// answer in the bar works too.
class QuestionCard extends StatelessWidget {
  const QuestionCard({
    required this.question,
    required this.speaker,
    required this.onAnswer,
    required this.onDismiss,
    super.key,
  });

  final AgentQuestion question;
  final Speaker speaker;
  final ValueChanged<String> onAnswer;
  final VoidCallback onDismiss;

  static final _recommended = RegExp(
    r'\s*\(recommended\)\s*$',
    caseSensitive: false,
  );

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 12),
      decoration: BoxDecoration(
        color: quest.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: quest.accent.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: SpeakerAvatar(speaker, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${speaker.name} asks: ',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      TextSpan(text: question.text),
                    ],
                  ),
                  style: const TextStyle(fontSize: 14, height: 1.4),
                ),
              ),
              IconButton(
                tooltip: 'Hide (answer in the bar instead)',
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                onPressed: onDismiss,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          if (question.options.isNotEmpty) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 32, right: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in question.options)
                    if (_recommended.hasMatch(option))
                      FilledButton(
                        onPressed: () =>
                            onAnswer(option.replaceFirst(_recommended, '')),
                        child: Text(option.replaceFirst(_recommended, '')),
                      )
                    else
                      OutlinedButton(
                        onPressed: () => onAnswer(option),
                        child: Text(option),
                      ),
                ],
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.only(left: 32, top: 8),
            child: Text(
              'Or type your own answer below.',
              style: TextStyle(fontSize: 12, color: quest.muted),
            ),
          ),
        ],
      ),
    );
  }
}
