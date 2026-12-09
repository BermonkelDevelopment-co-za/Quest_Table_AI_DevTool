import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:yaml/yaml.dart';

import '../agents/agent_event.dart';
import '../agents/agent_run.dart';
import '../agents/agent_settings.dart';
import '../agents/tool_locator.dart';
import '../chat/chat_item.dart';

/// One agent's seat at the table (from config/roundtable.yaml).
class Seat {
  const Seat({
    required this.name,
    required this.stance,
    this.avatar,
    this.voice = const VoiceStyle(),
  });

  final String name;
  final VoiceStyle voice;

  /// The stance name, e.g. `proposer`; its text is in [RoundTableConfig.stances].
  final String stance;
  final String? avatar;
}

/// How a seat sounds: a Piper voice (used when it's installed) and a
/// Windows voice as the fallback, with SSML prosody `rate` and `pitch`
/// (e.g. `-15%`, `low`). Empty = the PC's default voice.
class VoiceStyle {
  const VoiceStyle({
    this.voice,
    this.rate,
    this.pitch,
    this.piper,
    this.lengthScale,
  });

  final String? voice;
  final String? rate;
  final String? pitch;

  /// A Piper voice id, e.g. `en_US-john-medium`.
  final String? piper;

  /// Piper's speed: above 1 is slower, below 1 quicker.
  final double? lengthScale;

  static VoiceStyle parse(Object? yaml) {
    final map = RoundTableConfig._map(yaml);
    String? read(String key) => map[key] == null ? null : '${map[key]}';
    return VoiceStyle(
      voice: read('voice'),
      rate: read('rate'),
      pitch: read('pitch'),
      piper: read('piper'),
      lengthScale: (map['length_scale'] as num?)?.toDouble(),
    );
  }
}

/// config/roundtable.yaml.
class RoundTableConfig {
  const RoundTableConfig({
    required this.seats,
    this.stances = const {},
    this.swapStances = true,
    this.effort = 'low',
    this.answerWords = 120,
    this.rebuttalWords = 80,
    this.timeout = const Duration(seconds: 90),
    this.spokenWords = 40,
    this.moderatorVoice = const VoiceStyle(),
    this.disagreeOpeners = const [],
    this.moderatorLines = const {},
  });

  /// Merlin's lines by key (`moderator.lines` in the yaml), each with one or
  /// more variants picked at random. Missing keys use [defaultModeratorLines].
  final Map<String, List<String>> moderatorLines;

  /// Plain lines, used when the yaml has none for a key. Placeholders:
  /// {claude} {codex} (seat names), {first} {second} {first_stance}
  /// {second_stance} {n} {rounds} {name} {tool} {seconds} {error}.
  static const defaultModeratorLines = {
    'welcome':
        'Welcome to the Round Table. What shall we talk about? Start with '
        '{claude} or {codex} to ask one of them directly.',
    'round_start':
        'Round {n}: {first} ({first_stance}) first, then {second} '
        '({second_stance}).',
    'another_round':
        'Another round? Reply, redirect, or start with a name to ask one of '
        'them directly.',
    'timeout':
        '{name} took longer than {seconds} seconds, so we go on without that '
        'answer.',
    'failed': "{name} couldn't answer: {error}",
    'not_installed': "{name} isn't here: {tool} isn't installed on this PC.",
    'cant_start': "Couldn't start {name}: {error}",
    'end': 'That ends the meeting after {n} {rounds}. Thank you both.',
  };

  /// Said first, one picked at random, when an agent disagrees with the
  /// other (voice only; the transcript keeps the agent's own words).
  final List<String> disagreeOpeners;

  /// The length of the short version each agent says out loud.
  final int spokenWords;
  final VoiceStyle moderatorVoice;

  final Map<AgentTool, Seat> seats;
  final Map<String, String> stances;
  final bool swapStances;
  final String? effort;
  final int answerWords;
  final int rebuttalWords;

  /// Per agent per turn; a slower agent is skipped for that turn.
  final Duration timeout;

  static RoundTableConfig parse(String yaml) {
    final doc = _map(loadYaml(yaml));
    final seats = _map(doc['seats']);
    final words = _map(doc['words']);
    return RoundTableConfig(
      seats: {
        for (final tool in AgentTool.values)
          tool: Seat(
            name: _map(seats[tool.name])['name'] as String? ?? tool.label,
            avatar: _map(seats[tool.name])['avatar'] as String?,
            stance:
                _map(seats[tool.name])['stance'] as String? ??
                (tool == AgentTool.claude ? 'proposer' : 'challenger'),
            voice: VoiceStyle.parse(_map(seats[tool.name])['voice']),
          ),
      },
      stances: {
        for (final MapEntry(:key, :value) in _map(doc['stances']).entries)
          key: '$value',
      },
      swapStances: doc['swap_stances'] != false,
      effort: doc['effort'] as String?,
      answerWords: words['answer'] as int? ?? 120,
      rebuttalWords: words['rebuttal'] as int? ?? 80,
      timeout: Duration(seconds: doc['timeout_seconds'] as int? ?? 90),
      spokenWords: words['spoken'] as int? ?? 40,
      moderatorVoice: VoiceStyle.parse(_map(doc['moderator'])['voice']),
      moderatorLines: {
        for (final MapEntry(:key, :value) in _map(
          _map(doc['moderator'])['lines'],
        ).entries)
          // A list of variants, or one line on its own.
          key: [
            for (final line in value is List ? value : [value])
              if (line != null && '$line'.trim().isNotEmpty) '$line'.trim(),
          ],
      },
      disagreeOpeners: [
        if (doc['disagree_openers'] case final List<Object?> lines)
          for (final line in lines)
            if (line != null && '$line'.trim().isNotEmpty) '$line'.trim(),
      ],
    );
  }

  static Map<String, Object?> _map(Object? value) => value is Map
      ? {for (final MapEntry(:key, :value) in value.entries) '$key': value}
      : const {};
}

enum TurnPhase { user, moderator, blind, rebuttal, direct }

/// One line of the meeting transcript.
class Turn {
  const Turn({
    required this.name,
    required this.phase,
    required this.round,
    required this.text,
    this.tool,
    this.avatar,
    this.spoken,
  });

  /// Who said it: the user ("You"), the moderator, or an agent's seat name.
  final String name;
  final TurnPhase phase;
  final int round;
  final String text;

  /// Set for agent turns only.
  final AgentTool? tool;
  final String? avatar;

  /// What is read out loud: an agent's short version, the moderator's whole
  /// line. Null for the user's own turns.
  final String? spoken;

  /// The voice for this turn, from [config].
  VoiceStyle voiceIn(RoundTableConfig config) => switch (tool) {
    final tool? => config.seats[tool]!.voice,
    null => config.moderatorVoice,
  };
}

/// Splits an agent's reply into the transcript text and its `SAY:` line
/// (the short version to speak). Without a SAY line the first two sentences
/// are spoken.
({String text, String spoken}) splitSpoken(String reply) {
  final say = RegExp(
    r'^[ \t*_]*SAY[*_]*:[*_ \t]*(.+)$',
    multiLine: true,
    caseSensitive: false,
  ).allMatches(reply).lastOrNull;
  if (say == null) {
    final text = reply.trim();
    final sentences = RegExp(r'[^.!?]+[.!?]*').allMatches(text);
    return (
      text: text,
      spoken: sentences.take(2).map((m) => m[0]!.trim()).join(' '),
    );
  }
  final spoken = say[1]!.replaceAll(RegExp(r'[*_]+$'), '').trim();
  final text = (reply.substring(0, say.start) + reply.substring(say.end))
      .trim();
  return (text: text.isEmpty ? spoken : text, spoken: spoken);
}

/// Merlin, the moderator: runs blind rounds, rebuttals and direct questions
/// with Clyde and Codey, read-only, and keeps the transcript. Not an agent:
/// the moderator's own lines are fixed text and cost no tokens.
class RoundTable extends ChangeNotifier {
  RoundTable({
    required this.config,
    required this.workingDirectory,
    this.moderator = 'Merlin',
    this.moderatorAvatar,
    ToolLocator? locator,
    this.starter,
    AgentSettings Function(AgentTool tool)? settings,
    Random? random,
  }) : _locator = locator ?? ToolLocator(),
       _settings = settings ?? ((_) => const AgentSettings()),
       _random = random ?? Random() {
    _say(line('welcome'));
  }

  final RoundTableConfig config;

  /// The project folder the agents may read (or a temp folder for none).
  final String workingDirectory;
  final String moderator;
  final String? moderatorAvatar;
  final ToolLocator _locator;
  final ProcessStarter? starter;
  final AgentSettings Function(AgentTool tool) _settings;
  final Random _random;
  final _recentOpeners = <String>[];

  final List<Turn> turns = [];

  /// Agents working on an answer right now.
  final Set<AgentTool> thinking = {};
  int round = 0;
  bool ended = false;
  bool _busy = false;
  bool _disposed = false;

  final _sessions = <AgentTool, String>{};

  /// How many turns each agent had seen when its last prompt was built.
  final _seen = <AgentTool, int>{};
  final _runs = <AgentTool, AgentRun>{};

  /// A turn is being answered; the user waits until it's done.
  bool get busy => _busy;

  /// Who speaks first this round: Clyde in odd rounds, Codey in even ones.
  AgentTool get firstSpeaker =>
      round.isEven ? AgentTool.codex : AgentTool.claude;

  /// The stance name [tool] has this round (swapped in even rounds).
  String stanceOf(AgentTool tool) {
    final swapped = config.swapStances && round.isEven && round > 0;
    return config.seats[swapped ? tool.other : tool]!.stance;
  }

  /// Handles one message from the user: a full round, a direct question
  /// ("Codey, …") or "end meeting".
  Future<void> say(String text) async {
    text = text.trim();
    if (text.isEmpty || _busy || ended) return;
    if (RegExp(
      // "and meeting": how Whisper hears a spoken "end meeting".
      r'^(end|and) (the )?meeting\W*$',
      caseSensitive: false,
    ).hasMatch(text)) {
      end();
      return;
    }
    _busy = true;
    round++;
    _add(Turn(name: 'You', phase: TurnPhase.user, round: round, text: text));
    try {
      final named = addressed(text);
      if (named != null) {
        await _direct(named);
      } else {
        await _round();
      }
      if (!ended) {
        _say(line('another_round'));
      }
    } finally {
      _busy = false;
      _changed();
    }
  }

  /// The agent [text] starts with (by seat name), or null.
  AgentTool? addressed(String text) {
    for (final tool in AgentTool.values) {
      final name = RegExp.escape(_name(tool));
      if (RegExp('^\\s*$name\\b', caseSensitive: false).hasMatch(text)) {
        return tool;
      }
    }
    return null;
  }

  /// Blind round (both answer without seeing each other), then one rebuttal
  /// each. Both run at the same time; turns are added in speaking order.
  Future<void> _round() async {
    final first = firstSpeaker;
    final second = first.other;
    _say(
      line('round_start', {
        'first': _name(first),
        'second': _name(second),
        'first_stance': stanceOf(first),
        'second_stance': stanceOf(second),
      }),
    );
    final answer = 'Answer the user in under ${config.answerWords} words.';
    final a = _ask(first, TurnPhase.blind, answer);
    final b = _ask(second, TurnPhase.blind, answer);
    final blindA = await a;
    _add(blindA);
    final blindB = await b;
    _add(blindB);
    if (blindA.tool == null || blindB.tool == null || ended) return;

    String rebuttal(AgentTool other) =>
        'Here is what ${_name(other)} said (above). In under '
        '${config.rebuttalWords} words: where do you agree, where do you '
        'disagree, what did ${_name(other)} miss? If you disagree with '
        '${_name(other)} on anything at all, even slightly, start your SAY '
        'line with "SAY: [DISAGREE]".';
    final ra = _ask(first, TurnPhase.rebuttal, rebuttal(second));
    final rb = _ask(second, TurnPhase.rebuttal, rebuttal(first));
    _add(await ra);
    _add(await rb);
  }

  /// Only [tool] answers; the other may add one line if it disagrees.
  Future<void> _direct(AgentTool tool) async {
    final reply = await _ask(
      tool,
      TurnPhase.direct,
      'The user asked you directly. Answer in under '
      '${config.answerWords} words.',
    );
    _add(reply);
    if (reply.tool == null || ended) return;
    final other = await _ask(
      tool.other,
      TurnPhase.direct,
      'The user asked ${_name(tool)}, not you. Only if you disagree with '
      '${_name(tool)}, say why in one sentence. Otherwise reply with exactly: '
      'PASS',
      spokenLine: false,
      disagrees: true,
    );
    if (other.tool != null &&
        RegExp(r'^\W*pass\W*$', caseSensitive: false).hasMatch(other.text)) {
      return;
    }
    _add(other);
  }

  /// Runs one turn for [tool]. Returns the agent's turn, or a moderator
  /// turn (no [Turn.tool]) when it couldn't answer in time.
  Future<Turn> _ask(
    AgentTool tool,
    TurnPhase phase,
    String instruction, {
    bool spokenLine = true,
    bool disagrees = false,
  }) async {
    final name = _name(tool);
    final executable = switch (tool) {
      AgentTool.claude => _locator.claude(),
      AgentTool.codex => _locator.codex(),
    };
    if (executable == null) {
      return _moderatorTurn(
        line('not_installed', {'name': name, 'tool': tool.label}),
      );
    }
    final resume = _sessions[tool];
    // Built now, before any answer of this round is added: that keeps the
    // blind round blind.
    final prompt = promptFor(
      tool,
      spokenLine
          ? '$instruction\nThen add one last line starting with "SAY:": the '
                'same answer as you would say it out loud in a meeting, in '
                'under ${config.spokenWords} words.'
          : instruction,
      resuming: resume != null,
    );
    _seen[tool] = turns.length;
    final settings = _settings(tool);
    final command = AgentCommand.meeting(
      tool: tool,
      executable: executable,
      prompt: prompt,
      preamble: preambleFor(tool),
      resumeSessionId: resume,
      settings: AgentSettings(
        model: settings.model,
        effort: config.effort ?? settings.effort,
        ponytail: PonytailLevel.off,
      ),
    );

    thinking.add(tool);
    _changed();
    var timedOut = false;
    Timer? timer;
    RunFinished? done;
    try {
      final run = await _start(tool, command);
      _runs[tool] = run;
      if (ended || _disposed) run.stop();
      timer = Timer(config.timeout, () {
        timedOut = true;
        run.stop();
      });
      await for (final event in run.events) {
        if (event is SessionStarted) _sessions[tool] = event.sessionId;
        if (event is RunFinished) done = event;
      }
    } on ProcessException catch (error) {
      return _moderatorTurn(
        line('cant_start', {'name': name, 'error': error.message}),
      );
    } finally {
      timer?.cancel();
      _runs.remove(tool);
      thinking.remove(tool);
      _changed();
    }

    if (timedOut) {
      return _moderatorTurn(
        line('timeout', {
          'name': name,
          'seconds': '${config.timeout.inSeconds}',
        }),
      );
    }
    final finished = done;
    if (finished == null || finished.isError) {
      // A broken session shouldn't break every later turn.
      _sessions.remove(tool);
      return _moderatorTurn(
        line('failed', {'name': name, 'error': finished?.text ?? 'no reply'}),
      );
    }
    if (finished.sessionId case final id?) _sessions[tool] = id;
    final reply = spokenLine
        ? splitSpoken(finished.text)
        : (text: finished.text.trim(), spoken: finished.text.trim());
    // The agent flags disagreement with a [DISAGREE] tag on its SAY line.
    final tag = RegExp(
      r'\[\s*DISAGREE\s*\]\s*[:,.\-]?\s*',
      caseSensitive: false,
    );
    var spoken = reply.spoken;
    if (tag.hasMatch(spoken)) {
      // Blind answers haven't heard the other agent, so they never disagree.
      disagrees = phase != TurnPhase.blind;
      spoken = spoken.replaceAll(tag, '').trim();
    }
    if (disagrees) spoken = [?_opener(), spoken].join(' ');
    return Turn(
      name: name,
      phase: phase,
      round: round,
      text: reply.text.replaceAll(tag, '').trim(),
      spoken: spoken,
      tool: tool,
      avatar: config.seats[tool]!.avatar,
    );
  }

  /// The prompt for one turn: what was said that [tool] hasn't seen yet
  /// (everything for a new session), its stance and the [instruction].
  @visibleForTesting
  String promptFor(
    AgentTool tool,
    String instruction, {
    required bool resuming,
  }) {
    final lines = [
      for (final turn in turns.skip(resuming ? _seen[tool] ?? 0 : 0))
        if (turn.phase != TurnPhase.moderator &&
            !(resuming && turn.tool == tool))
          '${turn.phase == TurnPhase.user ? 'User' : turn.name}: ${turn.text}',
    ];
    final stance = stanceOf(tool);
    return [
      if (lines.isNotEmpty)
        '${resuming ? 'New in the meeting since your last turn' : 'The meeting so far'}:'
            '\n\n${lines.join('\n\n')}',
      '---',
      'Your stance this round: $stance. ${config.stances[stance] ?? ''}'.trim(),
      instruction,
    ].join('\n\n');
  }

  /// Who [tool] is at this table and how to talk (the persona preamble).
  @visibleForTesting
  String preambleFor(AgentTool tool) {
    final name = _name(tool);
    final other = _name(tool.other);
    return 'You are $name, one of two AI advisors at the Round Table, a short '
        'meeting in Quest Table. $moderator moderates; the other advisor is '
        '$other. The user brings a topic; you both answer, then react to each '
        'other. This is a discussion, not a coding task: you may read the '
        'project to ground your answers, but never edit files or run '
        'commands. Talk as in a meeting: plain spoken sentences, no markdown, '
        'no code blocks, no lists, no STATUS line. Disagree when you see it '
        'differently; never just echo $other. When you disagree, your spoken '
        'line may be opened with a cheeky, street-style jab at $other. It is '
        'all friendly office banter and no offence is meant: never take it '
        'personally, and keep your own words friendly.';
  }

  /// Ends the meeting and stops any agent still working.
  void end() {
    if (ended) return;
    _say(line('end', {'rounds': round == 1 ? 'round' : 'rounds'}));
    ended = true;
    for (final run in _runs.values.toList()) {
      run.stop();
    }
    _changed();
  }

  String _name(AgentTool tool) => config.seats[tool]!.name;

  /// One of Merlin's lines for [key]: a random variant from the yaml (or the
  /// plain default), placeholders filled in. Values are put in as they are,
  /// so braces in an error message are never read as placeholders.
  @visibleForTesting
  String line(String key, [Map<String, String> values = const {}]) {
    final variants = config.moderatorLines[key];
    final template = variants == null || variants.isEmpty
        ? RoundTableConfig.defaultModeratorLines[key] ?? key
        : variants[_random.nextInt(variants.length)];
    final all = {
      'claude': _name(AgentTool.claude),
      'codex': _name(AgentTool.codex),
      'n': '$round',
      ...values,
    };
    return template.replaceAllMapped(
      RegExp(r'\{(\w+)\}'),
      (m) => all[m[1]] ?? m[0]!,
    );
  }

  /// A random disagree opener, never one of the last two picked: the two
  /// rebuttals pick in the order they finish, not the order they're spoken.
  String? _opener() {
    final openers = config.disagreeOpeners;
    if (openers.isEmpty) return null;
    final fresh = openers.where((o) => !_recentOpeners.contains(o)).toList();
    final choices = fresh.isEmpty ? openers : fresh;
    final pick = choices[_random.nextInt(choices.length)];
    _recentOpeners.add(pick);
    if (_recentOpeners.length > 2) _recentOpeners.removeAt(0);
    return pick;
  }

  Turn _moderatorTurn(String text) => Turn(
    name: moderator,
    phase: TurnPhase.moderator,
    round: round,
    text: text,
    avatar: moderatorAvatar,
    spoken: text,
  );

  void _say(String text) => _add(_moderatorTurn(text));

  /// Turns that arrive after the meeting ended are dropped.
  void _add(Turn turn) {
    if (ended) return;
    turns.add(turn);
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<AgentRun> _start(AgentTool tool, AgentCommand command) {
    final starter = this.starter;
    return starter == null
        ? AgentRun.start(
            tool: tool,
            command: command,
            workingDirectory: workingDirectory,
          )
        : AgentRun.start(
            tool: tool,
            command: command,
            workingDirectory: workingDirectory,
            starter: starter,
          );
  }

  @override
  void dispose() {
    _disposed = true;
    ended = true;
    for (final run in _runs.values.toList()) {
      run.stop();
    }
    super.dispose();
  }
}
