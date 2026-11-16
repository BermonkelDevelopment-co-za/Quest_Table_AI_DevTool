import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/game/climber_game.dart';
import 'package:quest_table/game/climber_panel.dart';
import 'package:quest_table/history/settings_store.dart';
import 'package:quest_table/main.dart';
import 'package:quest_table/roles/role_config.dart';

import '../support/fake_process.dart';

/// A game with exactly the given ledges (no random ones in the way).
ClimberGame only(List<Ledge> ledges) {
  final game = ClimberGame(random: Random(3));
  game.ledges
    ..clear()
    ..addAll(ledges);
  return game;
}

void fall(ClimberGame game, {required double from}) {
  game
    ..y = from
    ..vy = -10;
}

void steps(ClimberGame game, int frames, {double steer = 0}) {
  for (var i = 0; i < frames; i++) {
    game.step(1 / 60, steer: steer);
  }
}

void main() {
  test('falling onto a page bounces him back up', () {
    final game = only([Ledge(game0X, 100, PlatformKind.page)]);
    fall(game, from: 120);
    steps(game, 10);
    expect(game.vy, greaterThan(0), reason: 'bounced');
    expect(game.over, isFalse);
  });

  test('a spring scroll launches him higher than a page', () {
    double peak(PlatformKind kind) {
      final game = only([Ledge(game0X, 100, kind)]);
      fall(game, from: 120);
      var top = 0.0;
      for (var i = 0; i < 120; i++) {
        game.step(1 / 60);
        top = max(top, game.y);
      }
      return top;
    }

    expect(peak(PlatformKind.spring), greaterThan(peak(PlatformKind.page)));
  });

  test('crumbling stone breaks after one bounce', () {
    final ledge = Ledge(game0X, 100, PlatformKind.crumble);
    final game = only([ledge]);
    fall(game, from: 120);
    steps(game, 10);
    expect(ledge.broken, isTrue);
  });

  test('with nothing below him he falls off and the run ends', () {
    final game = only([]);
    game.vy = 0;
    steps(game, 120);
    expect(game.over, isTrue);
  });

  test('off one side, back in on the other', () {
    final game = only([]);
    game
      ..x = -ClimberGame.wizardWidth
      ..vy = 400;
    game.step(1 / 60, steer: -1);
    expect(game.x, greaterThan(game.width / 2));
  });

  test('generated ledges are always within one bounce of each other', () {
    for (var seed = 0; seed < 5; seed++) {
      final game = ClimberGame(random: Random(seed));
      // Climb the camera far up so lots of level gets generated.
      for (var h = 0.0; h < 9000; h += 300) {
        game
          ..y = h
          ..vy = ClimberGame.bounceSpeed
          ..step(1 / 60);
      }
      final solid = [
        for (final l in game.ledges)
          if (l.kind != PlatformKind.crumble) l.y,
      ]..sort();
      for (var i = 1; i < solid.length; i++) {
        expect(
          solid[i] - solid[i - 1],
          lessThan(ClimberGame.reach),
          reason: 'seed $seed, gap at ${solid[i - 1]}',
        );
      }
    }
  });

  test('the best height is saved', () {
    final store = MemorySettingsStore();
    QuestSession make() => QuestSession(
      chat: ChatController(role: RoleConfig.basic),
      locator: FakeLocator(),
      starter: FakeStarter((_, _) => FakeProcess()).start,
      settingsStore: store,
    );
    make().recordClimberScore(240);
    expect(make().climberBest, 240);
  });

  testWidgets('/castStimulation_II opens the climb above the bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = QuestSession(
      chat: ChatController(role: RoleConfig.basic, isPreview: true),
      locator: FakeLocator(),
      starter: FakeStarter((_, _) => FakeProcess()).start,
    );
    await tester.pumpWidget(QuestTableApp(session: session));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '/castStimulation_II');
    await tester.pump();
    await tester.tap(find.widgetWithText(InkWell, '/castStimulation_II'));
    await tester.pumpAndSettle();
    expect(session.climberOn, isTrue);
    expect(find.byType(ClimberView), findsOneWidget);
    expect(find.textContaining('Click to start climbing'), findsOneWidget);

    await tester.tap(find.byTooltip('Stop playing'));
    await tester.pumpAndSettle();
    expect(session.climberOn, isFalse);
  });
}

/// A ledge right under the wizard's starting spot.
const game0X = 420 / 2 - Ledge.width / 2;
