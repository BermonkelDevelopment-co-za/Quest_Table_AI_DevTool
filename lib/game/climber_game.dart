import 'dart:math';

/// The kinds of ledge the wizard can bounce on.
enum PlatformKind {
  /// A floating spellbook page: plain, stays put.
  page,

  /// A cloud that drifts left and right.
  cloud,

  /// A cracked stone ledge: one bounce, then it crumbles away.
  crumble,

  /// A page with a spring scroll on it: launches him extra high.
  spring,
}

class Ledge {
  Ledge(this.x, this.y, this.kind, {this.drift = 0});

  /// Left edge, and height of the top surface, in world units (y up).
  double x;
  final double y;
  final PlatformKind kind;

  /// Clouds: sideways speed in units per second (flips at the walls).
  double drift;
  bool broken = false;

  static const width = 64.0;
  static const height = 12.0;
}

/// "Stimulation II": the wizard bounces upwards by himself; steer him left
/// and right onto ledges and climb as high as you can. Falling off the bottom
/// ends the run. Pure rules, no Flutter, so tests can step it.
///
/// World units are logical pixels; y grows upwards, the camera follows him.
class ClimberGame {
  ClimberGame({this.width = 420, this.viewHeight = 420, Random? random})
    : _random = random ?? Random() {
    restart();
  }

  final double width;
  final double viewHeight;
  final Random _random;

  static const wizardWidth = 26.0;
  static const wizardHeight = 40.0;
  static const gravity = 1500.0;
  static const bounceSpeed = 760.0;
  static const springSpeed = 1250.0;
  static const steerSpeed = 330.0;

  /// The highest a normal bounce reaches: gaps stay below this.
  static double get reach => bounceSpeed * bounceSpeed / (2 * gravity);

  late double x;
  late double y;
  double vy = 0;

  /// Bottom of the view, in world units.
  double cameraY = 0;
  double _highest = 0;
  bool over = false;
  bool facingLeft = false;
  final List<Ledge> ledges = [];

  /// Points: one per 10 units climbed.
  int get score => (_highest / 10).floor();

  void restart() {
    ledges.clear();
    x = width / 2 - wizardWidth / 2;
    y = 20;
    vy = bounceSpeed;
    cameraY = 0;
    _highest = 0;
    over = false;
    // A wide floor of pages to start on, then the climb.
    ledges.add(Ledge(width / 2 - Ledge.width / 2, 8, PlatformKind.page));
    _fillUpTo(viewHeight * 2);
  }

  /// Moves the world on by [dt] seconds; [steer] is -1 (left), 0 or 1.
  void step(double dt, {double steer = 0}) {
    if (over) return;
    if (steer != 0) facingLeft = steer < 0;
    x += steer * steerSpeed * dt;
    // Off one side, back in on the other.
    if (x + wizardWidth / 2 < 0) x += width;
    if (x + wizardWidth / 2 > width) x -= width;

    final before = y;
    vy -= gravity * dt;
    y += vy * dt;

    for (final ledge in ledges) {
      if (ledge.kind == PlatformKind.cloud) {
        ledge.x += ledge.drift * dt;
        if (ledge.x < 0 || ledge.x + Ledge.width > width) {
          ledge.drift = -ledge.drift;
          ledge.x = ledge.x.clamp(0, width - Ledge.width);
        }
      }
    }

    // Landing: only while falling, when his feet cross a ledge's top.
    if (vy < 0) {
      for (final ledge in ledges) {
        if (ledge.broken) continue;
        final overlaps =
            x + wizardWidth - 4 > ledge.x && x + 4 < ledge.x + Ledge.width;
        if (overlaps && before >= ledge.y && y <= ledge.y) {
          y = ledge.y;
          vy = ledge.kind == PlatformKind.spring ? springSpeed : bounceSpeed;
          if (ledge.kind == PlatformKind.crumble) ledge.broken = true;
          break;
        }
      }
    }

    _highest = max(_highest, y);
    // The camera only ever moves up, keeping him in the lower half.
    cameraY = max(cameraY, y - viewHeight * 0.45);
    ledges.removeWhere((l) => l.y < cameraY - 40);
    _fillUpTo(cameraY + viewHeight * 2);

    if (y + wizardHeight < cameraY) over = true;
  }

  /// Adds ledges up to [top], always within one bounce of the last one.
  void _fillUpTo(double top) {
    // Measured from the last ledge he can rely on (not crumbling stone).
    var last = ledges
        .where((l) => l.kind != PlatformKind.crumble)
        .map((l) => l.y)
        .fold(0.0, max);
    final safe = reach * 0.8; // never past 80% of a normal bounce
    while (last < top) {
      // Gaps widen as he climbs.
      final hardness = min(1.0, last / 6000);
      final widest = 40 + (safe - 40) * (0.45 + 0.55 * hardness);
      final gap = 40 + _random.nextDouble() * (widest - 40);
      final roll = _random.nextDouble();
      final kind = roll < 0.07
          ? PlatformKind.spring
          : roll < 0.07 + 0.25 * hardness + 0.05
          ? PlatformKind.crumble
          : roll < 0.45
          ? PlatformKind.cloud
          : PlatformKind.page;
      ledges.add(
        Ledge(
          _random.nextDouble() * (width - Ledge.width),
          last + gap,
          kind,
          drift: kind == PlatformKind.cloud
              ? (40 + _random.nextDouble() * 60) * (_random.nextBool() ? 1 : -1)
              : 0,
        ),
      );
      if (kind != PlatformKind.crumble) {
        last += gap;
        continue;
      }
      // Crumbling stone is only a bonus: a solid page is always in reach
      // of the last solid one too.
      last += min(gap + 30 + _random.nextDouble() * 40, safe);
      ledges.add(
        Ledge(
          _random.nextDouble() * (width - Ledge.width),
          last,
          PlatformKind.page,
        ),
      );
    }
  }
}
