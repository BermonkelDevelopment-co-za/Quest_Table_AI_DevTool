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

String _yaml(String file) => File('config/roles/$file').readAsStringSync();

final _developer = RoleConfig.parse(
  common: _yaml('_common.yaml'),
  role: _yaml('developer.yaml'),
);

// The fixtures are Claude's stream format, so this QA plays on Claude only;
// on_pass / on_fail as in qa.yaml.
const _qa = RoleConfig(
  name: 'QA Engineer',
  order: [AgentTool.claude],
  sharedInstructions: '',
  responsibilities: 'Test it.',
  tuning: {},
  personas: {AgentTool.claude: Persona(name: 'Clueso')},
  onFail: 'Developer',
);

const _writeLine =
    '{"type":"assistant","message":{"role":"assistant","content":['
    '{"type":"tool_use","id":"toolu_w1","name":"Write",'
    '"input":{"file_path":"lib/button.dart","content":"x"}}]}}';

/// The Claude fixture with one file edit, ending with [reply].
FakeProcess _claude(String reply) {
  final lines = File('test/fixtures/claude_success.jsonl').readAsLinesSync();
  return FakeProcess(
    stdoutLines: [
      for (final (i, line) in lines.indexed) ...[
        if (i == lines.length - 1) _writeLine,
        line
            .replaceFirst('"text":"hi"', '"text":"$reply"')
            .replaceFirst('"result":"hi"', '"result":"$reply"'),
      ],
    ],
  );
}

void main() {
  test('roles read on_pass / on_fail; finish means none', () {
    expect(_developer.onPass, 'QA Engineer');
    expect(_developer.onFail, 'Developer');
    final qa = RoleConfig.parse(
      common: _yaml('_common.yaml'),
      role: _yaml('qa.yaml'),
    );
    expect(qa.onPass, isNull);
    expect(qa.onFail, 'Developer');
  });

  group('QA check on a board card', () {
    late List<String> runs;
    late QuestSession session;

    /// [qaReplies] are QA's answers in order; the Developer always says DONE.
    void setUpSession(List<String> qaReplies, {bool qaCheck = true}) {
      runs = [];
      var qaRun = 0;
      final starter = FakeStarter((exe, args) {
        if (args.contains('/usage')) {
          return FakeProcess.fixture('claude_usage_report.jsonl');
        }
        final isQa = args.any((a) => a.contains('Your role: QA Engineer'));
        runs.add(isQa ? 'qa' : 'dev');
        return _claude(isQa ? qaReplies[qaRun++] : 'Built.\\nSTATUS: DONE');
      });
      session =
          QuestSession(
              chat: ChatController(role: _developer),
              roles: [_developer, _qa],
              locator: FakeLocator(),
              starter: starter.start,
              branchReader: (dir) async => 'main',
              store: MemoryQuestStore(),
              boardStore: MemoryBoardStore(),
              checkRunner: (command, dir) async => CheckResult(
                command: command,
                exitCode: 0,
                output: '',
                duration: Duration.zero,
              ),
            )
            ..autoHandover = false
            ..openProject(r'C:\flutterapps\demo');
      session.board!.setQaCheck(qaCheck);
    }

    test('off: only the Developer runs', () async {
      setUpSession([], qaCheck: false);
      final card = session.board!.add('Add a button');
      await session.startCard(card, AgentTool.claude);
      expect(runs, ['dev']);
      expect(card.column, BoardColumn.done);
    });

    test('QA passes: Developer, then QA, card Done', () async {
      setUpSession(['Looks good.\\nSTATUS: DONE']);
      final card = session.board!.add('Add a button');
      await session.startCard(card, AgentTool.claude);
      expect(runs, ['dev', 'qa']);
      expect(card.column, BoardColumn.done);
    });

    test('QA finds a problem: back to the Developer with the report, '
        'then QA retests', () async {
      setUpSession([
        'Button crashes on tap.\\nSTATUS: NEEDS_FIX',
        'Fixed now.\\nSTATUS: DONE',
      ]);
      final card = session.board!.add('Add a button');
      await session.startCard(card, AgentTool.claude);
      expect(runs, ['dev', 'qa', 'dev', 'qa']);
      final fixPrompt = session.chat.items.whereType<UserPrompt>().toList()[2];
      expect(fixPrompt.text, contains('Button crashes on tap.'));
      expect(card.column, BoardColumn.done);
      expect(session.role.name, 'QA Engineer');
    });

    test(
      'QA keeps failing: stops after maxChainRuns, card Needs fix',
      () async {
        setUpSession(List.filled(3, 'Still broken.\\nSTATUS: NEEDS_FIX'));
        final card = session.board!.add('Add a button');
        await session.startCard(card, AgentTool.claude);
        expect(runs.length, 1 + QuestSession.maxChainRuns);
        expect(runs.last, 'qa');
        expect(card.column, BoardColumn.todo);
        expect(card.badge, 'Needs fix');
      },
    );
  });

  test('the QA check switch is saved with the board', () {
    final board = Board()..setQaCheck(true);
    expect(Board.fromJson(board.toJson()).qaCheck, isTrue);
  });
}
