import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../chat/chat_item.dart';
import '../chat/quest_session.dart';
import '../chat/widgets/speaker_avatar.dart';
import '../theme/app_theme.dart';
import '../cloud/phone_inbox.dart';
import 'board.dart';

/// The Branch Master's round avatar, or his initial when there's no image.
class ManagerAvatar extends StatelessWidget {
  const ManagerAvatar(this.manager, {this.size = 28, super.key});

  final BoardManager manager;
  final double size;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: quest.violet.withValues(alpha: 0.18),
      ),
      child: Text(
        manager.short.characters.first.toUpperCase(),
        style: TextStyle(
          fontSize: size * 0.48,
          fontWeight: FontWeight.w700,
          color: quest.violet,
        ),
      ),
    );
    final avatar = manager.avatar;
    if (avatar == null) return fallback;
    return ClipOval(
      child: Image.asset(
        avatar,
        width: size,
        height: size,
        fit: BoxFit.cover,
        // The source image is large; decode it at the size shown.
        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context) * 1.5)
            .round(),
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

/// Asks before a card starts a real run, unless the board's Auto-start is on.
Future<void> startCardWithConfirm(
  BuildContext context,
  QuestSession session,
  TaskCard card,
  AgentTool tool,
) async {
  final board = session.board;
  final dev = session.devRole;
  if (board == null || dev == null) return;
  if (!board.autoStart) {
    final name = dev.speaker(tool).name;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Start this quest with $name?'),
        content: Text(
          '"${card.title}"\n\n'
          "This runs ${tool.label} with the model and access level set in "
          'the prompt bar, and uses its usage.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Start with $name'),
          ),
        ],
      ),
    );
    if (ok != true) return;
  }
  await session.startCard(card, tool);
}

/// Adds or edits a card. Returns (title, text, photos), or null when
/// cancelled. Photos are file paths: the card's own plus newly picked ones.
Future<(String, String, List<String>)?> _editCard(
  BuildContext context, {
  String title = '',
  String text = '',
  List<String> photos = const [],
  required String heading,
}) {
  final titleField = TextEditingController(text: title);
  final textField = TextEditingController(text: text);
  final picked = [...photos];
  return showDialog<(String, String, List<String>)>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        void save() {
          if (titleField.text.trim().isEmpty) return;
          Navigator.pop(context, (
            titleField.text.trim(),
            textField.text.trim(),
            picked,
          ));
        }

        Future<void> addPhotos() async {
          final files = await openFiles(
            acceptedTypeGroups: const [
              XTypeGroup(
                label: 'Images',
                extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'],
              ),
            ],
          );
          setState(() => picked.addAll(files.map((f) => f.path)));
        }

        return AlertDialog(
          title: Text(heading),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleField,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Task'),
                  onSubmitted: (_) => save(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: textField,
                  minLines: 3,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    labelText: 'Details or requirements (optional)',
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final path in picked)
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          PhotoThumb(path, size: 64),
                          Positioned(
                            right: -8,
                            top: -8,
                            child: IconButton.filledTonal(
                              tooltip: 'Remove photo',
                              iconSize: 14,
                              visualDensity: VisualDensity.compact,
                              onPressed: () =>
                                  setState(() => picked.remove(path)),
                              icon: const Icon(Icons.close),
                            ),
                          ),
                        ],
                      ),
                    OutlinedButton.icon(
                      onPressed: addPhotos,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(picked.isEmpty ? 'Add photos' : 'Add more'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(onPressed: save, child: const Text('Save')),
          ],
        );
      },
    ),
  );
}

/// A photo as a small rounded thumbnail; click to see it large. Also used
/// by the Composer for pasted images.
class PhotoThumb extends StatelessWidget {
  const PhotoThumb(this.path, {this.size = 36, super.key});

  final String path;
  final double size;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Tooltip(
      message: 'View photo',
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => showDialog<void>(
          context: context,
          builder: (context) => Dialog(
            child: Stack(
              children: [
                InteractiveViewer(
                  child: Image.file(
                    File(path),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Padding(
                      padding: EdgeInsets.all(40),
                      child: Text('This photo is missing.'),
                    ),
                  ),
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
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.file(
            File(path),
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: (size * dpr).round(),
            semanticLabel: 'Task photo',
            errorBuilder: (_, _, _) => Container(
              width: size,
              height: size,
              color: quest.codeBackground,
              child: Icon(Icons.broken_image_outlined, color: quest.muted),
            ),
          ),
        ),
      ),
    );
  }
}

/// The dev team's board. Slides up above the prompt bar while the Branch
/// Master is selected; drag cards between columns or onto Codey or Clyde.
class BoardPanel extends StatefulWidget {
  const BoardPanel({
    required this.session,
    required this.open,
    required this.maxHeight,
    this.onOpenProject,
    super.key,
  });

  final QuestSession session;
  final bool open;

  /// Opens the folder picker; used when no project is open yet.
  final VoidCallback? onOpenProject;

  /// How tall it may get, so the chat keeps a few lines.
  final double maxHeight;

  @override
  State<BoardPanel> createState() => _BoardPanelState();
}

class _BoardPanelState extends State<BoardPanel> {
  static const _minHeight = 180.0;

  /// The board never gets wider than this.
  static const maxWidth = 1100.0;
  double _height = 330;

  QuestSession get _session => widget.session;

  @override
  Widget build(BuildContext context) {
    final maxHeight = widget.maxHeight < _minHeight
        ? _minHeight
        : widget.maxHeight;
    final height = _height.clamp(_minHeight, maxHeight);
    final board = _session.board;
    // Without a project there's no board yet: a short note instead.
    final shown = board == null ? 96.0 : height;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      height: widget.open ? shown : 0,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: shown,
          maxHeight: shown,
          child: board == null
              ? _noProject(context)
              // Kept compact and centred, however wide the window is.
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: maxWidth),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                      child: Column(
                        children: [
                          _resizeHandle(maxHeight),
                          _header(context),
                          const SizedBox(height: 8),
                          Expanded(child: _columns(context, board)),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _noProject(BuildContext context) {
    final manager = _session.manager;
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ManagerAvatar(manager, size: 40),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              '${manager.short} keeps one board per project. '
              'Open a project folder to see it.',
              style: const TextStyle(fontSize: 14),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton.tonal(
            onPressed: widget.onOpenProject,
            child: const Text('Open project'),
          ),
        ],
      ),
    );
  }

  Widget _resizeHandle(double maxHeight) => MouseRegion(
    cursor: SystemMouseCursors.resizeRow,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (details) => setState(
        () =>
            _height = (_height - details.delta.dy).clamp(_minHeight, maxHeight),
      ),
      child: SizedBox(
        height: 12,
        child: Center(
          child: Container(
            width: 36,
            height: 3,
            decoration: BoxDecoration(
              color: context.quest.border,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _header(BuildContext context) {
    final quest = context.quest;
    final manager = _session.manager;
    final dev = _session.devRole!;
    return Row(
      children: [
        ManagerAvatar(manager, size: 26),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            "${manager.name}'s board",
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '${manager.title} · dev team',
          style: TextStyle(fontSize: 12.5, color: quest.muted),
        ),
        const Spacer(),
        Text('Drop on', style: TextStyle(fontSize: 12.5, color: quest.muted)),
        const SizedBox(width: 6),
        for (final tool in dev.order) _AgentDrop(session: _session, tool: tool),
        const SizedBox(width: 10),
        if (_session.cloud != null) ...[
          OutlinedButton.icon(
            onPressed: () => showPhoneInbox(context, _session),
            icon: const Icon(Icons.phone_iphone, size: 16),
            label: const Text('Phone inbox'),
          ),
          const SizedBox(width: 10),
        ],
        _QaCheckSwitch(session: _session),
        _AutoStartSwitch(session: _session),
      ],
    );
  }

  /// Whether the Issues panel is folded down to a narrow strip.
  bool _issuesMinimized = false;

  Widget _columns(BuildContext context, Board board) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      // The testers' issues, left of the columns; folds to a strip.
      AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: _issuesMinimized
            ? _IssuesStrip(
                count: board.inColumn(BoardColumn.issues).length,
                onOpen: () => setState(() => _issuesMinimized = false),
              )
            : SizedBox(
                width: 230,
                child: _BoardColumnView(
                  board: board,
                  column: BoardColumn.issues,
                  session: _session,
                  onMinimize: () => setState(() => _issuesMinimized = true),
                ),
              ),
      ),
      for (final column in BoardColumn.kanban) ...[
        const SizedBox(width: 10),
        Expanded(
          child: _BoardColumnView(
            board: board,
            column: column,
            session: _session,
          ),
        ),
      ],
    ],
  );
}

/// Codey or Clyde in the board's header: drop a card here to start it.
/// Skips the start confirmation and, once idle, works through To do one
/// card at a time with the dev team's first developer until it runs out.
/// Shown both in the board header and in Merlin's note above the prompt
/// bar, so it's reachable without opening the full board.
class _AutoStartSwitch extends StatelessWidget {
  const _AutoStartSwitch({required this.session});

  final QuestSession session;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Tooltip(
      message:
          'Start without asking first, and keep working through To do '
          'until it runs out',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Auto-start',
            style: TextStyle(fontSize: 12.5, color: quest.muted),
          ),
          Transform.scale(
            scale: 0.7,
            child: Switch(
              value: session.board!.autoStart,
              onChanged: session.setBoardAutoStart,
            ),
          ),
        ],
      ),
    );
  }
}

/// After a card is DONE, the QA Engineer checks it; problems go back to the
/// developer (the roles' `on_pass` / `on_fail`).
class _QaCheckSwitch extends StatelessWidget {
  const _QaCheckSwitch({required this.session});

  final QuestSession session;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message:
          'When a card is done, the QA Engineer checks it and sends problems '
          'back to the developer (at most ${QuestSession.maxChainRuns} extra '
          'runs per card)',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'QA check',
            style: TextStyle(fontSize: 12.5, color: context.quest.muted),
          ),
          Transform.scale(
            scale: 0.7,
            child: Switch(
              value: session.board!.qaCheck,
              onChanged: session.setBoardQaCheck,
            ),
          ),
        ],
      ),
    );
  }
}

class _AgentDrop extends StatelessWidget {
  const _AgentDrop({required this.session, required this.tool});

  final QuestSession session;
  final AgentTool tool;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final speaker = session.devRole!.speaker(tool);
    return DragTarget<TaskCard>(
      onWillAcceptWithDetails: (details) =>
          details.data.column != BoardColumn.inProgress,
      onAcceptWithDetails: (details) =>
          startCardWithConfirm(context, session, details.data, tool),
      builder: (context, candidates, _) {
        final hovering = candidates.isNotEmpty;
        return Tooltip(
          message: 'Drop a card here to give it to ${speaker.name}',
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.fromLTRB(4, 3, 10, 3),
            decoration: BoxDecoration(
              color: hovering ? quest.accent.withValues(alpha: 0.16) : null,
              border: Border.all(
                color: hovering ? quest.accent : quest.border,
                width: hovering ? 1.5 : 1,
              ),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SpeakerAvatar(speaker, size: 22),
                const SizedBox(width: 6),
                Text(speaker.name, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A board panel's fill: its column colour tinted over the app surface,
/// fully opaque.
Color _panelColor(BuildContext context, Color color, {double tint = 0.10}) =>
    Color.alphaBlend(color.withValues(alpha: tint), context.quest.surface);

/// The Issues panel folded down: a narrow strip with the count.
class _IssuesStrip extends StatelessWidget {
  const _IssuesStrip({required this.count, required this.onOpen});

  final int count;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final color = context.quest.removed;
    return Tooltip(
      message: 'Show issues',
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 40,
          decoration: BoxDecoration(
            color: _panelColor(context, color),
            border: Border.all(color: color.withValues(alpha: 0.35)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Icon(Icons.bug_report_outlined, size: 18, color: color),
              const SizedBox(height: 4),
              Text(
                '$count',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              const RotatedBox(
                quarterTurns: 1,
                child: Text('Issues', style: TextStyle(fontSize: 13)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BoardColumnView extends StatelessWidget {
  const _BoardColumnView({
    required this.board,
    required this.column,
    required this.session,
    this.onMinimize,
  });

  final Board board;
  final BoardColumn column;
  final QuestSession session;

  /// Shown as a minimize button in the header (the Issues panel).
  final VoidCallback? onMinimize;

  Future<void> _add(BuildContext context) async {
    final result = await _editCard(context, heading: 'New task');
    if (result == null) return;
    final card = board.add(result.$1, text: result.$2, column: column);
    for (final photo in result.$3) {
      board.addPhoto(card, photo);
    }
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final cards = board.inColumn(column);
    // Each column has its own colour from the app palette.
    final color = switch (column) {
      BoardColumn.ideas => quest.violet,
      BoardColumn.todo => quest.accent,
      BoardColumn.inProgress => quest.warning,
      BoardColumn.done => quest.added,
      BoardColumn.issues => quest.removed,
    };
    return DragTarget<TaskCard>(
      onWillAcceptWithDetails: (details) => details.data.column != column,
      onAcceptWithDetails: (details) => board.move(details.data, column),
      builder: (context, candidates, _) => Container(
        decoration: BoxDecoration(
          color: _panelColor(
            context,
            color,
            tint: candidates.isNotEmpty ? 0.22 : 0.10,
          ),
          border: Border.all(
            color: candidates.isNotEmpty
                ? color
                : color.withValues(alpha: 0.35),
            width: candidates.isNotEmpty ? 1.5 : 1,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 4, 2),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      column.label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    column == BoardColumn.done
                        ? '${cards.length}/${Board.doneLimit}'
                        : '${cards.length}',
                    style: TextStyle(fontSize: 12, color: quest.muted),
                  ),
                  if (column != BoardColumn.inProgress &&
                      column != BoardColumn.done)
                    IconButton(
                      tooltip: 'Add to ${column.label}',
                      visualDensity: VisualDensity.compact,
                      iconSize: 17,
                      onPressed: () => _add(context),
                      icon: const Icon(Icons.add),
                    )
                  else
                    const SizedBox(width: 8, height: 34),
                  if (onMinimize != null)
                    IconButton(
                      tooltip: 'Minimize issues',
                      visualDensity: VisualDensity.compact,
                      iconSize: 17,
                      onPressed: onMinimize,
                      icon: const Icon(Icons.chevron_left),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                children: [
                  // Newest Done first; other columns keep their order.
                  for (final card
                      in column == BoardColumn.done ? cards.reversed : cards)
                    _DraggableCard(card: card, board: board, session: session),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DraggableCard extends StatelessWidget {
  const _DraggableCard({
    required this.card,
    required this.board,
    required this.session,
  });

  final TaskCard card;
  final Board board;
  final QuestSession session;

  @override
  Widget build(BuildContext context) {
    final tile = _CardTile(card: card, board: board, session: session);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      // A plain Draggable, not LongPressDraggable: this is mouse-driven
      // desktop, and a long-press recognizer cancels as soon as the mouse
      // moves before the hold finishes, so a normal click-and-drag never
      // started the drag at all.
      child: Draggable<TaskCard>(
        data: card,
        feedback: Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(width: 220, child: tile),
        ),
        childWhenDragging: Opacity(opacity: 0.35, child: tile),
        child: tile,
      ),
    );
  }
}

/// Cards from stakeholders (other portal users): sky blue, a colour no
/// column uses.
const stakeholderColor = Color(0xFF38BDF8);

class _CardTile extends StatelessWidget {
  const _CardTile({
    required this.card,
    required this.board,
    required this.session,
  });

  final TaskCard card;
  final Board board;
  final QuestSession session;

  Future<void> _edit(BuildContext context) async {
    final result = await _editCard(
      context,
      heading: 'Edit task',
      title: card.title,
      text: card.text,
      photos: card.photos,
    );
    if (result == null) return;
    card
      ..title = result.$1
      ..text = result.$2;
    for (final gone in [...card.photos]) {
      if (!result.$3.contains(gone)) board.removePhoto(card, gone);
    }
    for (final photo in result.$3) {
      if (!card.photos.contains(photo)) board.addPhoto(card, photo);
    }
    board.changed();
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final agent = card.agent;
    final badge = card.badge;
    final stakeholder = card.stakeholder;
    return Material(
      // A stakeholder's card is tinted in its own colour, so it stands out.
      color: stakeholder == null
          ? quest.background
          : Color.alphaBlend(
              stakeholderColor.withValues(alpha: 0.14),
              quest.background,
            ),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _edit(context),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
          decoration: BoxDecoration(
            border: stakeholder == null
                ? Border.all(
                    color: quest.muted.withValues(alpha: 0.45),
                    width: 1.2,
                  )
                : Border.all(color: stakeholderColor, width: 1.5),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (stakeholder != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Tooltip(
                          message: 'From stakeholder $stakeholder',
                          child: Row(
                            children: [
                              const Icon(
                                Icons.handshake_outlined,
                                size: 14,
                                color: stakeholderColor,
                              ),
                              const SizedBox(width: 4),
                              const Text(
                                'Stakeholder',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: stakeholderColor,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  stakeholder,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: quest.muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Text(
                      card.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (card.text.isNotEmpty)
                      Text(
                        card.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: quest.muted),
                      ),
                    if (card.photos.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final path in card.photos.take(3))
                            PhotoThumb(path),
                          if (card.photos.length > 3)
                            Text(
                              '+${card.photos.length - 3}',
                              style: TextStyle(
                                fontSize: 12,
                                color: quest.muted,
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (badge != null || agent != null) ...[
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          if (agent != null && session.devRole != null) ...[
                            SpeakerAvatar(
                              session.devRole!.speaker(agent),
                              size: 16,
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (badge != null) Flexible(child: _Badge(badge)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Remove',
                visualDensity: VisualDensity.compact,
                iconSize: 15,
                constraints: const BoxConstraints(),
                padding: const EdgeInsets.all(4),
                color: quest.muted,
                onPressed: () => board.remove(card),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final color = text == TaskCard.queued ? quest.accent : quest.warning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, color: color),
      ),
    );
  }
}

/// The Branch Master's note above the prompt bar while a developer is
/// picked and idle: the To do cards, each with a "Start with" button per
/// developer, since a card not dragged onto one of them is open to either.
class BoardNote extends StatelessWidget {
  const BoardNote({required this.session, super.key});

  final QuestSession session;

  /// Only the first few cards; the rest are on the board.
  static const shown = 3;

  static bool visibleFor(QuestSession session) {
    final board = session.board;
    final dev = session.devRole;
    return board != null &&
        dev != null &&
        !session.officeSelected &&
        !session.boardNoteHidden &&
        !session.isBusy &&
        session.chat.role.name == dev.name &&
        board.inColumn(BoardColumn.todo).any((c) => c.badge != TaskCard.queued);
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final manager = session.manager;
    final todo = session.board!
        .inColumn(BoardColumn.todo)
        .where((c) => c.badge != TaskCard.queued)
        .toList();
    final dev = session.devRole!;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
      decoration: BoxDecoration(
        color: quest.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: quest.violet.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ManagerAvatar(manager, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${manager.short}: ',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      TextSpan(
                        text:
                            '${todo.length} ${todo.length == 1 ? 'task' : 'tasks'} '
                            'waiting for the dev team.',
                      ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 13.5),
                ),
              ),
              _AutoStartSwitch(session: session),
              const SizedBox(width: 4),
              TextButton(
                onPressed: session.selectManager,
                child: const Text('Open board'),
              ),
              TextButton(
                onPressed: session.hideBoardNote,
                child: const Text('Later'),
              ),
            ],
          ),
          for (final card in todo.take(shown))
            Row(
              children: [
                const SizedBox(width: 30),
                Expanded(
                  child: Text(
                    card.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                if (card.badge != null) ...[
                  _Badge(card.badge!),
                  const SizedBox(width: 6),
                ],
                // Not dragged onto one of them: either can pick it up.
                for (final tool in dev.order)
                  TextButton(
                    // Picking it here is the confirmation.
                    onPressed: () => session.startCard(card, tool),
                    child: Text('Start with ${dev.speaker(tool).name}'),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
