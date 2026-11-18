import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_settings.dart';
import 'package:quest_table/agents/ponytail.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/main.dart';
import 'package:quest_table/roles/role_config.dart';

import '../support/fake_process.dart';

const _dev = RoleConfig(
  name: 'Developer',
  order: [AgentTool.codex, AgentTool.claude],
  sharedInstructions: '',
  responsibilities: '',
  tuning: {},
  personas: {
    AgentTool.codex: Persona(name: 'Codey'),
    AgentTool.claude: Persona(name: 'Clyde'),
  },
);

void main() {
  testWidgets('the scroll button opens the jutsu with each agent\'s settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = QuestSession(
      chat: ChatController(role: _dev),
      roles: const [_dev],
      locator: FakeLocator(),
      starter: FakeStarter((_, _) => FakeProcess()).start,
      ponytailDetector: () => const PonytailInstall(claude: true, codex: false),
    )..refreshPonytail();
    await tester.pumpWidget(QuestTableApp(session: session));
    await tester.pumpAndSettle();
    expect(find.text('Jutsu'), findsNothing);

    await tester.tap(find.byTooltip('Jutsu (plugins)'));
    await tester.pumpAndSettle();
    expect(session.jutsuOpen, isTrue);
    expect(find.text('Jutsu'), findsOneWidget);
    expect(find.text('Ponytail'), findsOneWidget);
    expect(find.text('Quest Graph'), findsOneWidget);

    // Clyde has Ponytail: pick his level on the scroll.
    await tester.tap(find.text('Ultra'));
    await tester.pumpAndSettle();
    expect(session.settingsFor(AgentTool.claude).ponytail, PonytailLevel.ultra);
    // Codey doesn't: the scroll says how to install it.
    expect(find.textContaining('codex plugin add'), findsOneWidget);

    // Quest Graph off for Codey.
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(session.questGraphFor(AgentTool.codex), isFalse);

    await tester.tap(find.byTooltip('Roll up'));
    await tester.pumpAndSettle();
    expect(session.jutsuOpen, isFalse);
  });

  testWidgets('/jutsuQuestGraph opens the map on the bar', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = QuestSession(
      chat: ChatController(role: _dev, isPreview: true),
      roles: const [_dev],
      locator: FakeLocator(),
      starter: FakeStarter((_, _) => FakeProcess()).start,
    );
    await tester.pumpWidget(QuestTableApp(session: session));
    await tester.pumpAndSettle();
    final bar = find.byType(TextField).first;
    await tester.enterText(bar, '/jutsuQuestGraph');
    await tester.tap(bar);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(session.graphOpen, isTrue);
    // The preview has no project, so no map yet.
    expect(find.text('Open a project to see its map.'), findsOneWidget);

    // One window on the bar at a time: opening the jutsu closes the map.
    session.setJutsuOpen(true);
    await tester.pumpAndSettle();
    expect(session.graphOpen, isFalse);

    await tester.tap(find.byTooltip('Roll up'));
    await tester.pumpAndSettle();
    expect(session.jutsuOpen, isFalse);
  });
}
