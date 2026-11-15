import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_theme.dart';
import '../chat_item.dart';

/// The prompt box: Enter sends, Shift+Enter adds a new line. While an agent
/// is working, the send button becomes a stop button.
class Composer extends StatefulWidget {
  const Composer({
    required this.agent,
    required this.role,
    required this.enabled,
    required this.onAgentChanged,
    required this.onSend,
    this.isRunning = false,
    this.onStop,
    this.hintText,
    super.key,
  });

  final AgentTool agent;
  final String role;
  final bool enabled;
  final ValueChanged<AgentTool> onAgentChanged;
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
                  'Give your ${widget.agent.label} ${widget.role} a quest…',
              hintStyle: TextStyle(color: quest.muted),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              PopupMenuButton<AgentTool>(
                tooltip: 'Choose the tool',
                enabled: !widget.isRunning,
                initialValue: widget.agent,
                onSelected: widget.onAgentChanged,
                itemBuilder: (_) => [
                  for (final tool in AgentTool.values)
                    PopupMenuItem(value: tool, child: Text(tool.label)),
                ],
                child: _Chip(
                  icon: Icons.auto_awesome,
                  label: widget.agent.label,
                  trailing: Icons.expand_more,
                ),
              ),
              const SizedBox(width: 6),
              _Chip(icon: Icons.shield_outlined, label: widget.role),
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

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.label, this.trailing});

  final IconData icon;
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
          Icon(icon, size: 16, color: quest.muted),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 13.5, color: quest.muted)),
          if (trailing != null) Icon(trailing, size: 16, color: quest.muted),
        ],
      ),
    );
  }
}
