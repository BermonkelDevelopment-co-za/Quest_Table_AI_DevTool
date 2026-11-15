import 'package:flutter/material.dart';

import '../../agents/status_line.dart';
import '../../theme/app_theme.dart';
import '../chat_item.dart';
import '../step_labels.dart';

/// Bernard's prompt: a soft bubble on the right.
class UserPromptBubble extends StatelessWidget {
  const UserPromptBubble(this.prompt, {super.key});

  final UserPrompt prompt;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: quest.userBubble,
            borderRadius: BorderRadius.circular(18),
          ),
          child: SelectableText(
            prompt.text,
            style: const TextStyle(fontSize: 15, height: 1.5),
          ),
        ),
      ),
    );
  }
}

/// A small "Codex · Developer" label above a tool's first reply.
class AgentLabel extends StatelessWidget {
  const AgentLabel({required this.agent, required this.role, super.key});

  final AgentTool agent;
  final String role;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Row(
      children: [
        Icon(
          agent == AgentTool.codex ? Icons.auto_awesome : Icons.auto_fix_high,
          size: 15,
          color: quest.accent,
        ),
        const SizedBox(width: 6),
        Text(
          '${agent.label} · $role',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: quest.muted,
          ),
        ),
      ],
    );
  }
}

/// "── Quest passed from Codex to Claude ──".
class HandoverDivider extends StatelessWidget {
  const HandoverDivider(this.note, {super.key});

  final HandoverNote note;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final line = Expanded(child: Divider(color: quest.border, height: 1));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          line,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              children: [
                Text(
                  'Quest passed from ${note.from.label} to ${note.to.label}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: quest.accent,
                  ),
                ),
                Text(
                  note.reason,
                  style: TextStyle(fontSize: 12, color: quest.muted),
                ),
              ],
            ),
          ),
          line,
        ],
      ),
    );
  }
}

/// A short centred line from the app itself.
class SystemNoteLine extends StatelessWidget {
  const SystemNoteLine(this.note, {super.key});

  final SystemNote note;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          border: Border.all(color: quest.border),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          note.text,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: quest.muted),
        ),
      ),
    );
  }
}

/// The muted line under a finished run: status, tokens, or the error.
class RunSummaryLine extends StatelessWidget {
  const RunSummaryLine(this.summary, {super.key});

  final RunSummary summary;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final muted = TextStyle(fontSize: 12.5, color: quest.muted);

    final (String label, Color color) = summary.isError
        ? ('Failed', quest.removed)
        : switch (summary.status) {
            RoleStatus.done => ('Done', quest.added),
            RoleStatus.needsFix => ('Needs fix', quest.warning),
            RoleStatus.blocked => ('Blocked', quest.removed),
            null => ('No status line', quest.muted),
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (summary.errorText case final error?)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: SelectableText(
              error,
              style: TextStyle(fontSize: 14, color: quest.removed),
            ),
          ),
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '${summary.agent.label} · ${summary.role} · '
              '${formatTokens(summary.usage.total)}',
              style: muted,
            ),
          ],
        ),
      ],
    );
  }
}
