import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/status_line.dart';
import 'package:quest_table/board/board.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/history/quest_store.dart';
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

const _qa = RoleConfig(
  name: 'QA Engineer',
  order: [AgentTool.claude],
  sharedInstructions: '',
  responsibilities: '',
  tuning: {},
  personas: {AgentTool.claude: Persona(name: 'Clueso')},
  issuesToBoard: true,
);

/// The Claude fixture with [reply] as the final answer.
FakeProcess _claudeReplying(String reply) => FakeProcess(
  stdoutLines: [
    for (final line in File(
      'test/fixtures/claude_success.jsonl',
    ).readAsLinesSync())
      line.replaceFirst(
        '"result":"hi"',
        '"result":"${reply.replaceAll('\n', r'\n')}"',
      ),
  ],
);

const _reply =
    'Found two bugs.\n'
    'ISSUE: Login loops after sign-in | lib/auth/login.dart:42, '
    'test/auth/login_test.dart fails\n'
    'ISSUE: Empty name is accepted\n'
    'STATUS: NEEDS_FIX';

void main() {
  test('ISSUE lines give a title and optional details', () {
    expect(parseIssues(_reply), [
      (
        title: 'Login loops after sign-in',
        text: 'lib/auth/login.dart:42, test/auth/login_test.dart fails',
      ),
      (title: 'Empty name is accepted', text: ''),
    ]);
    expect(parseIssues('No ISSUE here\nSTATUS: DONE'), isEmpty);
  });

  test('the same open issue is not added twice', () {
    final board = Board();
    expect(board.addIssues([(title: 'Crash', text: '')]), 1);
    expect(board.addIssues([(title: 'crash ', text: 'again')]), 0);
    expect(board.inColumn(BoardColumn.issues), hasLength(1));
  });

  group('session', () {
    QuestSession sessionReplying(String reply) => QuestSession(
      chat: ChatController(role: _dev),
      roles: const [_dev, _qa],
      locator: FakeLocator(),
      starter: FakeStarter(
        (exe, args) => args.contains('/usage')
            ? FakeProcess.fixture('claude_usage_report.jsonl')
            : _claudeReplying(reply),
      ).start,
      branchReader: (dir) async => 'main',
      store: MemoryQuestStore(),
      boardStore: MemoryBoardStore(),
    )..openProject(r'C:\flutterapps\demo');

    test('a tester\'s issues go onto the board', () async {
      final session = sessionReplying(_reply);
      session.selectStaff(_qa, AgentTool.claude);
      await session.send('Check the login');

      final issues = session.board!.inColumn(BoardColumn.issues);
      expect(
        [for (final c in issues) c.title],
        ['Login loops after sign-in', 'Empty name is accepted'],
      );
      expect(issues.first.text, contains('login.dart:42'));
      expect(issues.first.text, endsWith('Found by Clueso'));
    });

    test('other roles\' ISSUE lines stay in the chat only', () async {
      final session = sessionReplying(_reply);
      session.selectStaff(_dev, AgentTool.claude);
      await session.send('Fix the login');
      expect(session.board!.inColumn(BoardColumn.issues), isEmpty);
    });
  });

  testWidgets('the Issues panel folds to a strip and opens again', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final boards = MemoryBoardStore();
    boards.load('preview').addIssues([(title: 'Login loops', text: '')]);
    final session = QuestSession(
      chat: ChatController(role: _dev, isPreview: true),
      roles: const [_dev],
      locator: FakeLocator(),
      starter: FakeStarter((_, _) => FakeProcess()).start,
      boardStore: boards,
      manager: const BoardManager(name: 'Merlin Merge', short: 'Merlin'),
    )..selectManager();
    await tester.pumpWidget(QuestTableApp(session: session));
    await tester.pumpAndSettle();

    expect(find.text('Issues'), findsOneWidget);
    expect(find.text('Login loops'), findsOneWidget);

    await tester.tap(find.byTooltip('Minimize issues'));
    await tester.pumpAndSettle();
    expect(find.text('Login loops'), findsNothing);
    expect(find.byTooltip('Show issues'), findsOneWidget);

    await tester.tap(find.byTooltip('Show issues'));
    await tester.pumpAndSettle();
    expect(find.text('Login loops'), findsOneWidget);
  });
}
