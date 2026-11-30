import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/roundtable/round_table.dart';
import 'package:quest_table/roundtable/round_table_screen.dart';
import 'package:quest_table/theme/app_theme.dart';

import '../support/fake_process.dart';

final _config = RoundTableConfig.parse(
  File('config/roundtable.yaml').readAsStringSync(),
);

List<String> _claude(String text, {String session = 'c1'}) => [
  jsonEncode({'type': 'system', 'subtype': 'init', 'session_id': session}),
  jsonEncode({
    'type': 'result',
    'subtype': 'success',
    'is_error': false,
    'result': text,
    'session_id': session,
    'usage': <String, Object>{},
  }),
];

List<String> _codex(String text, {String thread = 'x1'}) => [
  jsonEncode({'type': 'thread.started', 'thread_id': thread}),
  jsonEncode({
    'type': 'item.completed',
    'item': {'type': 'agent_message', 'text': text},
  }),
  jsonEncode({'type': 'turn.completed', 'usage': <String, Object>{}}),
];

/// Answers each start with the next reply for that tool.
FakeStarter _starter({
  required List<String> clyde,
  required List<String> codey,
  bool codeyHangs = false,
}) {
  var c = 0, x = 0;
  return FakeStarter((exe, _) {
    if (exe == 'claude.exe') {
      return FakeProcess(stdoutLines: _claude(clyde[c++]));
    }
    if (codeyHangs) return FakeProcess(runUntilKilled: true);
    return FakeProcess(stdoutLines: _codex(codey[x++]));
  });
}

RoundTable _table(FakeStarter starter, {RoundTableConfig? config}) =>
    RoundTable(
      config: config ?? _config,
      workingDirectory: 'C:\\proj',
      locator: FakeLocator(),
      starter: starter.start,
    );

/// The prompt a start got: Claude's after -p, Codex's is the last argument.
String _prompt(StartedProcess p) => p.executable == 'claude.exe'
    ? p.arguments[p.arguments.indexOf('-p') + 1]
    : p.arguments.last;

void main() {
  test('the config file names the seats and stances', () {
    expect(_config.seats[AgentTool.claude]!.name, 'Clyde');
    expect(_config.seats[AgentTool.codex]!.stance, 'challenger');
    expect(_config.stances['proposer'], isNotEmpty);
    expect(_config.timeout, const Duration(seconds: 90));
  });

  test('a round is blind first, then one rebuttal each, in order', () async {
    final starter = _starter(
      clyde: ['Clyde plan', 'Clyde rebuts'],
      codey: ['Codey risk', 'Codey rebuts'],
    );
    final table = _table(starter);
    await table.say('Should we add dark mode?');

    final agentTurns = table.turns.where((t) => t.tool != null).toList();
    expect(
      [for (final t in agentTurns) t.text],
      ['Clyde plan', 'Codey risk', 'Clyde rebuts', 'Codey rebuts'],
    );
    expect(
      [for (final t in agentTurns) t.phase],
      [
        TurnPhase.blind,
        TurnPhase.blind,
        TurnPhase.rebuttal,
        TurnPhase.rebuttal,
      ],
    );

    final prompts = [for (final p in starter.started) _prompt(p)];
    // Blind: neither sees the other's answer.
    expect(prompts[0], isNot(contains('Codey risk')));
    expect(prompts[1], isNot(contains('Clyde plan')));
    expect(prompts[0], contains('User: Should we add dark mode?'));
    // Rebuttal: each sees the other's answer, resumed in its own session.
    final clydeRebuttal = starter.started[2];
    expect(_prompt(clydeRebuttal), contains('Codey: Codey risk'));
    expect(_prompt(clydeRebuttal), isNot(contains('Clyde plan')));
    expect(clydeRebuttal.arguments, containsAllInOrder(['--resume', 'c1']));
    expect(starter.started[3].arguments, containsAllInOrder(['resume']));
    expect(_prompt(starter.started[3]), contains('Clyde: Clyde plan'));
    expect(table.busy, isFalse);
    expect(table.thinking, isEmpty);
  });

  test('every run is read-only and low effort', () async {
    final starter = _starter(clyde: ['a', 'b'], codey: ['c', 'd']);
    await _table(starter).say('topic');
    final claude = starter.started.firstWhere(
      (p) => p.executable == 'claude.exe',
    );
    expect(
      claude.arguments,
      containsAllInOrder(['--allowedTools', 'Read,Glob,Grep']),
    );
    expect(
      claude.arguments,
      containsAllInOrder(['--permission-mode', 'default']),
    );
    expect(claude.arguments, containsAllInOrder(['--effort', 'low']));
    expect(claude.arguments, isNot(contains('acceptEdits')));
    final codex = starter.started.firstWhere(
      (p) => p.executable == 'codex.exe',
    );
    expect(codex.arguments, contains('sandbox_mode="read-only"'));
    expect(codex.arguments, contains('model_reasoning_effort="low"'));
    expect(_prompt(codex), startsWith('You are Codey'));
    for (final p in starter.started) {
      expect(_prompt(p), isNot(contains('STATUS: DONE')));
    }
  });

  test('round two: Codey goes first and the stances swap', () async {
    final starter = _starter(
      clyde: ['1', '2', '3', '4'],
      codey: ['5', '6', '7', '8'],
    );
    final table = _table(starter);
    await table.say('first topic');
    expect(table.stanceOf(AgentTool.claude), 'proposer');
    await table.say('go deeper');
    expect(table.round, 2);
    expect(table.firstSpeaker, AgentTool.codex);
    expect(table.stanceOf(AgentTool.claude), 'challenger');
    expect(table.stanceOf(AgentTool.codex), 'proposer');
    final round2 = table.turns
        .where((t) => t.round == 2 && t.tool != null)
        .toList();
    expect(round2.first.tool, AgentTool.codex);
  });

  test('a locked stance setting keeps Clyde the proposer', () async {
    final locked = RoundTableConfig(
      seats: _config.seats,
      stances: _config.stances,
      swapStances: false,
    );
    final table = _table(
      _starter(clyde: ['1', '2', '3', '4'], codey: ['5', '6', '7', '8']),
      config: locked,
    );
    await table.say('one');
    await table.say('two');
    expect(table.stanceOf(AgentTool.claude), 'proposer');
  });

  test(
    'direct address: only the named agent answers, a PASS stays silent',
    () async {
      final starter = _starter(clyde: ['PASS.'], codey: ['It will be fast.']);
      final table = _table(starter);
      await table.say('Codey, what about performance?');
      final agentTurns = table.turns.where((t) => t.tool != null).toList();
      expect(agentTurns, hasLength(1));
      expect(agentTurns.single.tool, AgentTool.codex);
      expect(agentTurns.single.phase, TurnPhase.direct);
      expect(starter.started, hasLength(2)); // Clyde was asked, but passed
    },
  );

  test('direct address: the other agent may disagree in one line', () async {
    final starter = _starter(
      clyde: ['I disagree: it is slow.'],
      codey: ['Fast.'],
    );
    final table = _table(starter);
    await table.say('codey: performance?');
    final agentTurns = table.turns.where((t) => t.tool != null).toList();
    expect(
      [for (final t in agentTurns) t.text],
      ['Fast.', 'I disagree: it is slow.'],
    );
  });

  test('an agent that takes too long is skipped, with no rebuttal', () async {
    final quick = RoundTableConfig(
      seats: _config.seats,
      stances: _config.stances,
      timeout: const Duration(milliseconds: 50),
    );
    final starter = _starter(clyde: ['answer'], codey: [], codeyHangs: true);
    final table = _table(starter, config: quick);
    await table.say('topic');
    expect(starter.started, hasLength(2));
    expect(
      table.turns.map((t) => t.text),
      contains(contains('Codey took longer than')),
    );
    expect(table.turns.where((t) => t.tool != null), hasLength(1));
  });

  test('"end meeting" ends it; later messages are ignored', () async {
    final starter = _starter(clyde: [], codey: []);
    final table = _table(starter);
    await table.say('End meeting.');
    expect(table.ended, isTrue);
    expect(table.turns.last.text, contains('ends the meeting'));
    await table.say('one more thing');
    expect(starter.started, isEmpty);
  });

  test('a missing tool is reported by the moderator', () async {
    final table = RoundTable(
      config: _config,
      workingDirectory: 'C:\\proj',
      locator: FakeLocator(hasCodex: false),
      starter: _starter(clyde: ['only me'], codey: []).start,
    );
    await table.say('topic');
    expect(
      table.turns.map((t) => t.text),
      contains(contains("Codey isn't here")),
    );
  });

  testWidgets('the screen shows the seats and a full round', (tester) async {
    final table = _table(
      _starter(
        clyde: ['Clyde plan', 'Clyde rebuts'],
        codey: ['Codey risk', 'Codey rebuts'],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildQuestTheme(Brightness.light),
        home: RoundTableScreen(table: table, projectName: 'demo'),
      ),
    );
    expect(find.text('Merlin'), findsWidgets);
    expect(find.text('proposer'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Dark mode?');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    for (var i = 0; i < 20 && table.busy; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pump();
    expect(find.text('Codey rebuts'), findsOneWidget);
    expect(find.text('Round 1'), findsOneWidget);
  });
}
