import 'package:flutter/material.dart';

import '../../history/quest_store.dart';
import '../../theme/app_theme.dart';
import '../quest_session.dart';

/// The panel that slides in from the left: New quest, Open project, the
/// projects with their quests, and the most recent quests overall.
class QuestSidebar extends StatelessWidget {
  const QuestSidebar({
    required this.session,
    required this.open,
    required this.onOpenProject,
    super.key,
  });

  final QuestSession session;
  final bool open;

  /// Shows the folder picker.
  final VoidCallback onOpenProject;

  static const width = 280.0;

  /// Quests shown under each project before "Show more" is needed.
  static const questsPerProject = 4;
  static const recentCount = 8;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: open ? width : 0,
      decoration: BoxDecoration(
        gradient: quest.panelGradient,
        border: Border(right: BorderSide(color: quest.border)),
      ),
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.centerRight,
          minWidth: width,
          maxWidth: width,
          // Only built while open, so a closed sidebar costs nothing.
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
    final quest = context.quest;
    final store = session.store;
    final busy = session.isBusy;
    final projects = store?.projects ?? const <ProjectEntry>[];
    final recents = (store?.quests ?? const <QuestSummary>[])
        .take(recentCount)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ActionRow(
                icon: Icons.edit_square,
                label: 'New quest',
                onTap: busy || session.projectDir == null
                    ? null
                    : session.newQuest,
              ),
              _ActionRow(
                icon: Icons.create_new_folder_outlined,
                label: 'Open project…',
                onTap: busy ? null : onOpenProject,
              ),
            ],
          ),
        ),
        Divider(height: 1, color: quest.border),
        Expanded(
          child: store == null
              ? Center(
                  child: Text(
                    'Quest history is saved in the Windows app.',
                    style: TextStyle(color: quest.muted, fontSize: 13),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 24),
                  children: [
                    if (projects.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          'Open a project to start your first quest.',
                          style: TextStyle(color: quest.muted, fontSize: 13),
                        ),
                      ),
                    for (final (index, project) in projects.indexed) ...[
                      _ProjectRow(
                        project: project,
                        color: _folderColor(context, index),
                        selected:
                            session.projectDir != null &&
                            samePath(session.projectDir!, project.path) &&
                            session.questId == null,
                        onTap: busy
                            ? null
                            : () => session.openProject(project.path),
                      ),
                      for (final q
                          in store
                              .questsIn(project.path)
                              .take(questsPerProject))
                        _QuestRow(
                          quest: q,
                          indent: true,
                          selected: q.id == session.questId,
                          onTap: busy ? null : () => session.openQuest(q),
                        ),
                      const SizedBox(height: 6),
                    ],
                    if (recents.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
                        child: Text(
                          'Recents',
                          style: TextStyle(color: quest.muted, fontSize: 13),
                        ),
                      ),
                      for (final q in recents)
                        _QuestRow(
                          quest: q,
                          indent: false,
                          selected: q.id == session.questId,
                          onTap: busy ? null : () => session.openQuest(q),
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  /// Each project gets its own folder colour, like in the Codex app.
  static Color _folderColor(BuildContext context, int index) {
    final quest = context.quest;
    final palette = [
      quest.accent,
      const Color(0xFF2F80ED),
      const Color(0xFFE2A400),
      quest.added,
      Theme.of(context).colorScheme.onSurface,
    ];
    return palette[index % palette.length];
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final color = onTap == null
        ? quest.muted.withValues(alpha: 0.5)
        : Theme.of(context).colorScheme.onSurface;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 12),
            Text(label, style: TextStyle(fontSize: 14, color: color)),
          ],
        ),
      ),
    );
  }
}

class _ProjectRow extends StatelessWidget {
  const _ProjectRow({
    required this.project,
    required this.color,
    required this.selected,
    this.onTap,
  });

  final ProjectEntry project;
  final Color color;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Tooltip(
      message: project.path,
      waitDuration: const Duration(milliseconds: 600),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? quest.userBubble : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(Icons.folder_open_outlined, size: 18, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  project.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuestRow extends StatelessWidget {
  const _QuestRow({
    required this.quest,
    required this.indent,
    required this.selected,
    this.onTap,
  });

  final QuestSummary quest;
  final bool indent;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.quest;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.fromLTRB(indent ? 36 : 8, 7, 8, 7),
        decoration: BoxDecoration(
          color: selected ? colors.userBubble : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          quest.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}
