import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../chat/quest_session.dart';
import '../theme/app_theme.dart';
import 'climber_game.dart';

/// Stimulation II in a tall panel above the prompt bar: the wizard bounces
/// up through spellbook pages, clouds, crumbling stone and spring scrolls.
/// Steer with ← → or the mouse; click to start or try again.
class ClimberPanel extends StatelessWidget {
  const ClimberPanel({
    required this.session,
    required this.open,
    required this.maxHeight,
    super.key,
  });

  final QuestSession session;
  final bool open;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    // +8, not +16: only a top gap, so the panel's own bottom edge touches
    // the prompt bar directly below it.
    final height = (ClimberView.viewHeight + 8).clamp(
      200.0,
      maxHeight < 200 ? 200.0 : maxHeight,
    );
    return LayoutBuilder(
      builder: (context, constraints) => AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        height: open ? height : 0,
        child: ClipRect(
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: height,
            maxHeight: height,
            child: open
                ? Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: ClimberView(
                      session: session,
                      width: constraints.maxWidth,
                    ),
                  )
                : const SizedBox(),
          ),
        ),
      ),
    );
  }
}

class ClimberView extends StatefulWidget {
  const ClimberView({
    required this.session,
    required this.width,
    this.game,
    super.key,
  });

  final QuestSession session;

  /// Width of the visible panel (the prompt bar's width). The game itself
  /// still plays out in [viewWidth], centred inside it.
  final double width;

  /// For tests: a game to drive by hand.
  final ClimberGame? game;

  static const viewWidth = 420.0;
  static const viewHeight = 440.0;

  @override
  State<ClimberView> createState() => _ClimberViewState();
}

class _ClimberViewState extends State<ClimberView>
    with SingleTickerProviderStateMixin {
  static final bool _inTest =
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  late final ClimberGame game =
      widget.game ??
      ClimberGame(
        width: ClimberView.viewWidth,
        viewHeight: ClimberView.viewHeight,
      );
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  bool _started = false;
  bool _saved = false;
  late bool _wasBusy = widget.session.isBusy;

  /// Where the mouse is over the play area, if it is.
  double? _pointerX;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionChange);
    _ticker = createTicker(_tick);
    if (!_inTest) _ticker.start();
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChange);
    _ticker.dispose();
    super.dispose();
  }

  // The run just finished while the wizard had already fallen: close the
  // panel instead of leaving it waiting for a click nobody will give it.
  void _onSessionChange() {
    final busy = widget.session.isBusy;
    if (_wasBusy && !busy && game.over) {
      widget.session.closeMiniGame(climber: true, score: game.score);
    }
    _wasBusy = busy;
  }

  void _click() => setState(() {
    if (game.over) {
      game.restart();
      _saved = false;
    }
    _started = true;
  });

  double get _steer {
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    final left = keys.contains(LogicalKeyboardKey.arrowLeft);
    final right = keys.contains(LogicalKeyboardKey.arrowRight);
    if (left != right) return left ? -1 : 1;
    final pointer = _pointerX;
    if (pointer == null) return 0;
    final diff = pointer - (game.x + ClimberGame.wizardWidth / 2);
    return diff.abs() < 10 ? 0 : diff.sign;
  }

  void _tick(Duration now) {
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = now;
    if (!_started || game.over) return;
    setState(() => game.step(dt, steer: _steer));
    if (game.over && !_saved) {
      _saved = true;
      widget.session.recordClimberScore(game.score);
    }
  }

  /// Screen top of a world height.
  double _top(double worldY) =>
      ClimberView.viewHeight - (worldY - game.cameraY);

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final best = widget.session.climberBest;
    // The panel spans the prompt bar's width; the game itself still plays
    // out in the fixed, tuned viewWidth, centred inside it.
    final boxWidth = widget.width < ClimberView.viewWidth
        ? ClimberView.viewWidth
        : widget.width;
    return Container(
      width: boxWidth,
      height: ClimberView.viewHeight,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [quest.violet.withValues(alpha: 0.18), quest.surface],
        ),
        // Square bottom corners: this panel sits flush on the prompt bar,
        // whose top corners square up to match while the game is open.
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        border: Border.all(color: quest.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Center(
        child: SizedBox(
          width: ClimberView.viewWidth,
          height: ClimberView.viewHeight,
          child: MouseRegion(
            onHover: (e) => _pointerX = e.localPosition.dx,
            onExit: (_) => _pointerX = null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => _click(),
              child: Stack(
                children: [
                  for (final ledge in game.ledges)
                    if (!ledge.broken)
                      Positioned(
                        left: ledge.x,
                        top: _top(ledge.y),
                        width: Ledge.width,
                        height: Ledge.height,
                        child: _LedgeView(ledge.kind),
                      ),
                  Positioned(
                    left: game.x - 4,
                    top: _top(game.y) - ClimberGame.wizardHeight,
                    height: ClimberGame.wizardHeight,
                    child: Image.asset(
                      'assets/wizard/wizard_idle_'
                      '${game.facingLeft ? 'left' : 'right'}.png',
                      filterQuality: FilterQuality.none,
                      gaplessPlayback: true,
                      semanticLabel: 'Little wizard',
                    ),
                  ),
                  Positioned(
                    left: 12,
                    top: 8,
                    child: Text(
                      'height ${game.score.toString().padLeft(5, '0')}'
                      '   best ${best.toString().padLeft(5, '0')}',
                      style: monoStyle(
                        context,
                        size: 12,
                      ).copyWith(color: quest.muted),
                    ),
                  ),
                  Positioned(
                    right: 2,
                    top: 0,
                    child: IconButton(
                      tooltip: 'Stop playing',
                      visualDensity: VisualDensity.compact,
                      iconSize: 16,
                      onPressed: () => widget.session.setClimberOn(false),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                  if (!_started || game.over)
                    Positioned.fill(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: quest.surface.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: quest.border),
                          ),
                          child: Text(
                            game.over
                                ? (game.score >= best && game.score > 0
                                      ? 'New best: ${game.score}!\nClick to climb again'
                                      : 'He fell!\nClick to climb again')
                                : 'Stimulation II\n'
                                      'Steer with ← → or the mouse.\n'
                                      'Click to start climbing',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.45,
                              fontWeight: FontWeight.w600,
                              color: quest.accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One ledge: a parchment page, a cloud, cracked stone, or a page with a
/// spring scroll.
class _LedgeView extends StatelessWidget {
  const _LedgeView(this.kind);

  final PlatformKind kind;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final (fill, edge) = switch (kind) {
      PlatformKind.page ||
      PlatformKind.spring => (const Color(0xFFEBD5A6), const Color(0xFF8A6A3B)),
      PlatformKind.cloud => (
        Colors.white.withValues(alpha: 0.9),
        const Color(0xFF9DB4D6),
      ),
      PlatformKind.crumble => (
        const Color(0xFF8E8A99),
        const Color(0xFF55505F),
      ),
    };
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: Container(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(
                kind == PlatformKind.cloud ? 10 : 3,
              ),
              border: Border.all(color: edge, width: 1.5),
            ),
          ),
        ),
        if (kind == PlatformKind.crumble)
          Positioned(
            left: Ledge.width * 0.4,
            top: 1,
            child: Text(
              '⟋',
              style: TextStyle(fontSize: 9, height: 1, color: edge),
            ),
          ),
        if (kind == PlatformKind.spring)
          Positioned(
            left: Ledge.width / 2 - 9,
            top: -15,
            child: Icon(
              Icons.keyboard_double_arrow_up,
              size: 18,
              color: quest.violet,
            ),
          ),
      ],
    );
  }
}
