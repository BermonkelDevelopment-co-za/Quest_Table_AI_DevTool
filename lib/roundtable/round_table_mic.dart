import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

/// Records the microphone to a WAV file. Swapped for a fake in tests.
abstract class MicRecorder {
  Future<bool> hasPermission();
  Future<void> start(String path);

  /// The file that was written, or null.
  Future<String?> stop();
  Future<void> dispose();
}

/// The `record` package: 16 kHz mono WAV, what Whisper wants.
class RecordMic implements MicRecorder {
  final _recorder = AudioRecorder();

  @override
  Future<bool> hasPermission() => _recorder.hasPermission();

  @override
  Future<void> start(String path) => _recorder.start(
    const RecordConfig(
      encoder: AudioEncoder.wav,
      sampleRate: 16000,
      numChannels: 1,
    ),
    path: path,
  );

  @override
  Future<String?> stop() => _recorder.stop();

  @override
  Future<void> dispose() => _recorder.dispose();
}

/// Turns a recording into text. Swapped for a fake in tests.
abstract class Transcriber {
  /// False when the speech-to-text engine isn't installed.
  bool get available;
  Future<String> transcribe(String wavPath);
}

/// whisper.cpp on this PC (`tool/install_whisper.ps1`): the CPU build and
/// the base English model in [root]. Nothing leaves the PC.
class WhisperTranscriber implements Transcriber {
  WhisperTranscriber({required this.root, this.hint = ''});

  /// `%LOCALAPPDATA%\QuestTable\whisper`, where the install script puts it.
  static String defaultRoot() =>
      '${Platform.environment['LOCALAPPDATA'] ?? '.'}\\QuestTable\\whisper';

  final String root;

  /// Words to expect, e.g. the seat names: without it Whisper heard "Codey"
  /// as "Hody" (2026-11-30).
  final String hint;

  String get _cli => '$root\\bin\\Release\\whisper-cli.exe';
  String get _model => '$root\\ggml-base.en.bin';

  @override
  bool get available => File(_cli).existsSync() && File(_model).existsSync();

  @override
  Future<String> transcribe(String wavPath) async {
    final result = await Process.run(
      _cli,
      [
        '-m', _model, '-f', wavPath, //
        '-nt', '-np', '-l', 'en',
        // 8 threads took 3.0 s against 3.9 s for 4 on a 12-core PC.
        '-t', '${min(8, Platform.numberOfProcessors)}',
        if (hint.isNotEmpty) ...['--prompt', hint],
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (result.exitCode != 0) {
      throw ProcessException(
        _cli,
        const [],
        '${result.stderr}'.trim().split('\n').last,
        result.exitCode,
      );
    }
    return cleanTranscript('${result.stdout}');
  }
}

/// Whisper's text without its markers ("[BLANK_AUDIO]", "(music)") and
/// line breaks.
String cleanTranscript(String output) => output
    .replaceAll(RegExp(r'\[[^\]]*\]|\([^)]*\)'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

enum MicState { idle, recording, transcribing }

/// The meeting's mic: click to start, click again to stop; what was said is
/// written down by [transcriber] and handed to [onText]. The recording is
/// deleted right away (the spec: audio is never kept).
class RoundTableMic extends ChangeNotifier {
  RoundTableMic({
    required this._recorder,
    required this._transcriber,
    required this.onText,
    this.onStart,
  });

  final MicRecorder _recorder;
  final Transcriber _transcriber;

  /// Gets what the user said.
  final void Function(String text) onText;

  /// Called when recording starts, e.g. to stop the voices (barge-in).
  final VoidCallback? onStart;

  MicState state = MicState.idle;

  /// Why the last try didn't work, for the screen; null when it did.
  String? error;

  Directory? _dir;
  bool _disposed = false;

  bool get available => _transcriber.available;

  Future<void> toggle() async {
    switch (state) {
      case MicState.idle:
        await _start();
      case MicState.recording:
        await _finish();
      case MicState.transcribing:
        return;
    }
  }

  Future<void> _start() async {
    error = null;
    try {
      if (!await _recorder.hasPermission()) {
        _fail(
          'No microphone access. Allow it in Windows Settings > Privacy & '
          'security > Microphone > "Let desktop apps access your microphone".',
        );
        return;
      }
      onStart?.call();
      final dir = _dir = Directory.systemTemp.createTempSync('qt_mic_');
      await _recorder.start('${dir.path}\\turn.wav');
      state = MicState.recording;
    } on Object catch (e) {
      _deleteRecording();
      _fail("Couldn't start the microphone: $e");
      return;
    }
    _changed();
  }

  Future<void> _finish() async {
    state = MicState.transcribing;
    _changed();
    var text = '';
    try {
      final path = await _recorder.stop();
      if (path != null) text = await _transcriber.transcribe(path);
    } on Object catch (e) {
      error = "Couldn't write down what you said: $e";
    } finally {
      _deleteRecording();
      state = MicState.idle;
    }
    if (_disposed) return;
    if (error == null && text.isEmpty) {
      error = "Didn't catch that. Click the mic and try again.";
    }
    _changed();
    if (text.isNotEmpty) onText(text);
  }

  void _fail(String message) {
    error = message;
    state = MicState.idle;
    _changed();
  }

  void _deleteRecording() {
    try {
      _dir?.deleteSync(recursive: true);
    } on FileSystemException {
      // Still held open; Temp is cleaned up anyway.
    }
    _dir = null;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _recorder.dispose();
    _deleteRecording();
    super.dispose();
  }
}
