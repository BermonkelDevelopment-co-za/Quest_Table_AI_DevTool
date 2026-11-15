import 'package:flutter/material.dart';

/// Quest Table's own colours: warm neutrals with the Bermonkel wizard-hat
/// purple as the accent.
@immutable
class QuestColors extends ThemeExtension<QuestColors> {
  const QuestColors({
    required this.background,
    required this.surface,
    required this.border,
    required this.muted,
    required this.accent,
    required this.onAccent,
    required this.userBubble,
    required this.codeBackground,
    required this.added,
    required this.removed,
    required this.warning,
  });

  final Color background;
  final Color surface;
  final Color border;
  final Color muted;
  final Color accent;
  final Color onAccent;
  final Color userBubble;
  final Color codeBackground;
  final Color added;
  final Color removed;
  final Color warning;

  static const light = QuestColors(
    background: Color(0xFFFAF9F7),
    surface: Color(0xFFFFFFFF),
    border: Color(0xFFE5E2DC),
    muted: Color(0xFF77736C),
    accent: Color(0xFF6B4FBB),
    onAccent: Color(0xFFFFFFFF),
    userBubble: Color(0xFFEFEDE8),
    codeBackground: Color(0xFFF1EFEA),
    added: Color(0xFF2E8B57),
    removed: Color(0xFFC0392B),
    warning: Color(0xFFB7791F),
  );

  static const dark = QuestColors(
    background: Color(0xFF1C1B1A),
    surface: Color(0xFF252422),
    border: Color(0xFF3A3835),
    muted: Color(0xFF9C978F),
    accent: Color(0xFFA48BEA),
    onAccent: Color(0xFF1C1B1A),
    userBubble: Color(0xFF2E2C2A),
    codeBackground: Color(0xFF2B2927),
    added: Color(0xFF5FC48A),
    removed: Color(0xFFE57368),
    warning: Color(0xFFE0A84A),
  );

  @override
  QuestColors copyWith() => this;

  @override
  QuestColors lerp(QuestColors? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

ThemeData buildQuestTheme(Brightness brightness) {
  final colors = brightness == Brightness.light
      ? QuestColors.light
      : QuestColors.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: colors.accent,
    brightness: brightness,
    surface: colors.background,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: colors.background,
    extensions: [colors],
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 400),
    ),
    // Clean white cards with rounded corners, like Claude's menus,
    // instead of Material's tinted ones.
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.surface),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(6),
        shadowColor: WidgetStatePropertyAll(
          Colors.black.withValues(alpha: 0.25),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(vertical: 6),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: colors.border),
          ),
        ),
      ),
    ),
    menuButtonTheme: MenuButtonThemeData(
      style: ButtonStyle(
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 14),
        ),
        overlayColor: WidgetStatePropertyAll(colors.userBubble),
      ),
    ),
  );
}

extension QuestThemeContext on BuildContext {
  QuestColors get quest => Theme.of(this).extension<QuestColors>()!;
}

/// Monospace text for commands, paths and output.
TextStyle monoStyle(BuildContext context, {double size = 13}) => TextStyle(
  fontFamily: 'Consolas',
  fontFamilyFallback: const ['Cascadia Mono', 'Courier New', 'monospace'],
  fontSize: size,
  height: 1.45,
  color: Theme.of(context).colorScheme.onSurface,
);
