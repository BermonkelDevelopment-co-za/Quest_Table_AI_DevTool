import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:yaml/yaml.dart';

import '../agents/agent_event.dart';
import '../agents/agent_run.dart';
import '../agents/agent_settings.dart';
import '../agents/tool_locator.dart';
import '../chat/chat_item.dart';

/// One agent's seat at the table (from config/roundtable.yaml).
class Seat {
  const Seat({required this.name, required this.stance, this.avatar});

  final String name;

  /// The stance name, e.g. `proposer`; its text is in [RoundTableConfig.stances].
  final String stance;
  final String? avatar;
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
  });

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
  });

  /// Who said it: the user ("You"), the moderator, or an agent's seat name.
  final String name;
  final TurnPhase phase;
  final int round;
  final String text;

  /// Set for agent turns only.
  final AgentTool? tool;
  final String? avatar;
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
  }) : _locator = locator ?? ToolLocator(),
       _settings = settings ?? ((_) => const AgentSettings()) {
    _say(
      'Welcome to the Round Table. What shall we talk about? '
      'Start with ${_name(AgentTool.claude)} or ${_name(AgentTool.codex)} '
      'to ask one of them directly.',
    );
  }

  final RoundTableConfig config;

  /// The project folder the agents may read (or a temp folder for none).
  final String workingDirectory;
  final String moderator;
  final String? moderatorAvatar;
  final ToolLocator _locator;
  final ProcessStarter? starter;
  final AgentSettings Function(AgentTool tool) _settings;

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
      r'^end (the )?meeting\W*$',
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
        _say(
          'Another round? Reply, redirect, or start with a name to ask one '
          'of them directly.',
        );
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
      'Round $round: ${_name(first)} (${stanceOf(first)}) first, then '
      '${_name(second)} (${stanceOf(second)}).',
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
        'disagree, what did ${_name(other)} miss?';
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
    );
    if (other.tool != null &&
        RegExp(r'^\W*pass\W*$', caseSensitive: false).hasMatch(other.text)) {
      return;
    }
    _add(other);
  }

  /// Runs one turn for [tool]. Returns the agent's turn, or a moderator
  /// turn (no [Turn.tool]) when it couldn't answer in time.
  Future<Turn> _ask(AgentTool tool, TurnPhase phase, String instruction) async {
    final name = _name(tool);
    final executable = switch (tool) {
      AgentTool.claude => _locator.claude(),
      AgentTool.codex => _locator.codex(),
    };
    if (executable == null) {
      return _moderatorTurn(
        "$name isn't here: ${tool.label} isn't installed on this PC.",
      );
    }
    final resume = _sessions[tool];
    // Built now, before any answer of this round is added: that keeps the
    // blind round blind.
    final prompt = promptFor(tool, instruction, resuming: resume != null);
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
      timer = Timer(config.timeout, () {
        timedOut = true;
        run.stop();
      });
      await for (final event in run.events) {
        if (event is SessionStarted) _sessions[tool] = event.sessionId;
        if (event is RunFinished) done = event;
      }
    } on ProcessException catch (error) {
      return _moderatorTurn("Couldn't start $name: ${error.message}");
    } finally {
      timer?.cancel();
      _runs.remove(tool);
      thinking.remove(tool);
      _changed();
    }

    if (timedOut) {
      return _moderatorTurn(
        '$name took longer than ${config.timeout.inSeconds} seconds, so we '
        'go on without that answer.',
      );
    }
    final finished = done;
    if (finished == null || finished.isError) {
      // A broken session shouldn't break every later turn.
      _sessions.remove(tool);
      return _moderatorTurn(
        "$name couldn't answer: ${finished?.text ?? 'no reply'}",
      );
    }
    if (finished.sessionId case final id?) _sessions[tool] = id;
    return Turn(
      name: name,
      phase: phase,
      round: round,
      text: finished.text.trim(),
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
        'differently; never just echo $other.';
  }

  /// Ends the meeting and stops any agent still working.
  void end() {
    if (ended) return;
    _say(
      'That ends the meeting after $round '
      '${round == 1 ? 'round' : 'rounds'}. Thank you both.',
    );
    ended = true;
    for (final run in _runs.values.toList()) {
      run.stop();
    }
    _changed();
  }

  String _name(AgentTool tool) => config.seats[tool]!.name;

  Turn _moderatorTurn(String text) => Turn(
    name: moderator,
    phase: TurnPhase.moderator,
    round: round,
    text: text,
    avatar: moderatorAvatar,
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
