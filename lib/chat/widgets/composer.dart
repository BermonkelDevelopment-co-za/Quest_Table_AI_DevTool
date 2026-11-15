import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../roles/role_config.dart';
import '../../theme/app_theme.dart';
import '../chat_item.dart';
import 'speaker_avatar.dart';

/// The prompt box: Enter sends, Shift+Enter adds a new line. While an agent
/// is working, the send button becomes a stop button.
class Composer extends StatefulWidget {
  const Composer({
    required this.agent,
    required this.role,
    required this.enabled,
    required this.onAgentChanged,
    required this.onSend,
    this.roles = const [],
    this.onRoleChanged,
    this.isRunning = false,
    this.onStop,
    this.hintText,
    super.key,
  });

  final AgentTool agent;
  final RoleConfig role;

  /// All roles; with more than one, the role chip becomes a picker.
  final List<RoleConfig> roles;
  final bool enabled;
  final ValueChanged<AgentTool> onAgentChanged;
  final ValueChanged<RoleConfig>? onRoleChanged;
  final ValueChanged<String> onSend;
  final bool isRunning;
  final VoidCallback? onStop;

  /// Overrides the default "Give your … a quest…" hint.
  final String? hintText;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  final _controller = TextEditingController();
  late final _focusNode = FocusNode(onKeyEvent: _onKey);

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
      widget.enabled && !widget.isRunning && _controller.text.trim().isNotEmpty;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.enter &&
        !HardwareKeyboard.instance.isShiftPressed) {
      _send();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _send() {
    if (!_canSend) return;
    widget.onSend(_controller.text.trim());
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 12, 10),
      decoration: BoxDecoration(
        color: quest.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: quest.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          TextField(
            controller: _controller,
            focusNode: _focusNode,
            minLines: 1,
            maxLines: 8,
            style: const TextStyle(fontSize: 15, height: 1.5),
            decoration: InputDecoration.collapsed(
              hintText:
                  widget.hintText ??
                  'Give ${widget.role.speaker(widget.agent).name} a quest…',
              hintStyle: TextStyle(color: quest.muted),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              PopupMenuButton<AgentTool>(
                tooltip: 'Who takes the quest',
                enabled: !widget.isRunning && widget.role.order.length > 1,
                initialValue: widget.agent,
                onSelected: widget.onAgentChanged,
                itemBuilder: (_) => [
                  for (final tool in widget.role.order)
                    PopupMenuItem(
                      value: tool,
                      child: _SpeakerOption(widget.role.speaker(tool)),
                    ),
                ],
                child: _Chip(
                  leading: SpeakerAvatar(
                    widget.role.speaker(widget.agent),
                    size: 20,
                  ),
                  label: widget.role.speaker(widget.agent).name,
                  trailing: widget.role.order.length > 1
                      ? Icons.expand_more
                      : null,
                ),
              ),
              const SizedBox(width: 6),
              PopupMenuButton<RoleConfig>(
                tooltip: 'Choose the role',
                enabled:
                    !widget.isRunning &&
                    widget.roles.length > 1 &&
                    widget.onRoleChanged != null,
                initialValue: widget.role,
                onSelected: widget.onRoleChanged,
                itemBuilder: (_) => [
                  for (final role in widget.roles)
                    PopupMenuItem(value: role, child: Text(role.name)),
                ],
                child: _Chip(
                  leading: Icon(
                    Icons.shield_outlined,
                    size: 16,
                    color: quest.muted,
                  ),
                  label: widget.role.name,
                  trailing: widget.roles.length > 1 ? Icons.expand_more : null,
                ),
              ),
              const Spacer(),
              if (widget.isRunning)
                IconButton.filled(
                  tooltip: 'Stop',
                  onPressed: widget.onStop,
                  style: IconButton.styleFrom(
                    backgroundColor: quest.accent,
                    foregroundColor: quest.onAccent,
                  ),
                  icon: const Icon(Icons.stop_rounded, size: 20),
                )
              else
                IconButton.filled(
                  tooltip: 'Send (Enter)',
                  onPressed: _canSend ? _send : null,
                  style: IconButton.styleFrom(
                    backgroundColor: quest.accent,
                    foregroundColor: quest.onAccent,
                    disabledBackgroundColor: quest.accent.withValues(
                      alpha: 0.35,
                    ),
                    disabledForegroundColor: quest.onAccent,
                  ),
                  icon: const Icon(Icons.arrow_upward, size: 20),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A character in the "who takes the quest" menu.
class _SpeakerOption extends StatelessWidget {
  const _SpeakerOption(this.speaker);

  final Speaker speaker;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SpeakerAvatar(speaker, size: 24),
      const SizedBox(width: 10),
      Text(speaker.name),
      const SizedBox(width: 8),
      Text(
        speaker.tool.label,
        style: TextStyle(fontSize: 12.5, color: context.quest.muted),
      ),
    ],
  );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.leading, required this.label, this.trailing});

  final Widget leading;
  final String label;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          leading,
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 13.5, color: quest.muted)),
          if (trailing != null) Icon(trailing, size: 16, color: quest.muted),
        ],
      ),
    );
  }
}
