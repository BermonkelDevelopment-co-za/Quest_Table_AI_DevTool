import 'package:flutter/material.dart';

import '../../history/quest_store.dart';
import '../../theme/app_theme.dart';
import '../quest_session.dart';
import 'walking_wizard.dart';

/// Shown in the middle of an empty chat: the project and branch, recent
/// chats (with the project each is from) to jump back into, and the folder
/// picker, with a little wizard walking along the top.
class StartCard extends StatelessWidget {
  const StartCard({
    required this.session,
    required this.onChooseFolder,
    super.key,
  });

  final QuestSession session;
  final VoidCallback onChooseFolder;

  /// Recent quests listed below the current project, at most.
  static const recentCount = 3;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final dir = session.projectDir;
    final recent = (session.store?.quests ?? const <QuestSummary>[])
        .where((q) => dir == null || !samePath(q.project, dir))
        .take(recentCount);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The little wizard strolls along the top of the card.
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 14),
                child: WalkingWizard(),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Box(
                    children: [
                      _Line(
                        icon: Icons.folder_outlined,
                        text: session.projectName ?? 'No project yet',
                        muted: dir == null,
                        onTap: session.isBusy ? null : onChooseFolder,
                      ),
                      if (dir != null) ...[
                        Divider(height: 1, color: quest.border),
                        _Line(
                          icon: Icons.account_tree_outlined,
                          text: session.branch ?? 'No git branch',
                          muted: session.branch == null,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  _Box(
                    children: [
                      for (final q in recent)
                        _Line(
                          icon: Icons.history,
                          text: q.title,
                          detail: _projectName(q.project),
                          onTap: session.isBusy
                              ? null
                              : () => session.openQuest(q),
                        ),
                      _Line(
                        icon: Icons.create_new_folder_outlined,
                        text: 'Choose a folder to work in',
                        onTap: session.isBusy ? null : onChooseFolder,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _projectName(String path) {
    final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
    return parts.isEmpty ? path : parts.last;
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Material(
      color: quest.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: quest.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.icon,
    required this.text,
    this.detail,
    this.onTap,
    this.muted = false,
  });

  final IconData icon;
  final String text;
  final String? detail;
  final VoidCallback? onTap;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 18, color: quest.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  color: muted ? quest.muted : null,
                ),
              ),
            ),
            if (detail != null)
              Text(
                detail!,
                style: TextStyle(fontSize: 12.5, color: quest.muted),
              ),
          ],
        ),
      ),
    );
  }
}
