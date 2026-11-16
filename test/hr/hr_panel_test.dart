import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/board/board.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/hr/hr_panel.dart';
import 'package:quest_table/main.dart';
import 'package:quest_table/roles/role_config.dart';
import 'package:quest_table/theme/app_theme.dart';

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
  test('Bertha comes from config/hr.yaml', () {
    final hr = BoardManager.parse(
      File('config/hr.yaml').readAsStringSync(),
      key: 'hr',
      fallbackTitle: 'HR',
    );
    expect(hr.name, 'Bertha');
    expect(hr.title, 'HR');
    expect(
      BoardManager.parse('x: 1', key: 'hr', fallbackTitle: 'HR').title,
      'HR',
    );
  });

  testWidgets('the ring shows how much usage is LEFT', (tester) async {
    Future<void> ring(double? used) => tester.pumpWidget(
      MaterialApp(
        theme: buildQuestTheme(Brightness.light),
        home: Scaffold(body: UsageLeftRing(usedPercent: used)),
      ),
    );
    await ring(25);
    expect(find.text('75%'), findsOneWidget);
    await ring(100);
    expect(find.text('0%'), findsOneWidget);
    await ring(null);
    expect(find.text('–'), findsOneWidget);
  });

  testWidgets('picking Bertha opens business cards; the bar sends nothing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final starter = FakeStarter((_, _) => FakeProcess());
    final chat = ChatController(role: _dev)
      ..setUsagePercent(AgentTool.codex, 96)
      ..setUsagePercent(AgentTool.claude, 20);
    final session = QuestSession(
      chat: chat,
      roles: const [_dev],
      locator: FakeLocator(),
      starter: starter.start,
      boardStore: MemoryBoardStore(),
      manager: const BoardManager(name: 'Merlin Merge', short: 'Merlin'),
      hr: const BoardManager(title: 'HR', name: 'Bertha'),
    )..openProject(r'C:\flutterapps\demo');
    await tester.pumpWidget(QuestTableApp(session: session));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Choose staff'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bertha | HR | Quest Table').last);
    await tester.pumpAndSettle();
    expect(session.hrSelected, isTrue);
    expect(find.text("Bertha's staff files"), findsOneWidget);

    // One card per staff member; agents show the usage they have LEFT.
    final cards = find.byType(StaffCard);
    expect(cards, findsNWidgets(4)); // Codey, Clyde, Merlin, Bertha
    expect(
      find.descendant(of: cards, matching: find.text('Codey')),
      findsOneWidget,
    );
    expect(find.text('4%'), findsOneWidget); // Codex 96% used
    expect(find.text('80%'), findsOneWidget); // Claude 20% used
    expect(find.byType(UsageLeftRing), findsNWidgets(2));

    // Typing in the bar while Bertha is picked starts nothing.
    await tester.enterText(find.byType(TextField).first, 'hello');
    await tester.tap(find.byTooltip('Send (Enter)'));
    await tester.pumpAndSettle();
    expect(
      starter.started.where((p) => !p.arguments.contains('/usage')),
      isEmpty,
    );

    // Picking an agent closes her files.
    await tester.tap(find.byTooltip('Choose staff'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clyde | Developer | Claude').last);
    await tester.pumpAndSettle();
    expect(session.hrSelected, isFalse);
    expect(find.text("Bertha's staff files").hitTestable(), findsNothing);
  });
}
