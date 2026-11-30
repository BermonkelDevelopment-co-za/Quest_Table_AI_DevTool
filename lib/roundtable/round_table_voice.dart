import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'round_table.dart';

/// Says text out loud. Swapped for a fake in tests.
abstract interface class Speech {
  /// Completes when the text has been spoken, or when [stop] cut it off.
  Future<void> speak(String text, VoiceStyle style);

  /// Stops what is being said now.
  void stop();
}

/// Windows' own voices through Windows PowerShell's System.Speech: local,
/// free, nothing to install. One short process per line, killed to stop.
class WindowsSpeech implements Speech {
  Process? _current;

  @override
  Future<void> speak(String text, VoiceStyle style) async {
    // Base64, so no quoting of the text can break the script.
    final ssml = base64.encode(utf8.encode(ssmlFor(text, style)));
    final process = await Process.start('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      'Add-Type -AssemblyName System.Speech; '
          r'$s = New-Object System.Speech.Synthesis.SpeechSynthesizer; '
          r'$s.SpeakSsml([Text.Encoding]::UTF8.GetString('
          "[Convert]::FromBase64String('$ssml')))",
    ]);
    _current = process;
    await process.exitCode;
    if (identical(_current, process)) _current = null;
  }

  @override
  void stop() => _current?.kill();
}

/// SSML for one line in [style]'s voice, rate and pitch.
String ssmlFor(String text, VoiceStyle style) {
  String attr(String value) =>
      const HtmlEscape(HtmlEscapeMode.attribute).convert(value);
  final prosody = [
    if (style.rate case final rate?) 'rate="${attr(rate)}"',
    if (style.pitch case final pitch?) 'pitch="${attr(pitch)}"',
  ].join(' ');
  var body = const HtmlEscape(HtmlEscapeMode.element).convert(text);
  if (prosody.isNotEmpty) body = '<prosody $prosody>$body</prosody>';
  if (style.voice case final voice?) {
    body = '<voice name="${attr(voice)}">$body</voice>';
  }
  return '<speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" '
      'xml:lang="en-US">$body</speak>';
}

/// Reads the meeting out loud, one seat at a time and in transcript order:
/// each agent's short version, Merlin's lines in full. The transcript keeps
/// the whole text. Mute, skip, and [interrupt] when the user speaks.
class RoundTableVoices extends ChangeNotifier {
  RoundTableVoices({required this.table, required this._speech}) {
    table.addListener(_play);
    _play();
  }

  final RoundTable table;
  final Speech _speech;

  /// The turn being said now (null when quiet).
  Turn? speaking;
  bool muted = false;

  /// Index of the next turn to say.
  int _next = 0;
  bool _playing = false;
  bool _disposed = false;

  Future<void> _play() async {
    if (_playing || _disposed) return;
    final turns = table.turns;
    if (muted) {
      _next = turns.length;
      return;
    }
    while (_next < turns.length && turns[_next].spoken == null) {
      _next++;
    }
    if (_next >= turns.length) return;
    final turn = turns[_next++];
    _playing = true;
    speaking = turn;
    notifyListeners();
    try {
      await _speech.speak(turn.spoken!, turn.voiceIn(table.config));
    } on Object {
      // shortcut: a voice that fails is skipped silently; upgrade if users
      // need to see why (e.g. PowerShell missing).
    }
    _playing = false;
    if (_disposed) return;
    speaking = null;
    notifyListeners();
    _play();
  }

  /// Stops the current speaker; the next one in line goes on.
  void skip() => _speech.stop();

  /// Text only (or back to voices). Muting drops what was queued.
  void setMuted(bool value) {
    muted = value;
    if (value) {
      _next = table.turns.length;
      _speech.stop();
    }
    notifyListeners();
    _play();
  }

  /// The user takes the floor: stop talking and drop what was queued.
  void interrupt() {
    _next = table.turns.length;
    _speech.stop();
  }

  @override
  void dispose() {
    _disposed = true;
    table.removeListener(_play);
    _speech.stop();
    super.dispose();
  }
}
