import 'dart:math';

/// What the wizard has to jump over: a bug, or a failed build.
enum ObstacleKind { bug, failedBuild }

class Obstacle {
  Obstacle(this.x, this.kind);

  /// Left edge, in pixels from the left of the track.
  double x;
  final ObstacleKind kind;

  static const width = 20.0;
  static const height = 22.0;
}

/// "Stimulation I": the wizard runs along the prompt bar and jumps over
/// bugs and failed builds while an agent works. Pure rules, no Flutter, so
/// the tests can step it frame by frame.
class RunnerGame {
  RunnerGame({Random? random}) : _random = random ?? Random();

  final Random _random;

  /// The wizard's box: fixed x, height above the ground [y].
  static const wizardX = 36.0;
  static const wizardWidth = 22.0;
  static const wizardHeight = 36.0;

  static const gravity = 1900.0; // px/s²
  static const jumpSpeed = 600.0; // px/s upwards
  static const startSpeed = 230.0; // px/s the world scrolls
  static const maxSpeed = 520.0;

  double y = 0;
  double _vy = 0;
  double speed = startSpeed;
  final List<Obstacle> obstacles = [];
  double _distance = 0;
  double _spawnIn = 1.2; // seconds until the next obstacle
  bool over = false;

  /// Points: one per 10 px run.
  int get score => (_distance / 10).floor();
  bool get onGround => y <= 0;

  void jump() {
    if (over || !onGround) return;
    _vy = jumpSpeed;
  }

  void restart() {
    y = 0;
    _vy = 0;
    speed = startSpeed;
    obstacles.clear();
    _distance = 0;
    _spawnIn = 1.2;
    over = false;
  }

  /// Moves the world on by [dt] seconds on a track [width] px wide.
  void step(double dt, double width) {
    if (over) return;
    // Jumping and falling.
    _vy -= gravity * dt;
    y = max(0, y + _vy * dt);
    if (y == 0 && _vy < 0) _vy = 0;

    // The world scrolls left and slowly speeds up.
    _distance += speed * dt;
    speed = min(maxSpeed, speed + 6 * dt);
    for (final o in obstacles) {
      o.x -= speed * dt;
    }
    obstacles.removeWhere((o) => o.x + Obstacle.width < 0);

    _spawnIn -= dt;
    if (_spawnIn <= 0) {
      obstacles.add(
        Obstacle(
          width,
          ObstacleKind.values[_random.nextInt(ObstacleKind.values.length)],
        ),
      );
      // Gaps get shorter as it speeds up, but always leave room to land.
      _spawnIn = 0.75 + _random.nextDouble() * 1.1 - (speed - startSpeed) / 900;
      _spawnIn = max(0.55, _spawnIn);
    }

    // A few pixels of forgiveness on every side.
    for (final o in obstacles) {
      final hitX =
          o.x + 4 < wizardX + wizardWidth - 4 &&
          o.x + Obstacle.width - 4 > wizardX + 4;
      if (hitX && y < Obstacle.height - 4) {
        over = true;
        return;
      }
    }
  }
}
