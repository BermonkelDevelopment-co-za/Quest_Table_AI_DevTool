import 'dart:io';
import 'dart:math';

import 'package:file_selector/file_selector.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../agents/agent_settings.dart';
import '../../board/board_panel.dart';
import '../../spellbook/spellbook.dart';
import '../../roles/role_config.dart';
import '../../theme/app_theme.dart';
import '../chat_item.dart';
import '../quest_session.dart';
import 'speaker_avatar.dart';

/// The prompt bar, Codex-style: the text on top; below it attach, who takes
/// the quest, the role and the access level on the left, and the model with
/// its effort and the send/stop button on the right. Enter sends,
/// Shift+Enter adds a new line.
class Composer extends StatefulWidget {
  const Composer({
    required this.session,
    required this.enabled,
    required this.onSend,
    this.hintText,
    super.key,
  });

  final QuestSession session;

  /// False until a project is open.
  final bool enabled;
  final ValueChanged<String> onSend;

  /// Overrides the default "Give … a quest…" hint.
  final String? hintText;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  final _controller = TextEditingController();
  late final _focusNode = FocusNode(onKeyEvent: _onKey);

  /// Images pasted into the bar (Ctrl+V on a copied image file), shown as
  /// thumbnails above the text and attached to the next message.
  final _images = <String>[];

  /// Files are being dragged over the bar.
  bool _dragging = false;

  static const _imageExtensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
    '.gif',
    '.bmp',
  };

  QuestSession get _session => widget.session;
  bool get _running => _session.isBusy;

  /// One of these per locked agent, picked once per run and kept while the
  /// menu is open (so it doesn't reshuffle on every keystroke).
  static const _busyPhrases = [
    'Koffee run...',
    'Doom scroll break...',
    'Getting some fresh air...',
    'Taking a breather...',
    'On a journey...',
  ];
  final _busyLabels = <String, String>{};

  String _busyLabel(String key) => _busyLabels.putIfAbsent(
    key,
    () => _busyPhrases[Random().nextInt(_busyPhrases.length)],
  );

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  bool get _canSend =>
      widget.enabled && !_running && _controller.text.trim().isNotEmpty;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.enter &&
        !HardwareKeyboard.instance.isShiftPressed) {
      _send();
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyV &&
        HardwareKeyboard.instance.isControlPressed) {
      _paste();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Ctrl+V: a copied image file pastes as a thumbnail above the bar
  /// instead of dumping its path into the text, Claude Code/Codex-style.
  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text == null) return;
    if (_isImagePath(text) && File(text.trim()).existsSync()) {
      setState(() => _images.add(text.trim()));
      return;
    }
    _insertText(text);
  }

  bool _isImagePath(String text) {
    final path = text.trim();
    if (path.contains('\n') || path.length > 1000) return false;
    final dot = path.lastIndexOf('.');
    return dot >= 0 &&
        _imageExtensions.contains(path.substring(dot).toLowerCase());
  }

  void _insertText(String text) {
    final selection = _controller.selection;
    final old = _controller.text;
    final start = selection.isValid ? selection.start : old.length;
    final end = selection.isValid ? selection.end : old.length;
    _controller.value = TextEditingValue(
      text: old.replaceRange(start, end, text),
      selection: TextSelection.collapsed(offset: start + text.length),
    );
  }

  void _send() {
    final text = _controller.text.trim();
    // "/spell-name" casts a Spellbook spell instead of messaging an agent;
    // it works without a project too (e.g. /new-flutter-app).
    final matches = [
      for (final spell in spellsFor(text))
        if (!_running || spell.whileBusy) spell,
    ];
    if (matches.isNotEmpty) {
      _cast(matches.first);
      return;
    }
    if (!_canSend) return;
    // With the Branch Master picked, the bar adds a card instead.
    if (_session.hrSelected) return; // Bertha only shows the staff cards
    if (_session.managerSelected) {
      _session.addCard(text);
    } else {
      _session.queueImages(_images);
      widget.onSend(text);
    }
    _controller.clear();
    setState(() => _images.clear());
  }

  void _cast(Spell spell) {
    _controller.clear();
    spell.cast(context, _session);
  }

  /// Adds files to the prompt: images as thumbnails, other files as
  /// `@path` for the agent to read.
  Future<void> _attach() async {
    final files = await openFiles(initialDirectory: _session.projectDir);
    _addFiles([for (final file in files) file.path]);
  }

  /// From the + button or dropped on the bar.
  void _addFiles(List<String> paths) {
    final images = paths.where(_isImagePath).toList();
    if (images.isNotEmpty) setState(() => _images.addAll(images));
    final dir = _session.projectDir;
    final others = paths.where((p) => !_isImagePath(p));
    if (others.isEmpty) return;
    final mentions = [
      for (final path in others) '@${displayOutputPath(path, projectDir: dir)}',
    ].join(' ');
    final text = _controller.text;
    final selection = _controller.selection;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final before = text.substring(0, start);
    final insert =
        '${before.isEmpty || before.endsWith(' ') ? '' : ' '}$mentions ';
    _controller.value = TextEditingValue(
      text: before + insert + text.substring(end),
      selection: TextSelection.collapsed(offset: start + insert.length),
    );
    _focusNode.requestFocus();
  }

  Future<void> _chooseAccess(AccessLevel level) async {
    if (level == AccessLevel.fullAccess) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Give the agents full access?'),
          content: const Text(
            'They can then edit any file and run any command on your '
            'computer, and use the internet, without any checks. Only use '
            'this for work you trust and can undo with git.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: context.quest.removed,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Allow full access'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    _session.setAccess(level);
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final chat = _session.chat;
    final role = chat.role;
    final agent = chat.activeAgent;
    final speaker = role.speaker(agent);
    final manager = _session.officeSelected;
    final matches = [
      for (final spell in spellsFor(_controller.text))
        if (!_running || spell.whileBusy) spell,
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (matches.isNotEmpty) ...[
          _SpellSuggestions(spells: matches, onCast: _cast),
          const SizedBox(height: 8),
        ],
        _bar(context, quest, role, agent, speaker, manager),
      ],
    );
  }

  Widget _bar(
    BuildContext context,
    QuestColors quest,
    RoleConfig role,
    AgentTool agent,
    Speaker speaker,
    bool manager,
  ) {
    final canDrop = widget.enabled && !_running && !manager;
    return DropTarget(
      enable: canDrop,
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: (details) {
        setState(() => _dragging = false);
        _addFiles([for (final file in details.files) file.path]);
        _focusNode.requestFocus();
      },
      child: _barBox(context, quest, role, agent, speaker, manager),
    );
  }

  Widget _barBox(
    BuildContext context,
    QuestColors quest,
    RoleConfig role,
    AgentTool agent,
    Speaker speaker,
    bool manager,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 12, 10),
      decoration: BoxDecoration(
        gradient: quest.panelGradient,
        // Square top corners while Stimulation II plays above, so its own
        // square bottom corners line up flush against this bar.
        borderRadius: _session.climberOn
            ? const BorderRadius.vertical(bottom: Radius.circular(22))
            : BorderRadius.circular(22),
        border: Border.all(
          color: quest.accent.withValues(alpha: _dragging ? 1 : 0.45),
          width: _dragging ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: quest.accent.withValues(alpha: 0.12),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      // Above the gradient so the chips' hover highlights show.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            if (_images.isNotEmpty) ...[
              _imagePreviews(),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: _controller,
              focusNode: _focusNode,
              minLines: 1,
              maxLines: 8,
              style: const TextStyle(fontSize: 15, height: 1.5),
              decoration: InputDecoration.collapsed(
                hintText:
                    widget.hintText ??
                    (_session.hrSelected
                        ? '${_session.hr!.short} keeps the staff files. Pick '
                              'someone in the staff menu to give them a quest.'
                        : manager
                        ? 'Give ${_session.manager.short} a task for the board…'
                        : 'Give ${speaker.name} a quest…'),
                hintStyle: TextStyle(color: quest.muted),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                IconButton(
                  tooltip: 'Attach files',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.enabled && !_running && !manager
                      ? _attach
                      : null,
                  icon: const Icon(Icons.add, size: 22),
                ),
                const SizedBox(width: 2),
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _staffMenu(role, agent),
                      if (manager) _backToStaffButton(role, speaker),
                      if (!manager) _accessMenu(),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                if (!manager) ...[
                  _JutsuButton(
                    open: _session.jutsuOpen,
                    onPressed: () => _session.setJutsuOpen(!_session.jutsuOpen),
                  ),
                  const SizedBox(width: 2),
                  _modelMenu(agent),
                  const SizedBox(width: 6),
                ],
                _sendButton(quest),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Pasted images, shown above the text; click the cross to drop one.
  Widget _imagePreviews() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final path in _images)
            Stack(
              clipBehavior: Clip.none,
              children: [
                PhotoThumb(path, size: 56),
                Positioned(
                  right: -8,
                  top: -8,
                  child: IconButton.filledTonal(
                    tooltip: 'Remove image',
                    iconSize: 12,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _images.remove(path)),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _sendButton(QuestColors quest) {
    final running = _running;
    return SizedBox(
      width: 38,
      height: 38,
      child: IconButton.filled(
        tooltip: running ? 'Stop' : 'Send (Enter)',
        padding: EdgeInsets.zero,
        onPressed: running ? _session.stop : (_canSend ? _send : null),
        style: IconButton.styleFrom(
          backgroundColor: quest.accent,
          foregroundColor: quest.onAccent,
          disabledBackgroundColor: quest.accent.withValues(alpha: 0.35),
          disabledForegroundColor: quest.onAccent,
        ),
        icon: Icon(running ? Icons.stop_rounded : Icons.arrow_upward, size: 20),
      ),
    );
  }

  /// One roster of every configured character, role and provider.
  Widget _staffMenu(RoleConfig role, AgentTool agent) {
    if (!_running) _busyLabels.clear(); // fresh phrases for the next run
    final speaker = role.speaker(agent);
    final manager = _session.manager;
    final managerPicked = _session.managerSelected;
    final hr = _session.hr;
    final hrPicked = _session.hrSelected;
    final staffCount =
        _session.roles.fold<int>(0, (count, r) => count + r.order.length) +
        (_session.boardAvailable ? 1 : 0) +
        (hr != null ? 1 : 0);
    String label(RoleConfig r, AgentTool tool) =>
        '${r.speaker(tool).name} | ${r.name} | ${tool.label}';
    final managerLabel = '${manager.name} | ${manager.title} | Quest Table';
    final hrLabel = hr == null ? '' : '${hr.name} | ${hr.title} | Quest Table';
    return MenuAnchor(
      menuChildren: [
        for (final option in _session.roles)
          for (final tool in option.order)
            MenuItemButton(
              leadingIcon: SpeakerAvatar(option.speaker(tool), size: 26),
              trailingIcon:
                  !managerPicked &&
                      !hrPicked &&
                      option.name == role.name &&
                      tool == agent
                  ? const Icon(Icons.check, size: 18)
                  : null,
              onPressed: _running
                  ? null
                  : () => _session.selectStaff(option, tool),
              child: _running
                  ? _BusyLabel(_busyLabel('${option.name}|${tool.name}'))
                  : Text(label(option, tool)),
            ),
        // Merlin and Bertha aren't agents: their panels stay reachable
        // while one is busy, only the agents themselves lock.
        if (_session.boardAvailable) ...[
          const Divider(height: 1),
          MenuItemButton(
            leadingIcon: ManagerAvatar(manager, size: 26),
            trailingIcon: managerPicked
                ? const Icon(Icons.check, size: 18)
                : null,
            onPressed: _session.selectManager,
            child: Text(managerLabel),
          ),
        ],
        if (hr != null)
          MenuItemButton(
            leadingIcon: ManagerAvatar(hr, size: 26),
            trailingIcon: hrPicked ? const Icon(Icons.check, size: 18) : null,
            onPressed: _session.selectHr,
            child: Text(hrLabel),
          ),
      ],
      builder: (context, controller, _) => _ChipButton(
        tooltip: 'Choose staff',
        onPressed: staffCount > 1 ? () => _toggle(controller) : null,
        leading: hrPicked
            ? ManagerAvatar(hr!, size: 20)
            : managerPicked
            ? ManagerAvatar(manager, size: 20)
            : SpeakerAvatar(speaker, size: 20),
        label: hrPicked
            ? hrLabel
            : managerPicked
            ? managerLabel
            : label(role, agent),
        showArrow: staffCount > 1,
      ),
    );
  }

  /// Next to the staff chip while Merlin or Bertha is picked: one tap back
  /// to the last agent staff (whoever `role`/`agent` still point to, since
  /// picking Merlin or Bertha never changes them).
  Widget _backToStaffButton(RoleConfig role, Speaker speaker) {
    return _ChipButton(
      tooltip: 'Back to ${speaker.name} · ${role.name}',
      leading: SpeakerAvatar(speaker, size: 20),
      label: speaker.name,
      onPressed: _session.closeOffice,
    );
  }

  /// "How should the agents' actions be approved?"
  Widget _accessMenu() {
    final quest = context.quest;
    final current = _session.access;
    // Read-only roles (the Security Reviewer) never get Full access.
    if (_session.chat.role.readOnly && current == AccessLevel.fullAccess) {
      return const _ChipButton(
        tooltip: 'This role is read-only: it never gets Full access',
        leading: Icon(Icons.lock_outline, size: 16),
        label: 'Read-only role',
      );
    }
    return MenuAnchor(
      menuChildren: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Text(
            "How should the agents' actions be approved?",
            style: TextStyle(fontSize: 13, color: quest.muted),
          ),
        ),
        for (final level in AccessLevel.values)
          MenuItemButton(
            leadingIcon: Icon(
              _accessIcon(level),
              size: 20,
              color: level == AccessLevel.fullAccess ? quest.removed : null,
            ),
            trailingIcon: level == current
                ? const Icon(Icons.check, size: 18)
                : null,
            onPressed: () => _chooseAccess(level),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 330),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      level.label,
                      style: TextStyle(
                        fontSize: 14,
                        color: level == AccessLevel.fullAccess
                            ? quest.removed
                            : null,
                      ),
                    ),
                    Text(
                      level.description,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: level == AccessLevel.fullAccess
                            ? quest.removed.withValues(alpha: 0.85)
                            : quest.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
      builder: (context, controller, _) => _ChipButton(
        tooltip: 'How actions are approved',
        onPressed: _running ? null : () => _toggle(controller),
        leading: Icon(
          _accessIcon(current),
          size: 16,
          color: current == AccessLevel.fullAccess
              ? quest.removed
              : quest.muted,
        ),
        label: current.label,
        labelColor: current == AccessLevel.fullAccess ? quest.removed : null,
      ),
    );
  }

  static IconData _accessIcon(AccessLevel level) => switch (level) {
    AccessLevel.readOnly => Icons.back_hand_outlined,
    AccessLevel.approveForMe => Icons.verified_user_outlined,
    AccessLevel.fullAccess => Icons.error_outline,
  };

  /// "Opus 5.5 Medium": the models, Claude-style, plus an Effort submenu.
  Widget _modelMenu(AgentTool agent) {
    final quest = context.quest;
    final settings = _session.settingsFor(agent);
    final models = _session.modelsFor(agent);
    final model = settings.model ?? models.first;
    final effort = settings.effort;

    return MenuAnchor(
      menuChildren: [
        for (final option in models)
          MenuItemButton(
            trailingIcon: option.id == model.id
                ? const Icon(Icons.check, size: 18)
                : null,
            onPressed: () => _session.setModel(agent, option),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(option.label, style: const TextStyle(fontSize: 14)),
                    if (option.description.isNotEmpty)
                      Text(
                        option.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: quest.muted),
                      ),
                  ],
                ),
              ),
            ),
          ),
        const Divider(height: 1),
        SubmenuButton(
          trailingIcon: Text(
            effort == null ? 'Default' : effortLabel(effort),
            style: TextStyle(fontSize: 13, color: quest.muted),
          ),
          menuChildren: [
            MenuItemButton(
              trailingIcon: effort == null
                  ? const Icon(Icons.check, size: 18)
                  : null,
              onPressed: () => _session.setEffort(agent, null),
              child: Text(
                model.defaultEffort == null
                    ? 'Default'
                    : 'Default (${effortLabel(model.defaultEffort!)})',
              ),
            ),
            for (final level in model.efforts)
              MenuItemButton(
                trailingIcon: level == effort
                    ? const Icon(Icons.check, size: 18)
                    : null,
                onPressed: () => _session.setEffort(agent, level),
                child: Text(effortLabel(level)),
              ),
          ],
          child: const Text('Effort'),
        ),
      ],
      builder: (context, controller, _) => _ChipButton(
        tooltip: 'Model and effort for ${agent.label}',
        onPressed: _running ? null : () => _toggle(controller),
        label: model.label,
        trailingText: effort == null ? null : effortLabel(effort),
        showArrow: true,
      ),
    );
  }

  static void _toggle(MenuController controller) =>
      controller.isOpen ? controller.close() : controller.open();
}

/// A spinner and a short excuse, for a staff menu entry locked while
/// another agent is busy (only one run at a time).
class _BusyLabel extends StatelessWidget {
  const _BusyLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 13,
          height: 13,
          child: CircularProgressIndicator(
            strokeWidth: 1.8,
            color: quest.accent,
          ),
        ),
        const SizedBox(width: 10),
        Text(text, style: TextStyle(fontSize: 13.5, color: quest.muted)),
      ],
    );
  }
}

/// A rounded, borderless chip that highlights on hover.
class _ChipButton extends StatelessWidget {
  const _ChipButton({
    required this.label,
    required this.tooltip,
    this.onPressed,
    this.leading,
    this.trailingText,
    this.labelColor,
    this.showArrow = false,
  });

  final String label;
  final String tooltip;
  final VoidCallback? onPressed;
  final Widget? leading;
  final String? trailingText;
  final Color? labelColor;
  final bool showArrow;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final enabled = onPressed != null;
    final color =
        labelColor ??
        (enabled
            ? Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.8)
            : quest.muted);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 7)],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, color: color),
                ),
              ),
              if (trailingText != null) ...[
                const SizedBox(width: 5),
                Text(
                  trailingText!,
                  style: TextStyle(fontSize: 13.5, color: quest.muted),
                ),
              ],
              if (showArrow) ...[
                const SizedBox(width: 2),
                Icon(Icons.expand_more, size: 16, color: quest.muted),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Ponytail's logo on a small white circle, so its black lines also show in
/// dark mode.
class PonytailLogo extends StatelessWidget {
  const PonytailLogo({this.size = 20, super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.06),
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
      ),
      child: Image.asset(
        'assets/icons/ponytail.png',
        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context) * 1.5)
            .round(),
        semanticLabel: 'Ponytail',
      ),
    );
  }
}

/// Spells matching "/…" in the prompt bar, as buttons just above it.
/// Casting one never messages an agent, so it uses no usage.
class _SpellSuggestions extends StatelessWidget {
  const _SpellSuggestions({required this.spells, required this.onCast});

  final List<Spell> spells;
  final ValueChanged<Spell> onCast;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: quest.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: quest.border),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, spell) in spells.indexed)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onCast(spell),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(spell.icon, size: 18, color: quest.accent),
                      const SizedBox(width: 10),
                      Text(
                        '/${spell.slash}',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          spell.description,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: quest.muted),
                        ),
                      ),
                      if (i == 0)
                        Text(
                          'Enter · no usage',
                          style: TextStyle(fontSize: 12, color: quest.muted),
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
}

/// The jutsu (plugins) button: a closed scroll that opens the jutsu scroll.
class _JutsuButton extends StatelessWidget {
  const _JutsuButton({required this.open, required this.onPressed});

  final bool open;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: open ? 'Roll up the jutsu scroll' : 'Jutsu (plugins)',
    isSelected: open,
    visualDensity: VisualDensity.compact,
    onPressed: onPressed,
    icon: Image.asset(
      'assets/jutsu/scroll_closed.png',
      height: 24,
      semanticLabel: 'Jutsu',
    ),
  );
}
