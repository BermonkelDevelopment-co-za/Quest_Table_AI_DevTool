import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'chat_controller.dart';
import 'chat_item.dart';
import 'widgets/chat_entries.dart';
import 'widgets/composer.dart';
import 'widgets/limit_card.dart';
import 'widgets/message_markdown.dart';
import 'widgets/step_group_tile.dart';

/// The main chat: a header, the conversation in a centred column, and the
/// limit card and prompt box at the bottom.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    required this.controller,
    required this.projectName,
    super.key,
  });

  final ChatController controller;
  final String projectName;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  static const _columnWidth = 780.0;
  ChatController get _chat => widget.controller;

  @override
  void initState() {
    super.initState();
    _chat.addListener(_onChange);
  }

  @override
  void dispose() {
    _chat.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() => setState(() {});

  void _send(String text) {
    _chat.addPrompt(text);
    // Running agents isn't wired up yet; say so instead of pretending.
    _chat.addSystemNote(
      "Agents aren't connected yet, so this quest wasn't sent anywhere.",
    );
  }

  void _handOver(LimitNotice notice) {
    _chat.handOver(
      from: notice.agent,
      to: notice.agent.other,
      reason: '${notice.agent.label} ran out of usage',
    );
  }

  @override
  Widget build(BuildContext context) {
    final notice = _chat.limitNotice;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _Header(projectName: widget.projectName, chat: _chat),
            Expanded(
              // Reversed so the chat opens at the newest message and stays
              // there as new messages arrive.
              child: ListView(
                reverse: true,
                padding: const EdgeInsets.symmetric(vertical: 24),
                children: [
                  for (final entry in _entries(context).reversed)
                    _centered(
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: entry,
                      ),
                    ),
                ],
              ),
            ),
            _centered(
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  children: [
                    if (notice != null) ...[
                      LimitCard(
                        notice: notice,
                        onHandOver: () => _handOver(notice),
                        onDismiss: _chat.dismissLimitNotice,
                      ),
                      const SizedBox(height: 10),
                    ],
                    Composer(
                      agent: _chat.activeAgent,
                      role: _chat.role,
                      enabled: !_chat.isRunning,
                      onAgentChanged: _chat.selectAgent,
                      onSend: _send,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Builds the chat entries, adding an agent label whenever a different tool
  /// starts talking.
  List<Widget> _entries(BuildContext context) {
    final entries = <Widget>[];
    AgentTool? lastSpeaker;

    void labelFor(AgentTool agent) {
      if (agent != lastSpeaker) {
        entries.add(AgentLabel(agent: agent, role: _chat.role));
        lastSpeaker = agent;
      }
    }

    for (final item in _chat.items) {
      switch (item) {
        case UserPrompt():
          entries.add(UserPromptBubble(item));
          lastSpeaker = null;
        case AgentReply():
          labelFor(item.agent);
          entries.add(MessageMarkdown(item.text));
        case StepGroup():
          labelFor(item.agent);
          entries.add(StepGroupTile(item));
        case RunSummary():
          entries.add(RunSummaryLine(item));
        case HandoverNote():
          entries.add(HandoverDivider(item));
          lastSpeaker = null;
        case SystemNote():
          entries.add(SystemNoteLine(item));
      }
    }
    return entries;
  }

  /// A full-width column of at most [_columnWidth], centred in the window.
  /// The full width makes short entries (like a step row) start at the left
  /// edge of the column instead of being centred on their own.
  Widget _centered(Widget child) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _columnWidth),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: child,
      ),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.projectName, required this.chat});

  final String projectName;
  final ChatController chat;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: quest.border)),
      ),
      child: Row(
        children: [
          Icon(Icons.folder_outlined, size: 18, color: quest.accent),
          const SizedBox(width: 8),
          Text(
            projectName,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          Icon(Icons.expand_more, size: 18, color: quest.muted),
          if (chat.isPreview) ...[
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                border: Border.all(color: quest.border),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Preview · sample conversation',
                style: TextStyle(fontSize: 12, color: quest.muted),
              ),
            ),
          ],
          const Spacer(),
          for (final tool in AgentTool.values) ...[
            _UsagePill(tool: tool, percent: chat.usagePercent(tool)),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

/// "Codex ▰▰▰▱ 72%" in the header.
class _UsagePill extends StatelessWidget {
  const _UsagePill({required this.tool, required this.percent});

  final AgentTool tool;
  final double? percent;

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

    return Tooltip(
      message: value == null
          ? '${tool.label} usage unknown'
          : '${tool.label}: ${value.round()}% of the current window used',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          border: Border.all(color: quest.border),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tool.label,
              style: TextStyle(fontSize: 12.5, color: quest.muted),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 44,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: (value ?? 0) / 100,
                  minHeight: 5,
                  color: color,
                  backgroundColor: quest.border,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              value == null ? '–' : '${value.round()}%',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
