import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/board/board.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/checks.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/history/quest_store.dart';
import 'package:quest_table/roles/role_config.dart';

import '../support/fake_process.dart';

final _developer = RoleConfig.parse(
  common: File('config/roles/_common.yaml').readAsStringSync(),
  role: File('config/roles/developer.yaml').readAsStringSync(),
);

/// One file edit, as Claude Code streams it.
const _writeLine =
    '{"type":"assistant","message":{"role":"assistant","content":['
    '{"type":"tool_use","id":"toolu_w1","name":"Write",'
    '"input":{"file_path":"lib/button.dart","content":"x"}}]}}';

/// The Claude fixture, ending with STATUS: DONE; [edits] adds a file edit.
FakeProcess _claudeDone({bool edits = true}) {
  final lines = File('test/fixtures/claude_success.jsonl').readAsLinesSync();
  return FakeProcess(
    stdoutLines: [
      for (final (i, line) in lines.indexed) ...[
        if (edits && i == lines.length - 1) _writeLine,
        line.replaceFirst('"result":"hi"', '"result":"Done.\\nSTATUS: DONE"'),
      ],
    ],
  );
}

CheckResult _result(String command, int exitCode) => CheckResult(
  command: command,
  exitCode: exitCode,
  output: exitCode == 0 ? '' : 'test/a_test.dart: Expected 1, got 2',
  duration: const Duration(seconds: 3),
);

void main() {
  test('manual handover verifies the next agent DONE result', () async {
    final dir = Directory.systemTemp.createTempSync('qt_manual_checks_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final ran = <String>[];
    final starter = FakeStarter((exe, args) {
      if (args.contains('/usage')) {
        return FakeProcess.fixture('claude_usage_report.jsonl');
      }
      if (exe == 'claude.exe') return _claudeDone(edits: false);
      return FakeProcess(
        stdoutLines: [
          '{"type":"item.completed","item":{"type":"agent_message","text":"STATUS: DONE"}}',
          '{"type":"turn.completed","usage":{}}',
        ],
      );
    });
    final session =
        QuestSession(
            chat: ChatController(role: _developer),
            locator: FakeLocator(),
            starter: starter.start,
            branchReader: (_) async => 'main',
            checkRunner: (command, _) async {
              ran.add(command);
              return _result(command, 0);
            },
          )
          ..autoHandover = false
          ..openProject(dir.path)
          ..chat.selectAgent(AgentTool.claude);
    addTearDown(session.dispose);
    await session.send('Continue this task');
    expect(ran, isEmpty);
    await session.handOver();
    expect(ran, ['flutter analyze', 'flutter test']);
  });

  test('Stop during checks prevents retries and further checks', () async {
    final checking = Completer<void>();
    final result = Completer<CheckResult>();
    final ran = <String>[];
    final starter = FakeStarter(
      (_, args) => args.contains('/usage')
          ? FakeProcess.fixture('claude_usage_report.jsonl')
          : _claudeDone(),
    );
    final session =
        QuestSession(
            chat: ChatController(role: _developer),
            locator: FakeLocator(),
            starter: starter.start,
            branchReader: (_) async => 'main',
            checkRunner: (command, _) {
              ran.add(command);
              checking.complete();
              return result.future;
            },
          )
          ..autoHandover = false
          ..openProject(r'C:\demo')
          ..chat.selectAgent(AgentTool.claude);
    addTearDown(session.dispose);
    final sending = session.send('Change a file');
    await checking.future;
    session.stop();
    result.complete(_result('flutter analyze', 1));
    await sending;
    expect(ran, ['flutter analyze']);
    expect(
      starter.started.where((p) => !p.arguments.contains('/usage')),
      hasLength(1),
    );
    expect(session.isBusy, isFalse);
  });

  test('the Developer role reads its checks and retries', () {
    expect(_developer.checks, ['flutter analyze', 'flutter test']);
    expect(_developer.maxRetries, 2);
  });

  group('after STATUS: DONE', () {
    late FakeStarter starter;
    late List<String> ran;
    late QuestSession session;

    void setUpSession(
      int Function(String command, int call) exitCodeFor, {
      bool edits = true,
    }) {
      starter = FakeStarter(
        (exe, args) => args.contains('/usage')
            ? FakeProcess.fixture('claude_usage_report.jsonl')
            : _claudeDone(edits: edits),
      );
      ran = [];
      session =
          QuestSession(
              chat: ChatController(role: _developer),
              roles: [_developer],
              locator: FakeLocator(),
              starter: starter.start,
              branchReader: (dir) async => 'main',
              store: MemoryQuestStore(),
              boardStore: MemoryBoardStore(),
              checkRunner: (command, dir) async {
                ran.add(command);
                return _result(command, exitCodeFor(command, ran.length));
              },
            )
            ..autoHandover = false
            ..openProject(r'C:\flutterapps\demo')
            ..chat.selectAgent(AgentTool.claude);
    }

    int agentRuns() =>
        starter.started.where((p) => !p.arguments.contains('/usage')).length;

    List<String> notes() => [
      for (final item in session.chat.items)
        if (item is SystemNote) item.text,
    ];

    test('a plain answer that changed no files runs no checks', () async {
      setUpSession((_, _) => 1, edits: false);
      await session.send('whats 6 + 6');
      expect(agentRuns(), 1);
      expect(ran, isEmpty);
    });

    test('all checks pass: one run, both checks noted', () async {
      setUpSession((_, _) => 0);
      await session.send('Add a button');
      expect(agentRuns(), 1);
      expect(ran, ['flutter analyze', 'flutter test']);
      expect(notes(), contains(startsWith('✓ `flutter test` passed')));
    });

    test('a failing check goes back to the agent with its output', () async {
      // flutter test fails the first time only.
      setUpSession(
        (command, call) => command == 'flutter test' && call == 2 ? 1 : 0,
      );
      await session.send('Add a button');

      expect(agentRuns(), 2);
      final retry = starter.started
          .lastWhere((p) => !p.arguments.contains('/usage'))
          .arguments;
      expect(
        retry.any((a) => a.contains('Expected 1, got 2')),
        isTrue,
        reason: 'the retry prompt carries the failing output',
      );
      expect(notes(), contains(startsWith('✗ `flutter test` failed (exit 1')));
      expect(notes(), contains(startsWith('Retry 1 of 2')));
      expect(ran, [
        'flutter analyze',
        'flutter test',
        'flutter analyze',
        'flutter test',
      ]);
    });

    test(
      'still failing after max_retries: not done, card back to To do',
      () async {
        setUpSession((command, _) => command == 'flutter test' ? 1 : 0);
        final card = session.board!.add('Add a button');
        await session.startCard(card, AgentTool.claude);

        expect(agentRuns(), 1 + _developer.maxRetries);
        expect(notes(), contains(contains("so this quest isn't done")));
        expect(card.column, BoardColumn.todo);
        expect(card.badge, 'Needs fix');
        expect(session.isBusy, isFalse);
      },
    );
  });

  group('runCheck (real processes)', () {
    test('a passing command', () async {
      final result = await runCheck('dart --version', Directory.current.path);
      expect(result.passed, isTrue, reason: result.output);
      expect(result.output, contains('Dart SDK'));
    });

    test('a missing command fails instead of throwing', () async {
      final result = await runCheck(
        'no_such_tool_qt --x',
        Directory.current.path,
      );
      expect(result.passed, isFalse);
    });
  });
}
