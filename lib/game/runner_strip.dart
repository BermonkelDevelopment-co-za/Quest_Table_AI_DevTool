import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../chat/quest_session.dart';
import '../theme/app_theme.dart';
import 'runner_game.dart';

/// Stimulation I on top of the prompt bar: the wizard runs, bugs and failed
/// builds come at him, click the strip or press ↑ to jump (not Space, so
/// typing in the bar never jumps). Best score is saved with the settings.
class RunnerStrip extends StatefulWidget {
  const RunnerStrip({required this.session, this.game, super.key});

  final QuestSession session;

  /// For tests: a game to drive by hand.
  final RunnerGame? game;

  static const height = 76.0;

  @override
  State<RunnerStrip> createState() => _RunnerStripState();
}

class _RunnerStripState extends State<RunnerStrip>
    with SingleTickerProviderStateMixin {
  static final bool _inTest =
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  late final RunnerGame game = widget.game ?? RunnerGame();
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  double _width = 0;
  bool _saved = false;
  late bool _wasBusy = widget.session.isBusy;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    widget.session.addListener(_onSessionChange);
    _ticker = createTicker(_tick);
    if (!_inTest) _ticker.start();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    widget.session.removeListener(_onSessionChange);
    _ticker.dispose();
    super.dispose();
  }

  // The run just finished while the wizard was already down: close the
  // strip instead of leaving it waiting for a click nobody will give it.
  void _onSessionChange() {
    final busy = widget.session.isBusy;
    if (_wasBusy && !busy && game.over) {
      widget.session.closeMiniGame(climber: false, score: game.score);
    }
    _wasBusy = busy;
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowUp) {
      return false;
    }
    _press();
    return true;
  }

  void _press() => setState(() {
    if (game.over) {
      game.restart();
      _saved = false;
    } else {
      game.jump();
    }
  });

  void _tick(Duration now) {
    // Cap a frame at 50 ms so a hiccup doesn't teleport the wizard.
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = now;
    if (_width <= 0 || game.over) return;
    setState(() => game.step(dt, _width));
    if (game.over && !_saved) {
      _saved = true;
      widget.session.recordGameScore(game.score);
    }
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final best = widget.session.gameBest;
    final frame = (game.score ~/ 4) % 8;
    final wizard = game.over || !game.onGround
        ? 'assets/wizard/wizard_idle_right.png'
        : 'assets/wizard/wizard_walk_right_$frame.png';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _press(),
      child: SizedBox(
        height: RunnerStrip.height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            _width = constraints.maxWidth;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                // The ground: the top edge of the prompt bar below.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(height: 1, color: quest.border),
                ),
                for (final o in game.obstacles)
                  Positioned(
                    left: o.x,
                    bottom: 0,
                    width: Obstacle.width,
                    height: Obstacle.height,
                    child: Icon(
                      o.kind == ObstacleKind.bug
                          ? Icons.bug_report
                          : Icons.error,
                      size: Obstacle.height,
                      color: o.kind == ObstacleKind.bug
                          ? quest.added
                          : quest.removed,
                    ),
                  ),
                Positioned(
                  left: RunnerGame.wizardX - 6,
                  bottom: game.y,
                  height: RunnerGame.wizardHeight + 4,
                  child: Image.asset(
                    wizard,
                    filterQuality: FilterQuality.none,
                    gaplessPlayback: true,
                    semanticLabel: 'Little wizard',
                  ),
                ),
                Positioned(
                  right: 30,
                  top: 0,
                  child: Text(
                    '${game.score.toString().padLeft(5, '0')}'
                    '   best ${best.toString().padLeft(5, '0')}',
                    style: monoStyle(
                      context,
                      size: 12,
                    ).copyWith(color: quest.muted),
                  ),
                ),
                Positioned(
                  right: 0,
                  top: -8,
                  child: IconButton(
                    tooltip: 'Stop playing',
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    onPressed: () => widget.session.setGameOn(false),
                    icon: const Icon(Icons.close),
                  ),
                ),
                if (game.over)
                  Positioned.fill(
                    child: Center(
                      child: Text(
                        game.score >= best && game.score > 0
                            ? 'New best: ${game.score}!  Click or ↑ to play again'
                            : 'Caught by a bug!  Click or ↑ to play again',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: quest.accent,
                        ),
                      ),
                    ),
                  )
                else if (game.score == 0 && game.obstacles.isEmpty)
                  Positioned.fill(
                    child: Center(
                      child: Text(
                        'Click or press ↑ to jump',
                        style: TextStyle(fontSize: 12.5, color: quest.muted),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
