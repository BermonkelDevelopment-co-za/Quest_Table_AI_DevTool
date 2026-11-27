import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

const _legal = RoleConfig(
  name: 'Legal Advisor',
  order: [AgentTool.claude],
  sharedInstructions: '',
  responsibilities: '',
  tuning: {},
  personas: {AgentTool.claude: Persona(name: 'CLuhan')},
);

/// The Claude fixture, ending with the given STATUS line.
FakeProcess _claudeEndingWith(String status) => FakeProcess(
  stdoutLines: [
    for (final line in File(
      'test/fixtures/claude_success.jsonl',
    ).readAsLinesSync())
      line.replaceFirst('"result":"hi"', '"result":"Done.\\nSTATUS: $status"'),
  ],
);

void main() {
  group('board', () {
    test('cards move between columns; a move by hand clears the badge', () {
      final board = Board();
      final card = board.add('  Fix login  ', text: 'after sign-in ');
      expect(card.column, BoardColumn.todo);
      expect(card.prompt, 'Fix login\n\nafter sign-in');

      board.move(card, BoardColumn.todo, badge: 'Needs fix');
      expect(card.badge, 'Needs fix');
      board.move(card, BoardColumn.ideas);
      expect(board.inColumn(BoardColumn.ideas), [card]);
      expect(card.badge, isNull);
    });

    test('Done keeps only the last 25 cards', () {
      final board = Board();
      for (var i = 0; i < 30; i++) {
        board.move(board.add('Task $i'), BoardColumn.done);
      }
      final done = board.inColumn(BoardColumn.done);
      expect(done, hasLength(Board.doneLimit));
      expect(done.first.title, 'Task 5');
      expect(done.last.title, 'Task 29');
      // Other columns are never trimmed.
      for (var i = 0; i < 30; i++) {
        board.add('Idea $i', column: BoardColumn.ideas);
      }
      expect(board.inColumn(BoardColumn.ideas), hasLength(30));
    });

    test('saved per project as JSON and loaded back', () {
      final dir = Directory.systemTemp.createTempSync('qt_board');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = FileBoardStore(dir);
      final board = store.load(r'C:\flutterapps\demo');
      board
        ..add('Idea', column: BoardColumn.ideas)
        ..setAutoStart(true);
      final card = board.add('Task', text: 'details')..agent = AgentTool.claude;
      board.move(card, BoardColumn.todo, badge: 'Blocked');

      final again = FileBoardStore(dir).load(r'c:/flutterapps/DEMO');
      expect(again.autoStart, isTrue);
      expect([for (final c in again.cards) c.title], ['Idea', 'Task']);
      final task = again.cards.last;
      expect(task.text, 'details');
      expect(task.agent, AgentTool.claude);
      expect(task.badge, 'Blocked');
      // Another project has its own, empty board.
      expect(store.load(r'C:\flutterapps\other').cards, isEmpty);
    });

    test('a broken file starts an empty board', () {
      final dir = Directory.systemTemp.createTempSync('qt_board');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = FileBoardStore(dir);
      store.fileFor('x')
        ..createSync(recursive: true)
        ..writeAsStringSync('{not json');
      expect(store.load('x').cards, isEmpty);
    });

    test('the Branch Master comes from config/board.yaml', () {
      final manager = BoardManager.parse(
        File('config/board.yaml').readAsStringSync(),
      );
      expect(manager.title, 'Branch Master');
      expect(manager.name, 'Merlin Merge');
      expect(manager.short, 'Merlin');
      expect(manager.avatar, 'assets/avatars/merlin.webp');
      expect(File(manager.avatar!).existsSync(), isTrue);
      expect(BoardManager.parse('nothing: here').name, 'Branch Master');
    });
  });

  group('session', () {
    late FakeStarter starter;
    late QuestSession session;
    late Board board;

    void setUpSession(FakeProcess Function() run) {
      starter = FakeStarter(
        (exe, args) => args.contains('/usage')
            ? FakeProcess.fixture('claude_usage_report.jsonl')
            : run(),
      );
      session =
          QuestSession(
              chat: ChatController(role: _dev),
              roles: const [_dev, _legal],
              locator: FakeLocator(),
              starter: starter.start,
              branchReader: (dir) async => 'main',
              store: MemoryQuestStore(),
              boardStore: MemoryBoardStore(),
            )
            ..autoHandover = false
            ..openProject(r'C:\flutterapps\demo');
      board = session.board!;
    }

    test('the prompt bar adds cards while the Branch Master is picked', () {
      setUpSession(() => _claudeEndingWith('DONE'));
      session.selectManager();
      expect(session.managerSelected, isTrue);
      session.addCard('Fix login\nIt loops after sign-in');
      final card = board.inColumn(BoardColumn.todo).single;
      expect(card.title, 'Fix login');
      expect(card.text, 'It loops after sign-in');

      session.selectStaff(_legal, AgentTool.claude);
      expect(session.managerSelected, isFalse);
    });

    test('a started card runs with that agent and lands in Done', () async {
      setUpSession(() => _claudeEndingWith('DONE'));
      final card = board.add('Say hi');
      session.selectManager();
      await session.startCard(card, AgentTool.claude);

      expect(session.managerSelected, isFalse);
      expect(session.chat.activeAgent, AgentTool.claude);
      expect(
        starter.started.where((p) => !p.arguments.contains('/usage')),
        hasLength(1),
      );
      expect(card.column, BoardColumn.done);
      expect(card.agent, AgentTool.claude);
      expect(card.questId, isNotNull);
    });

    test('NEEDS_FIX and BLOCKED go back to To do with a badge', () async {
      var status = 'NEEDS_FIX';
      setUpSession(() => _claudeEndingWith(status));
      final card = board.add('Fix it');
      await session.startCard(card, AgentTool.claude);
      expect(card.column, BoardColumn.todo);
      expect(card.badge, 'Needs fix');

      status = 'BLOCKED';
      await session.startCard(card, AgentTool.claude);
      expect(card.badge, 'Blocked');
    });

    test('a card started during a run is queued, then runs next', () async {
      final running = FakeProcess(runUntilKilled: true);
      var first = true;
      setUpSession(() {
        if (!first) return _claudeEndingWith('DONE');
        first = false;
        return running;
      });
      session.chat.selectAgent(AgentTool.claude);
      final sending = session.send('Something long');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(session.isBusy, isTrue);

      final card = board.add('Next task');
      await session.startCard(card, AgentTool.claude);
      expect(card.badge, TaskCard.queued);

      running.kill();
      await sending;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(card.column, BoardColumn.done);
    });
  });

  group('Auto-start queue', () {
    // The fixture is Claude's stream format, so Claude must be the dev
    // team's first developer for these two tests.
    const dev = RoleConfig(
      name: 'Developer',
      order: [AgentTool.claude, AgentTool.codex],
      sharedInstructions: '',
      responsibilities: '',
      tuning: {},
      personas: {
        AgentTool.codex: Persona(name: 'Codey'),
        AgentTool.claude: Persona(name: 'Clyde'),
      },
    );

    QuestSession makeSession(FakeStarter starter) =>
        QuestSession(
            chat: ChatController(role: dev),
            roles: const [dev],
            locator: FakeLocator(),
            starter: starter.start,
            branchReader: (dir) async => 'main',
            store: MemoryQuestStore(),
            boardStore: MemoryBoardStore(),
          )
          ..autoHandover = false
          ..openProject(r'C:\flutterapps\demo');

    test('starts the first To do card right away, chains through To do, '
        'then turns itself off once none are left', () async {
      final starter = FakeStarter(
        (exe, args) => args.contains('/usage')
            ? FakeProcess.fixture('claude_usage_report.jsonl')
            : _claudeEndingWith('DONE'),
      );
      final session = makeSession(starter);
      final board = session.board!;
      final cardA = board.add('Task A');
      final cardB = board.add('Task B');

      session.setBoardAutoStart(true);
      await Future<void>.delayed(const Duration(milliseconds: 300));

      expect(cardA.column, BoardColumn.done);
      expect(cardB.column, BoardColumn.done);
      expect(board.autoStart, isFalse);
    });

    test('a card that comes back Blocked is not started again', () async {
      var runs = 0;
      final starter = FakeStarter((exe, args) {
        if (args.contains('/usage')) {
          return FakeProcess.fixture('claude_usage_report.jsonl');
        }
        runs++;
        return _claudeEndingWith('BLOCKED');
      });
      final session = makeSession(starter);
      final board = session.board!;
      final card = board.add('Task A');

      session.setBoardAutoStart(true);
      await Future<void>.delayed(const Duration(milliseconds: 300));

      expect(runs, 1);
      expect(card.column, BoardColumn.todo);
      expect(card.badge, 'Blocked');
      expect(board.autoStart, isFalse);
    });

    test('turning it off while a quest runs stops it starting the next card '
        'once that one finishes', () async {
      final running = FakeProcess(runUntilKilled: true);
      var first = true;
      final starter = FakeStarter((exe, args) {
        if (args.contains('/usage')) {
          return FakeProcess.fixture('claude_usage_report.jsonl');
        }
        if (first) {
          first = false;
          return running;
        }
        return _claudeEndingWith('DONE');
      });
      final session = makeSession(starter);
      final board = session.board!;
      final cardA = board.add('Task A');
      final cardB = board.add('Task B');

      session.setBoardAutoStart(true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(session.isBusy, isTrue);
      expect(cardA.column, BoardColumn.inProgress);

      session.setBoardAutoStart(false);
      running.kill();
      await Future<void>.delayed(const Duration(milliseconds: 150));

      // Killing it ends the run early, so Task A lands back in To do with
      // a badge — but Task B is never touched: Auto-start was off by the
      // time Task A's run ended, so it didn't chain to the next card.
      expect(cardA.column, BoardColumn.todo);
      expect(cardA.badge, isNotNull);
      expect(cardB.column, BoardColumn.todo);
      expect(cardB.badge, isNull);
      expect(cardB.agent, isNull);
      expect(board.autoStart, isFalse);
    });
  });

  testWidgets(
    'picking the Branch Master opens the board; other staff closes it',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final boards = MemoryBoardStore();
      boards.load('preview').add('Fix login redirect');
      final session = QuestSession(
        chat: ChatController(role: _dev, isPreview: true),
        roles: const [_dev, _legal],
        locator: FakeLocator(),
        starter: FakeStarter((_, _) => FakeProcess()).start,
        boardStore: boards,
        manager: const BoardManager(name: 'Merlin Merge', short: 'Merlin'),
      );
      await tester.pumpWidget(QuestTableApp(session: session));
      await tester.pumpAndSettle();

      // Merlin's note shows the waiting task above the bar, open to
      // either developer since it wasn't dragged onto one of them.
      expect(find.textContaining('1 task waiting'), findsOneWidget);
      expect(find.text('Start with Codey'), findsOneWidget);
      expect(find.text('Start with Clyde'), findsOneWidget);

      await tester.tap(find.byTooltip('Choose staff'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Merlin Merge | Branch Master | Quest Table').last,
      );
      await tester.pumpAndSettle();
      expect(session.managerSelected, isTrue);
      expect(find.text("Merlin Merge's board"), findsOneWidget);
      expect(find.text('Give Merlin a task for the board…'), findsOneWidget);
      expect(find.byTooltip('Model and effort for Codex'), findsNothing);

      // Typing adds a card to To do.
      await tester.enterText(find.byType(TextField).first, 'Write tests');
      await tester.pump();
      await tester.tap(find.byTooltip('Send (Enter)'));
      await tester.pumpAndSettle();
      expect(find.text('Write tests'), findsOneWidget);

      await tester.tap(find.byTooltip('Choose staff'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clyde | Developer | Claude').last);
      await tester.pumpAndSettle();
      expect(session.managerSelected, isFalse);
      expect(find.text("Merlin Merge's board").hitTestable(), findsNothing);
      expect(find.textContaining('2 tasks waiting'), findsOneWidget);
    },
  );

  testWidgets(
    'a card can be dragged straight into another column, without a long '
    'press first',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final boards = MemoryBoardStore();
      final card = boards
          .load('preview')
          .add('Drag me', column: BoardColumn.todo);
      final session = QuestSession(
        chat: ChatController(role: _dev, isPreview: true),
        roles: const [_dev, _legal],
        locator: FakeLocator(),
        starter: FakeStarter((_, _) => FakeProcess()).start,
        boardStore: boards,
        manager: const BoardManager(name: 'Merlin Merge', short: 'Merlin'),
      );
      await tester.pumpWidget(QuestTableApp(session: session));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Choose staff'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Merlin Merge | Branch Master | Quest Table').last,
      );
      await tester.pumpAndSettle();
      expect(card.column, BoardColumn.todo);

      // A plain click-and-drag, with no pause to wait out a long press:
      // from "To do" across into "In progress".
      await tester.drag(find.text('Drag me'), const Offset(270, 0));
      await tester.pumpAndSettle();

      expect(card.column, BoardColumn.inProgress);
    },
  );

  testWidgets(
    "Merlin's note starts an unassigned card with whichever button is tapped",
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final boards = MemoryBoardStore();
      final card = boards.load('preview').add('Fix login redirect');
      final session = QuestSession(
        chat: ChatController(role: _dev, isPreview: true),
        roles: const [_dev, _legal],
        locator: FakeLocator(),
        starter: FakeStarter((_, _) => FakeProcess()).start,
        boardStore: boards,
        manager: const BoardManager(name: 'Merlin Merge', short: 'Merlin'),
      );
      await tester.pumpWidget(QuestTableApp(session: session));
      await tester.pumpAndSettle();

      // Codex is the active agent, but tapping Clyde's button still gives
      // the card to Claude, not whoever happens to be picked.
      await tester.tap(find.text('Start with Clyde'));
      await tester.pumpAndSettle();
      expect(card.agent, AgentTool.claude);
    },
  );

  testWidgets('without a project: the start card, and Merlin asks for one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = QuestSession(
      chat: ChatController(role: _dev),
      roles: const [_dev, _legal],
      locator: FakeLocator(),
      starter: FakeStarter((_, _) => FakeProcess()).start,
      boardStore: MemoryBoardStore(),
      manager: const BoardManager(name: 'Merlin Merge', short: 'Merlin'),
    );
    await tester.pumpWidget(QuestTableApp(session: session));
    await tester.pumpAndSettle();

    expect(find.text('No project yet'), findsOneWidget);
    expect(find.text('Choose a folder to work in'), findsOneWidget);
    // The little wizard stands on the card (he only walks outside tests).
    expect(find.bySemanticsLabel('Little wizard'), findsOneWidget);

    session.selectManager();
    await tester.pumpAndSettle();
    expect(session.managerSelected, isTrue);
    expect(
      find.textContaining('Open a project folder to see it').hitTestable(),
      findsOneWidget,
    );
  });
}
