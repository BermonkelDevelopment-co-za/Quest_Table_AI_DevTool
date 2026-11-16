import 'package:flutter/material.dart';

/// Bermonkel's cool surfaces, cyan-blue accents and navy typography.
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

  /// A restrained blue wash keeps large surfaces calm behind the conversation.
  LinearGradient get backdrop => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [background, surface, userBubble],
    stops: const [0, 0.65, 1],
  );

  LinearGradient get panelGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [surface, Color.lerp(surface, userBubble, 0.55)!],
  );

  Color get violet => background == light.background
      ? const Color(0xFF843DDF)
      : const Color(0xFFE58CFF); // pinker than the purple accent in dark

  static const light = QuestColors(
    background: Color(0xFFF4F8FF),
    surface: Color(0xFFFFFFFF),
    border: Color(0xFFBDD5F2),
    muted: Color(0xFF526784),
    accent: Color(0xFF006DDD),
    onAccent: Color(0xFFFFFFFF),
    userBubble: Color(0xFFE5F1FF),
    codeBackground: Color(0xFFEBF2FC),
    added: Color(0xFF2E8B57),
    removed: Color(0xFFC0392B),
    warning: Color(0xFFB7791F),
  );

  // Dark mode is wizard-hat purple: deep purple surfaces, a light purple
  // accent.
  static const dark = QuestColors(
    background: Color(0xFF130A22),
    surface: Color(0xFF1D1133),
    border: Color(0xFF45306B),
    muted: Color(0xFFC3B4DE),
    accent: Color(0xFFB98CFF),
    onAccent: Color(0xFF160B29),
    userBubble: Color(0xFF2A1849),
    codeBackground: Color(0xFF170D2A),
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
  final scheme =
      ColorScheme.fromSeed(
        seedColor: colors.accent,
        brightness: brightness,
        surface: colors.background,
      ).copyWith(
        primary: colors.accent,
        onPrimary: colors.onAccent,
        secondary: colors.violet,
        onSurface: brightness == Brightness.light
            ? const Color(0xFF081630)
            : const Color(0xFFF3EEFF),
        onSurfaceVariant: colors.muted,
        outline: colors.border,
      );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Segoe UI',
    colorScheme: scheme,
    scaffoldBackgroundColor: colors.background,
    extensions: [colors],
    // A clear accent tint on hover for every row, chip and list item
    // (InkWell and ListTile use these), instead of Material's faint grey.
    hoverColor: colors.accent.withValues(alpha: 0.10),
    focusColor: colors.accent.withValues(alpha: 0.14),
    highlightColor: colors.accent.withValues(alpha: 0.14),
    splashColor: colors.accent.withValues(alpha: 0.12),
    // Icon buttons light up in the accent colour on hover.
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        overlayColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.pressed)
              ? colors.accent.withValues(alpha: 0.18)
              : states.contains(WidgetState.hovered)
              ? colors.accent.withValues(alpha: 0.12)
              : null,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.hovered) &&
                  !states.contains(WidgetState.disabled)
              ? colors.accent
              : null,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        overlayColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.hovered)
              ? colors.accent.withValues(alpha: 0.12)
              : null,
        ),
      ),
    ),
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
