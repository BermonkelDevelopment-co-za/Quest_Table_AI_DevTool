import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/game/runner_game.dart';
import 'package:quest_table/game/runner_strip.dart';
import 'package:quest_table/history/settings_store.dart';
import 'package:quest_table/main.dart';
import 'package:quest_table/roles/role_config.dart';

import '../support/fake_process.dart';

/// Runs [seconds] of game time in 1/60 s frames on a 600 px track.
void run(RunnerGame game, double seconds) {
  for (var t = 0.0; t < seconds; t += 1 / 60) {
    game.step(1 / 60, 600);
  }
}

void main() {
  test('a jump goes up and lands again', () {
    final game = RunnerGame(random: Random(1))..jump();
    run(game, 0.2);
    expect(game.y, greaterThan(40));
    expect(game.onGround, isFalse);
    run(game, 0.6);
    expect(game.onGround, isTrue);
  });

  test('an obstacle on the ground ends the game; jumping clears it', () {
    final hit = RunnerGame(random: Random(1))
      ..obstacles.add(Obstacle(RunnerGame.wizardX + 2, ObstacleKind.bug));
    hit.step(1 / 60, 600);
    expect(hit.over, isTrue);
    final score = hit.score;
    run(hit, 1);
    expect(hit.score, score, reason: 'nothing moves after game over');

    final cleared = RunnerGame(random: Random(1))
      ..obstacles.add(Obstacle(RunnerGame.wizardX + 60, ObstacleKind.bug))
      ..jump();
    run(cleared, 0.5);
    expect(cleared.over, isFalse);
    expect(
      cleared.obstacles.every((o) => o.x < RunnerGame.wizardX),
      isTrue,
      reason: 'the obstacle passed under him',
    );
  });

  test('score counts up, speed rises to a cap, restart resets', () {
    final game = RunnerGame(random: Random(1));
    // Keep jumping so random obstacles don't end the run.
    for (var i = 0; i < 600; i++) {
      game
        ..jump()
        ..obstacles.clear()
        ..step(1 / 60, 600);
    }
    expect(game.score, greaterThan(100));
    expect(game.speed, greaterThan(RunnerGame.startSpeed));
    expect(game.speed, lessThanOrEqualTo(RunnerGame.maxSpeed));
    game.restart();
    expect(game.score, 0);
    expect(game.speed, RunnerGame.startSpeed);
    expect(game.over, isFalse);
  });

  test('the best score is saved and survives a restart', () {
    final store = MemorySettingsStore();
    QuestSession make() => QuestSession(
      chat: ChatController(role: RoleConfig.basic),
      locator: FakeLocator(),
      starter: FakeStarter((_, _) => FakeProcess()).start,
      settingsStore: store,
    );
    make()
      ..recordGameScore(120)
      ..recordGameScore(80); // lower: ignored
    expect(make().gameBest, 120);
  });

  testWidgets('/castStimulation_I starts the game on the bar', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = QuestSession(
      chat: ChatController(role: RoleConfig.basic, isPreview: true),
      locator: FakeLocator(),
      starter: FakeStarter((_, _) => FakeProcess()).start,
    );
    await tester.pumpWidget(QuestTableApp(session: session));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '/castStim');
    await tester.pump();
    expect(find.text('/castStimulation_I'), findsOneWidget);
    await tester.tap(find.text('/castStimulation_I'));
    await tester.pumpAndSettle();
    expect(session.gameOn, isTrue);
    expect(find.byType(RunnerStrip), findsOneWidget);
    expect(find.text('Click or press ↑ to jump'), findsOneWidget);

    await tester.tap(find.byTooltip('Stop playing'));
    await tester.pumpAndSettle();
    expect(session.gameOn, isFalse);
    expect(find.byType(RunnerStrip), findsNothing);
  });
}
