import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../chat/chat_item.dart';
import '../chat/quest_session.dart';
import '../theme/app_theme.dart';
import 'round_table.dart';
import 'round_table_mic.dart';
import 'round_table_voice.dart';

/// Opens the Round Table for the current project (or an empty temp folder when no
/// project is open: a meeting about pure ideas).
Future<void> openRoundTable(BuildContext context, QuestSession session) async {
  final yaml = await rootBundle.loadString('config/roundtable.yaml');
  if (!context.mounted) return;
  final table = RoundTable(
    config: RoundTableConfig.parse(yaml),
    // No project: an empty folder of its own, never the whole Temp folder
    // (the agents may read their working folder).
    workingDirectory:
        session.projectDir ??
        Directory.systemTemp.createTempSync('qt_roundtable_').path,
    moderator: session.manager.short,
    moderatorAvatar: session.manager.avatar,
    locator: session.locator,
    starter: session.starter,
    settings: session.settingsFor,
  );
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          RoundTableScreen(table: table, projectName: session.projectName),
    ),
  );
}

/// The meeting room: three seats round a table, the transcript on the right
/// and a message box at the bottom. Owns [table] and disposes it. The
/// meeting is read out loud with [speech] (Piper, else Windows voices).
class RoundTableScreen extends StatefulWidget {
  const RoundTableScreen({
    required this.table,
    this.projectName,
    this.speech,
    this.recorder,
    this.transcriber,
    super.key,
  });

  final RoundTable table;
  final String? projectName;
  final Speech? speech;

  /// The mic and speech-to-text (the `record` package and whisper.cpp by
  /// default).
  final MicRecorder? recorder;
  final Transcriber? transcriber;

  @override
  State<RoundTableScreen> createState() => _RoundTableScreenState();
}

class _RoundTableScreenState extends State<RoundTableScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  late final RoundTableVoices _voices;
  late final RoundTableMic _mic;

  RoundTable get table => widget.table;

  @override
  void initState() {
    super.initState();
    table.addListener(_scrollDown);
    _voices = RoundTableVoices(
      table: table,
      speech: widget.speech ?? PiperSpeech(root: PiperSpeech.defaultRoot()),
    );
    final names = [
      for (final seat in table.config.seats.values) seat.name,
      table.moderator,
    ];
    _mic = RoundTableMic(
      recorder: widget.recorder ?? RecordMic(),
      transcriber:
          widget.transcriber ??
          WhisperTranscriber(
            root: WhisperTranscriber.defaultRoot(),
            hint: 'A meeting with ${names.join(', ')}.',
          ),
      onText: _sendText,
      onStart: _voices.interrupt,
    );
    // App-wide, so Esc works while the message box is locked (no focus).
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        _voices.speaking == null) {
      return false;
    }
    _voices.skip();
    return true;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    table.removeListener(_scrollDown);
    _voices.dispose();
    _mic.dispose();
    table.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollDown() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }
  });

  void _send() {
    final text = _input.text;
    if (text.trim().isEmpty || table.busy || table.ended) return;
    _input.clear();
    _sendText(text);
  }

  /// A typed or spoken turn.
  void _sendText(String text) {
    if (table.busy || table.ended) {
      // The agents took the floor meanwhile: keep the words in the box.
      _input.text = text;
      return;
    }
    _voices.interrupt();
    table.say(text);
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Scaffold(
      backgroundColor: quest.background,
      body: ListenableBuilder(
        listenable: Listenable.merge([table, _voices, _mic]),
        builder: (context, _) => Column(
          children: [
            _header(context),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: Center(
                      child: _TableView(table: table, voices: _voices),
                    ),
                  ),
                  Container(
                    width: 420,
                    decoration: BoxDecoration(
                      border: Border(left: BorderSide(color: quest.border)),
                    ),
                    child: _Transcript(table: table, controller: _scroll),
                  ),
                ],
              ),
            ),
            _inputBar(context),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final quest = context.quest;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: quest.border)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back to quests',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(
                    text: 'The Round Table   ',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  TextSpan(
                    text: widget.projectName ?? 'No project',
                    style: TextStyle(color: quest.muted),
                  ),
                ],
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            table.round == 0 ? 'Not started' : 'Round ${table.round}',
            style: TextStyle(color: quest.muted),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Skip this speaker (Esc)',
            onPressed: _voices.speaking == null ? null : _voices.skip,
            icon: const Icon(Icons.skip_next),
          ),
          IconButton(
            tooltip: _voices.muted
                ? 'Turn voices on'
                : 'Mute voices (text only)',
            onPressed: () => _voices.setMuted(!_voices.muted),
            icon: Icon(
              _voices.muted
                  ? Icons.volume_off_outlined
                  : Icons.volume_up_outlined,
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: table.ended ? null : table.end,
            icon: const Icon(Icons.stop_circle_outlined, size: 18),
            label: const Text('End meeting'),
          ),
        ],
      ),
    );
  }

  Widget _inputBar(BuildContext context) {
    final quest = context.quest;
    final open = !table.busy && !table.ended;
    final mic = _mic.state;
    final micError = _mic.error;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: quest.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (micError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                micError,
                style: TextStyle(fontSize: 12, color: quest.warning),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  enabled: open && mic == MicState.idle,
                  autofocus: true,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: mic == MicState.recording
                        ? 'Listening… click the mic again when you are done.'
                        : mic == MicState.transcribing
                        ? 'Writing down what you said…'
                        : table.ended
                        ? 'The meeting has ended.'
                        : table.busy
                        ? 'They are talking…'
                        : 'Bring a topic, reply, or start with a name '
                              '("Codey, …"). "end meeting" ends it.',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: !_mic.available
                    ? 'Talk by voice: run tool\\install_whisper.ps1 first'
                    : switch (mic) {
                        MicState.idle => 'Talk (click again when done)',
                        MicState.recording => 'Done talking',
                        MicState.transcribing => 'Writing down what you said…',
                      },
                isSelected: mic == MicState.recording,
                color: mic == MicState.recording ? quest.removed : null,
                onPressed:
                    _mic.available &&
                        (mic == MicState.recording ||
                            (mic == MicState.idle && open))
                    ? _mic.toggle
                    : null,
                icon: mic == MicState.transcribing
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        mic == MicState.recording
                            ? Icons.stop_circle
                            : Icons.mic_none,
                      ),
              ),
              const SizedBox(width: 4),
              IconButton.filled(
                tooltip: 'Send',
                onPressed: open && mic == MicState.idle ? _send : null,
                icon: const Icon(Icons.arrow_upward),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The round table with Merlin at the top and the two agents below. The
/// seat speaking now (or that spoke last) glows; agents still working show
/// a spinning ring.
class _TableView extends StatelessWidget {
  const _TableView({required this.table, required this.voices});

  final RoundTable table;
  final RoundTableVoices voices;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final last = voices.speaking ?? table.turns.lastOrNull;
    const size = 380.0;
    Widget seat(String name, String? avatar, String? label, AgentTool? tool) =>
        _SeatView(
          name: name,
          avatar: avatar,
          label: label,
          speaking:
              last != null &&
              (tool == null
                  ? last.phase == TurnPhase.moderator
                  : last.tool == tool),
          thinking: tool != null && table.thinking.contains(tool),
        );
    final claude = table.config.seats[AgentTool.claude]!;
    final codex = table.config.seats[AgentTool.codex]!;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: size * 0.55,
            height: size * 0.55,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: quest.accent.withValues(alpha: 0.10),
              border: Border.all(color: quest.accent.withValues(alpha: 0.5)),
            ),
          ),
          for (final (angle, child) in [
            (
              -pi / 2,
              seat(table.moderator, table.moderatorAvatar, 'moderator', null),
            ),
            (
              pi * 5 / 6,
              seat(
                claude.name,
                claude.avatar,
                table.stanceOf(AgentTool.claude),
                AgentTool.claude,
              ),
            ),
            (
              pi / 6,
              seat(
                codex.name,
                codex.avatar,
                table.stanceOf(AgentTool.codex),
                AgentTool.codex,
              ),
            ),
          ])
            Align(
              alignment: Alignment(cos(angle) * 0.78, sin(angle) * 0.78),
              child: child,
            ),
        ],
      ),
    );
  }
}

class _SeatView extends StatelessWidget {
  const _SeatView({
    required this.name,
    required this.avatar,
    required this.label,
    required this.speaking,
    required this.thinking,
  });

  final String name;
  final String? avatar;
  final String? label;
  final bool speaking;
  final bool thinking;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    const size = 72.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size + 12,
          height: size + 12,
          child: Stack(
            alignment: Alignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: size + 8,
                height: size + 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    if (speaking)
                      BoxShadow(
                        color: quest.accent.withValues(alpha: 0.7),
                        blurRadius: 18,
                        spreadRadius: 2,
                      ),
                  ],
                ),
              ),
              _Avatar(name: name, avatar: avatar, size: size),
              if (thinking)
                SizedBox(
                  width: size + 10,
                  height: size + 10,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: quest.accent,
                    semanticsLabel: '$name is thinking',
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
        if (label != null)
          Text(
            thinking ? 'thinking…' : label!,
            style: TextStyle(fontSize: 12, color: quest.muted),
          ),
      ],
    );
  }
}

/// A round avatar, or the name's first letter when there's no image.
class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, required this.avatar, this.size = 28});

  final String name;
  final String? avatar;
  final double size;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final fallback = CircleAvatar(
      radius: size / 2,
      backgroundColor: quest.accent.withValues(alpha: 0.15),
      child: Text(
        name.isEmpty ? '?' : name[0],
        style: TextStyle(color: quest.accent, fontSize: size * 0.4),
      ),
    );
    final path = avatar;
    if (path == null) return fallback;
    return ClipOval(
      child: Image.asset(
        path,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context) * 1.5)
            .round(),
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

/// The live transcript: every turn with its speaker; text can be selected
/// and copied.
class _Transcript extends StatelessWidget {
  const _Transcript({required this.table, required this.controller});

  final RoundTable table;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return SelectionArea(
      child: ListView.separated(
        controller: controller,
        padding: const EdgeInsets.all(16),
        itemCount: table.turns.length,
        separatorBuilder: (_, _) => const SizedBox(height: 14),
        itemBuilder: (context, i) {
          final turn = table.turns[i];
          final tag = switch (turn.phase) {
            TurnPhase.blind => 'first answer',
            TurnPhase.rebuttal => 'rebuttal',
            TurnPhase.direct => 'asked directly',
            _ => null,
          };
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Avatar(name: turn.name, avatar: turn.avatar),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: turn.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          if (tag != null)
                            TextSpan(
                              text: '  $tag',
                              style: TextStyle(
                                fontSize: 12,
                                color: quest.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      turn.text,
                      style: turn.phase == TurnPhase.moderator
                          ? TextStyle(
                              color: quest.muted,
                              fontStyle: FontStyle.italic,
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
