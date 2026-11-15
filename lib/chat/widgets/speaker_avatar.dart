import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../chat_item.dart';

/// A character's round avatar, or the tool's icon when there's no image.
class SpeakerAvatar extends StatelessWidget {
  const SpeakerAvatar(this.speaker, {this.size = 28, super.key});

  final Speaker speaker;
  final double size;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: quest.accent.withValues(alpha: 0.12),
      ),
      child: Icon(
        speaker.tool == AgentTool.codex
            ? Icons.auto_awesome
            : Icons.auto_fix_high,
        size: size * 0.55,
        color: quest.accent,
      ),
    );

    final avatar = speaker.avatar;
    if (avatar == null) return fallback;
    return ClipOval(
      child: Image.asset(
        avatar,
        width: size,
        height: size,
        fit: BoxFit.cover,
        // The source images are large; decode them at the size shown.
        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context) * 1.5)
            .round(),
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}
