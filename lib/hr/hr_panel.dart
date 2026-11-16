import 'package:flutter/material.dart';

import '../board/board.dart';
import '../board/board_panel.dart';
import '../chat/quest_session.dart';
import '../chat/widgets/speaker_avatar.dart';
import '../theme/app_theme.dart';

/// Bertha's staff files: a business card for everyone at Quest Table. Agents
/// show how much of their tool's usage is left. Slides up above the prompt
/// bar while HR is picked, like Merlin's board.
class HrPanel extends StatelessWidget {
  const HrPanel({
    required this.session,
    required this.open,
    required this.maxHeight,
    super.key,
  });

  final QuestSession session;
  final bool open;
  final double maxHeight;

  static const _height = 300.0;

  @override
  Widget build(BuildContext context) {
    final hr = session.hr;
    final height = _height.clamp(140.0, maxHeight < 140 ? 140.0 : maxHeight);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      height: open && hr != null ? height : 0,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: height,
          maxHeight: height,
          child: hr == null
              ? const SizedBox()
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1100),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _header(context, hr),
                          const SizedBox(height: 10),
                          Expanded(
                            child: SingleChildScrollView(
                              child: Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                children: [for (final card in _cards()) card],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, BoardManager hr) {
    final quest = context.quest;
    return Row(
      children: [
        ManagerAvatar(hr, size: 26),
        const SizedBox(width: 10),
        Text(
          "${hr.name}'s staff files",
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(width: 8),
        Text(
          '${hr.title} · Bermonkel Development',
          style: TextStyle(fontSize: 12.5, color: quest.muted),
        ),
      ],
    );
  }

  /// Every agent of every role, then the office staff.
  List<Widget> _cards() {
    final chat = session.chat;
    return [
      for (final role in session.roles)
        for (final tool in role.order)
          StaffCard(
            avatar: SpeakerAvatar(role.speaker(tool), size: 44),
            name: role.speaker(tool).name,
            title: role.name,
            provider: tool.label,
            usedPercent: chat.usagePercent(tool),
            resets: chat.usageResets(tool),
            isAgent: true,
          ),
      if (session.boardAvailable)
        StaffCard(
          avatar: ManagerAvatar(session.manager, size: 44),
          name: session.manager.name,
          title: session.manager.title,
          provider: 'Quest Table',
        ),
      if (session.hr case final hr?)
        StaffCard(
          avatar: ManagerAvatar(hr, size: 44),
          name: hr.name,
          title: hr.title,
          provider: 'Quest Table',
        ),
    ];
  }
}

/// One business card: avatar, name, role, who runs it, and for agents a
/// ring of how much usage is left.
class StaffCard extends StatelessWidget {
  const StaffCard({
    required this.avatar,
    required this.name,
    required this.title,
    required this.provider,
    this.usedPercent,
    this.resets,
    this.isAgent = false,
    super.key,
  });

  final Widget avatar;
  final String name;
  final String title;
  final String provider;
  final double? usedPercent;
  final String? resets;
  final bool isAgent;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Container(
      width: 250,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        color: quest.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: quest.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          avatar,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5),
                ),
                Text(
                  provider,
                  style: TextStyle(fontSize: 11.5, color: quest.muted),
                ),
              ],
            ),
          ),
          if (isAgent) UsageLeftRing(usedPercent: usedPercent, resets: resets),
        ],
      ),
    );
  }
}

/// How much usage is left (100 − used), as a ring with the % in it.
class UsageLeftRing extends StatelessWidget {
  const UsageLeftRing({required this.usedPercent, this.resets, super.key});

  final double? usedPercent;
  final String? resets;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final used = usedPercent;
    final left = used == null ? null : (100 - used).clamp(0.0, 100.0);
    final color = left == null
        ? quest.muted
        : left < 10
        ? quest.removed
        : left < 30
        ? quest.warning
        : quest.added;
    return Tooltip(
      message: left == null
          ? 'Usage unknown: refresh in Insights'
          : '${left.round()}% of the usage limit left'
                '${resets == null ? '' : ' · resets $resets'}',
      child: SizedBox.square(
        dimension: 46,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.square(
              dimension: 46,
              child: CircularProgressIndicator(
                value: (left ?? 0) / 100,
                strokeWidth: 4,
                strokeCap: StrokeCap.round,
                color: color,
                backgroundColor: quest.border,
              ),
            ),
            Text(
              left == null ? '–' : '${left.round()}%',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
