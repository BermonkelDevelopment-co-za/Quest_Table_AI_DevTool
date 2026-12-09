import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/roundtable/round_table.dart';
import 'package:quest_table/roundtable/round_table_mic.dart';
import 'package:quest_table/roundtable/round_table_screen.dart';
import 'package:quest_table/roundtable/round_table_voice.dart';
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

/// The real config with Merlin's plain default lines, so tests can match
/// his wording (the yaml's wizard lines are picked at random).
final _plain = RoundTableConfig(
  seats: _config.seats,
  stances: _config.stances,
  spokenWords: _config.spokenWords,
  moderatorVoice: _config.moderatorVoice,
  disagreeOpeners: _config.disagreeOpeners,
);

RoundTable _table(FakeStarter starter, {RoundTableConfig? config}) =>
    RoundTable(
      config: config ?? _plain,
      workingDirectory: 'C:\\proj',
      locator: FakeLocator(),
      starter: starter.start,
    );

/// The prompt a start got: Claude's after -p, Codex's is the last argument.
String _prompt(StartedProcess p) => p.executable == 'claude.exe'
    ? p.arguments[p.arguments.indexOf('-p') + 1]
    : p.arguments.last;

void main() {
  test('ending while agents start also stops the late processes', () async {
    final starting = Completer<Process>();
    final process = FakeProcess(runUntilKilled: true);
    final table = RoundTable(
      config: _plain,
      workingDirectory: r'C:\proj',
      locator: FakeLocator(),
      starter: (exe, args, {workingDirectory, environment}) => starting.future,
    );
    addTearDown(table.dispose);
    // Direct address starts just one agent; ending prevents the follow-up.
    final speaking = table.say('Codey, review this');
    table.end();
    starting.complete(process);
    await speaking;
    expect(process.killed, isTrue);
    expect(table.thinking, isEmpty);
  });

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
      config: _plain,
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
    final speech = FakeSpeech();
    final table = _table(
      _starter(
        clyde: ['Clyde plan', 'Clyde rebuts'],
        codey: ['Codey risk', 'Codey rebuts'],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildQuestTheme(Brightness.light),
        home: RoundTableScreen(
          table: table,
          projectName: 'demo',
          speech: speech,
          recorder: FakeMic(),
          transcriber: FakeTranscriber(),
        ),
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
    // Read out loud in transcript order; the user's own turn is not.
    expect(speech.said.map((s) => s.$1), contains('Codey rebuts'));
    expect(speech.said.map((s) => s.$1), isNot(contains('Dark mode?')));
  });

  testWidgets('Esc skips the speaker even with the message box locked', (
    tester,
  ) async {
    final speech = FakeSpeech(manual: true);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildQuestTheme(Brightness.light),
        home: RoundTableScreen(
          table: _table(_starter(clyde: [], codey: [])),
          speech: speech,
          recorder: FakeMic(),
          transcriber: FakeTranscriber(),
        ),
      ),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(speech.stops, 1);
    await tester.pumpWidget(const SizedBox()); // disposes the screen
  });

  group('spoken short version', () {
    test('the SAY line is spoken and left out of the transcript', () {
      final reply = splitSpoken(
        'Use SQLite first.\nIt is fast and offline.\n\nSAY: Start local.',
      );
      expect(reply.text, 'Use SQLite first.\nIt is fast and offline.');
      expect(reply.spoken, 'Start local.');
      expect(splitSpoken('Long.\n**SAY:** Short.**').spoken, 'Short.');
    });

    test('without a SAY line the first two sentences are spoken', () {
      final reply = splitSpoken('One. Two! Three? Four.');
      expect(reply.text, 'One. Two! Three? Four.');
      expect(reply.spoken, 'One. Two!');
    });

    test(
      'agents are asked for a SAY line, a turn keeps both versions',
      () async {
        final starter = _starter(
          clyde: ['Full plan.\nSAY: Short plan.', 'b'],
          codey: ['c', 'd'],
        );
        final table = _table(starter);
        await table.say('topic');
        expect(_prompt(starter.started.first), contains('"SAY:"'));
        final clyde = table.turns.firstWhere((t) => t.tool == AgentTool.claude);
        expect(clyde.text, 'Full plan.');
        expect(clyde.spoken, 'Short plan.');
      },
    );

    test('the one-line disagreement has no SAY line', () async {
      final starter = _starter(clyde: ['PASS'], codey: ['Fast.']);
      await _table(starter).say('Codey, speed?');
      expect(_prompt(starter.started[1]), isNot(contains('"SAY:"')));
    });
  });

  test('SSML escapes the text and sets voice, rate and pitch', () {
    final ssml = ssmlFor(
      'Tom & <Jerry>',
      const VoiceStyle(voice: 'Microsoft Zira Desktop', rate: '+10%'),
    );
    expect(ssml, contains('<voice name="Microsoft Zira Desktop">'));
    expect(ssml, contains('<prosody rate="+10%">'));
    expect(ssml, contains('Tom &amp; &lt;Jerry&gt;'));
    expect(ssml, isNot(contains('pitch=')));
  });

  test('the config gives each seat a Piper voice', () {
    expect(_config.seats[AgentTool.claude]!.voice.piper, 'en_US-john-medium');
    expect(_config.moderatorVoice.lengthScale, 1.15);
  });

  test('without Piper installed, lines go to the fallback voice', () async {
    final fallback = FakeSpeech();
    final speech = PiperSpeech(root: '/no/such/folder', fallback: fallback);
    speech.prepare('hi', _config.moderatorVoice);
    await speech.speak('hello', _config.moderatorVoice);
    expect(fallback.said.single.$1, 'hello');
    speech.stop();
    expect(fallback.stops, 1);
  });

  test('upcoming lines are prepared while one is playing', () async {
    final speech = FakeSpeech(manual: true);
    final table = _table(_starter(clyde: ['a', 'b'], codey: ['c', 'd']));
    final voices = RoundTableVoices(table: table, speech: speech);
    addTearDown(voices.dispose);
    final done = table.say('topic');
    await pumpEventQueue();
    // The welcome is still playing; the round's lines are already rendering.
    expect(voices.speaking?.text, startsWith('Welcome'));
    expect(speech.prepared, containsAll(['a', 'c', 'b', 'd']));
    speech.manual = false;
    voices.skip();
    await done;
  });

  test('the config gives each seat and Merlin a voice', () {
    expect(_config.seats[AgentTool.codex]!.voice.voice, contains('Zira'));
    expect(_config.moderatorVoice.pitch, 'x-low');
    expect(_config.spokenWords, 40);
  });

  group('mic', () {
    test("Whisper's markers and line breaks are removed", () {
      expect(
        cleanTranscript(
          ' [BLANK_AUDIO]\n Codey? What about\n speed? (music)\n',
        ),
        'Codey? What about speed?',
      );
      expect(cleanTranscript('[BLANK_AUDIO]\n'), '');
    });

    test('"And meeting." (Whisper hearing "end meeting") ends it', () async {
      final table = _table(_starter(clyde: [], codey: []));
      await table.say('And meeting.');
      expect(table.ended, isTrue);
    });

    test(
      'click to talk, click again: the words are sent, audio deleted',
      () async {
        final recorder = FakeMic();
        final said = <String>[];
        var started = 0;
        final mic = RoundTableMic(
          recorder: recorder,
          transcriber: FakeTranscriber(text: 'Codey, speed?'),
          onText: said.add,
          onStart: () => started++,
        );
        addTearDown(mic.dispose);
        await mic.toggle();
        expect(mic.state, MicState.recording);
        expect(started, 1); // the voices stop (barge-in)
        final path = recorder.path!;
        expect(File(path).existsSync(), isTrue);
        await mic.toggle();
        expect(mic.state, MicState.idle);
        expect(said, ['Codey, speed?']);
        expect(mic.error, isNull);
        expect(File(path).existsSync(), isFalse);
        expect(Directory(File(path).parent.path).existsSync(), isFalse);
      },
    );

    test(
      'no mic permission: says where to allow it, nothing recorded',
      () async {
        final recorder = FakeMic(allowed: false);
        final mic = RoundTableMic(
          recorder: recorder,
          transcriber: FakeTranscriber(),
          onText: (_) => fail('nothing was said'),
        );
        addTearDown(mic.dispose);
        await mic.toggle();
        expect(mic.state, MicState.idle);
        expect(mic.error, contains('Privacy & security > Microphone'));
        expect(recorder.path, isNull);
      },
    );

    test('silence or a failed transcription is reported, not sent', () async {
      for (final transcriber in [
        FakeTranscriber(text: ''),
        FakeTranscriber(error: 'model missing'),
      ]) {
        final mic = RoundTableMic(
          recorder: FakeMic(),
          transcriber: transcriber,
          onText: (_) => fail('nothing should be sent'),
        );
        await mic.toggle();
        await mic.toggle();
        expect(mic.state, MicState.idle);
        expect(mic.error, isNotNull);
        mic.dispose();
      }
    });

    testWidgets('the mic button sends what was said as a turn', (tester) async {
      final table = _table(_starter(clyde: ['a', 'b'], codey: ['c', 'd']));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildQuestTheme(Brightness.light),
          home: RoundTableScreen(
            table: table,
            speech: FakeSpeech(manual: true),
            recorder: FakeMic(),
            transcriber: FakeTranscriber(text: 'Should we add dark mode?'),
          ),
        ),
      );
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Talk (click again when done)'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(find.byIcon(Icons.stop_circle), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Done talking'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      for (var i = 0; i < 20 && table.busy; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      await tester.pump();
      expect(
        table.turns.map((t) => t.text),
        contains('Should we add dark mode?'),
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('without Whisper the mic is off and says how to install', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildQuestTheme(Brightness.light),
          home: RoundTableScreen(
            table: _table(_starter(clyde: [], codey: [])),
            speech: FakeSpeech(manual: true),
            recorder: FakeMic(),
            transcriber: FakeTranscriber(available: false),
          ),
        ),
      );
      final button = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.mic_none),
          matching: find.byType(IconButton),
        ),
      );
      expect(button.onPressed, isNull);
      expect(button.tooltip, contains('install_whisper.ps1'));
      await tester.pumpWidget(const SizedBox());
    });
  });

  group("Merlin's wizard lines", () {
    test('the yaml has two variants for each of his eight lines', () {
      expect(
        _config.moderatorLines.keys,
        unorderedEquals(RoundTableConfig.defaultModeratorLines.keys),
      );
      for (final variants in _config.moderatorLines.values) {
        expect(variants, hasLength(2));
      }
    });

    test('a random variant, with every placeholder filled in', () async {
      final table = RoundTable(
        config: _config,
        workingDirectory: r'C:\proj',
        locator: FakeLocator(hasCodex: false),
        starter: _starter(clyde: ['only me', 'x'], codey: []).start,
        random: Random(3),
      );
      await table.say('topic');
      table.end();
      final merlin = [
        for (final t in table.turns)
          if (t.phase == TurnPhase.moderator) t.text,
      ];
      // welcome, round start, Codex missing, another round, end
      expect(merlin, hasLength(5));
      for (final text in merlin) {
        expect(text, isNot(contains('{')), reason: text);
      }
      expect(
        _config.moderatorLines['welcome'],
        contains(isNot(contains('Clyde'))),
      );
      expect(merlin[0], contains('Clyde'));
      expect(merlin[1], contains('Clyde'));
      expect(merlin[1], contains('proposer'));
      expect(merlin[2], contains('Codex'));
      expect(merlin[4], contains('1 round'));
      expect(merlin[4], isNot(contains('1 rounds')));
      expect(
        _config.moderatorLines['end']!.any(
          (l) =>
              merlin[4] ==
              l.replaceAll('{n}', '1').replaceAll('{rounds}', 'round'),
        ),
        isTrue,
      );
    });

    test('braces in an error message are left alone', () {
      final table = _table(_starter(clyde: [], codey: []));
      expect(
        table.line('failed', {'name': 'Clyde', 'error': 'bad {json}'}),
        "Clyde couldn't answer: bad {json}",
      );
    });

    test('one line on its own works as well as a list', () {
      final config = RoundTableConfig.parse('''
moderator:
  lines:
    welcome: "Hail, {claude} and {codex}!"
''');
      expect(config.moderatorLines['welcome'], ['Hail, {claude} and {codex}!']);
      expect(config.moderatorLines['end'], isNull);
    });
  });

  group('disagree openers', () {
    test('both agents are told it is friendly banter', () async {
      final starter = _starter(clyde: ['a', 'b'], codey: ['c', 'd']);
      await _table(starter).say('topic');
      final claude = starter.started.first.arguments;
      final preamble = claude[claude.indexOf('--append-system-prompt') + 1];
      expect(preamble, contains('friendly office banter'));
      expect(preamble, contains('no offence is meant'));
      final codex = starter.started.firstWhere(
        (p) => p.executable == 'codex.exe',
      );
      expect(_prompt(codex), contains('friendly office banter'));
    });

    test('the config has the six openers, written out', () {
      expect(_config.disagreeOpeners, hasLength(6));
      expect(_config.disagreeOpeners.join(), isNot(contains('*')));
    });

    test('a [DISAGREE] rebuttal is spoken with an opener first', () async {
      final starter = _starter(
        clyde: ['Plan.\nSAY: plan', 'Nope.\nSAY: [DISAGREE] Weekly is better.'],
        codey: ['Risk.\nSAY: risk', 'Fair.\nSAY: I agree with Clyde.'],
      );
      final table = _table(starter);
      await table.say('topic');
      expect(_prompt(starter.started[2]), contains('[DISAGREE]'));
      final rebuttals = table.turns
          .where((t) => t.phase == TurnPhase.rebuttal)
          .toList();
      final clyde = rebuttals.first;
      final opener = _config.disagreeOpeners.firstWhere(
        (o) => clyde.spoken!.startsWith(o),
      );
      expect(clyde.spoken, '$opener Weekly is better.');
      expect(clyde.text, 'Nope.');
      // Agreeing: no opener.
      expect(rebuttals.last.spoken, 'I agree with Clyde.');
      // Blind answers never get one: they haven't heard each other yet.
      final blind = table.turns.where((t) => t.phase == TurnPhase.blind);
      expect(blind.map((t) => t.spoken), ['plan', 'risk']);
    });

    test(
      'the one-line disagreement after a direct question gets one',
      () async {
        final table = _table(
          _starter(clyde: ['It is slow.'], codey: ['Fast.\nSAY: fast']),
        );
        await table.say('Codey, speed?');
        final clyde = table.turns.lastWhere((t) => t.tool == AgentTool.claude);
        expect(clyde.text, 'It is slow.');
        expect(
          _config.disagreeOpeners.any((o) => clyde.spoken == '$o It is slow.'),
          isTrue,
        );
      },
    );

    test('never the same opener twice in a row', () async {
      final replies = [for (var i = 0; i < 20; i++) 'x\nSAY: [DISAGREE] $i'];
      final table = RoundTable(
        config: _config,
        workingDirectory: 'C:\\proj',
        locator: FakeLocator(),
        starter: _starter(clyde: replies, codey: replies).start,
        random: Random(1),
      );
      for (var i = 0; i < 5; i++) {
        await table.say('round $i');
      }
      final openers = [
        for (final t in table.turns)
          if (t.phase == TurnPhase.rebuttal)
            _config.disagreeOpeners.firstWhere((o) => t.spoken!.startsWith(o)),
      ];
      expect(openers, hasLength(10));
      for (var i = 1; i < openers.length; i++) {
        expect(openers[i], isNot(openers[i - 1]));
      }
      expect(openers.toSet().length, greaterThan(2));
    });
  });

  group('voices', () {
    test('one at a time, in transcript order, each in its own voice', () async {
      final speech = FakeSpeech();
      final table = _table(
        _starter(clyde: ['A.\nSAY: a', 'B'], codey: ['C.\nSAY: c', 'D']),
      );
      final voices = RoundTableVoices(table: table, speech: speech);
      addTearDown(voices.dispose);
      await table.say('topic');
      await pumpEventQueue();
      expect(speech.said.map((s) => s.$1).toList(), [
        startsWith('Welcome'),
        startsWith('Round 1'),
        'a',
        'c',
        'B',
        'D',
        startsWith('Another round'),
      ]);
      expect(speech.said[2].$2.voice, contains('David'));
      expect(speech.said[3].$2.voice, contains('Zira'));
      expect(speech.maxAtOnce, 1);
    });

    test('mute drops the queue; interrupt stops the current line', () async {
      final speech = FakeSpeech(manual: true);
      final table = _table(_starter(clyde: ['a', 'b'], codey: ['c', 'd']));
      final voices = RoundTableVoices(table: table, speech: speech);
      addTearDown(voices.dispose);
      expect(voices.speaking?.text, startsWith('Welcome'));
      voices.interrupt();
      await pumpEventQueue();
      expect(speech.stops, 1);
      expect(voices.speaking, isNull);

      voices.setMuted(true);
      speech.manual = false;
      await table.say('topic');
      await pumpEventQueue();
      expect(speech.said, hasLength(1)); // only the cut-off welcome
      voices.setMuted(false);
      expect(voices.muted, isFalse);
    });
  });
}

/// Records what would be said. [manual]: each line lasts until [stop].
class FakeSpeech extends Speech {
  FakeSpeech({this.manual = false});

  bool manual;
  final said = <(String, VoiceStyle)>[];
  int stops = 0;
  int maxAtOnce = 0;
  int _now = 0;
  Completer<void>? _current;

  @override
  Future<void> speak(String text, VoiceStyle style) async {
    said.add((text, style));
    _now++;
    if (_now > maxAtOnce) maxAtOnce = _now;
    if (manual) {
      _current = Completer<void>();
      await _current!.future;
    } else {
      await Future<void>.delayed(Duration.zero);
    }
    _now--;
  }

  final prepared = <String>[];

  @override
  void prepare(String text, VoiceStyle style) => prepared.add(text);

  @override
  void stop() {
    stops++;
    _current?.complete();
    _current = null;
  }
}

/// Writes a small placeholder file instead of recording.
class FakeMic implements MicRecorder {
  FakeMic({this.allowed = true});

  final bool allowed;
  String? path;

  @override
  Future<bool> hasPermission() async => allowed;

  @override
  Future<void> start(String path) async {
    this.path = path;
    File(path).writeAsBytesSync([0]);
  }

  @override
  Future<String?> stop() async => path;

  @override
  Future<void> dispose() async {}
}

class FakeTranscriber implements Transcriber {
  FakeTranscriber({this.text = 'hello', this.error, this.available = true});

  final String text;
  final String? error;
  @override
  final bool available;

  @override
  Future<String> transcribe(String wavPath) async {
    if (error case final message?) throw StateError(message);
    return text;
  }
}
