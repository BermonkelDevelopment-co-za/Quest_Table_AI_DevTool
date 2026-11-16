import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// The little pixel wizard on the start card: stands for a moment, walks to
/// another spot along the card, turns, and stands again.
///
/// Stands still in widget tests (an endless animation never "settles") and
/// when Windows asks for fewer animations.
class WalkingWizard extends StatefulWidget {
  const WalkingWizard({this.height = 56, this.jumpIn = false, super.key});

  final double height;

  /// Lands from above with a little bounce, as if he jumped down from the
  /// start card onto the prompt bar.
  final bool jumpIn;

  @override
  State<WalkingWizard> createState() => _WalkingWizardState();
}

class _WalkingWizardState extends State<WalkingWizard>
    with SingleTickerProviderStateMixin {
  static const _frames = 8;
  static const _framesPerSecond = 10;
  static const _speed = 38.0; // pixels per second
  static const _walkCell = Size(245, 425); // walk cell
  static const _idleSize = Size(871, 1248); // idle image

  static final bool _inTest =
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  final _random = Random();
  late final Ticker _ticker = createTicker(_tick);

  /// Left edge of the wizard, in pixels from the left of the track.
  double _x = 0;
  double _trackWidth = 0;
  bool _facingLeft = false;
  bool _walking = false;
  double _target = 0;
  Duration _last = Duration.zero;
  Duration _stateStart = Duration.zero;
  Duration _idleFor = const Duration(seconds: 2);
  double _walked = 0;
  bool _placed = false;

  /// How far above his spot he is while landing (0 once landed).
  double _drop = 0;
  static const _jumpHeight = 140.0;
  static const _jumpTime = Duration(milliseconds: 700);

  double get _width => widget.height * _walkCell.width / _walkCell.height;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = _inTest || MediaQuery.disableAnimationsOf(context);
    if (widget.jumpIn && !still && !_placed) _drop = _jumpHeight;
    if (still) {
      _ticker.stop();
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
    if (!still) {
      for (final name in _assets()) {
        precacheImage(
          ResizeImage(
            AssetImage(name),
            height: (widget.height * MediaQuery.devicePixelRatioOf(context))
                .round(),
          ),
          context,
        );
      }
    }
  }

  static Iterable<String> _assets() sync* {
    for (final side in ['left', 'right']) {
      yield 'assets/wizard/wizard_idle_$side.png';
      for (var i = 0; i < _frames; i++) {
        yield 'assets/wizard/wizard_walk_${side}_$i.png';
      }
    }
  }

  void _tick(Duration now) {
    final dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (_trackWidth <= 0) return;
    final maxX = max(0.0, _trackWidth - _width);
    if (_drop > 0) {
      // Falling, then a small bounce on landing.
      final t = (now.inMicroseconds / _jumpTime.inMicroseconds).clamp(0.0, 1.0);
      setState(() {
        _drop = _jumpHeight * (1 - Curves.bounceOut.transform(t));
        if (t >= 1) {
          _drop = 0;
          _stateStart = now;
        }
      });
      return;
    }
    setState(() {
      if (!_walking) {
        if (now - _stateStart < _idleFor) return;
        // Pick somewhere at least a third of the track away and go.
        do {
          _target = _random.nextDouble() * maxX;
        } while ((_target - _x).abs() < maxX / 3 && maxX > 0);
        _facingLeft = _target < _x;
        _walking = true;
        _walked = 0;
        return;
      }
      final step = _speed * dt;
      _walked += step;
      if ((_target - _x).abs() <= step) {
        _x = _target;
        _walking = false;
        _stateStart = now;
        _idleFor = Duration(milliseconds: 1500 + _random.nextInt(3000));
      } else {
        _x += _facingLeft ? -step : step;
      }
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final side = _facingLeft ? 'left' : 'right';
    // One walk cycle per ~0.8 s of walking, tied to distance so feet match.
    final frame = (_walked / _speed * _framesPerSecond).floor() % _frames;
    final asset = _walking
        ? 'assets/wizard/wizard_walk_${side}_$frame.png'
        : 'assets/wizard/wizard_idle_$side.png';
    final idleWidth = widget.height * _idleSize.width / _idleSize.height;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _trackWidth = constraints.maxWidth;
        if (!_placed && _trackWidth > 0) {
          // Lands in the middle of the bar.
          if (widget.jumpIn) _x = max(0.0, (_trackWidth - _width) / 2);
          _placed = true;
        }
        return SizedBox(
          height: widget.height,
          width: double.infinity,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: _x.clamp(0, max(0.0, _trackWidth - _width)),
                bottom: _drop,
                child: SizedBox(
                  width: _walking ? _width : idleWidth,
                  height: widget.height,
                  child: Image.asset(
                    asset,
                    fit: BoxFit.contain,
                    // Pixel art: keep the pixels sharp.
                    filterQuality: FilterQuality.none,
                    cacheHeight: (widget.height * dpr).round(),
                    gaplessPlayback: true,
                    semanticLabel: 'Little wizard',
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
