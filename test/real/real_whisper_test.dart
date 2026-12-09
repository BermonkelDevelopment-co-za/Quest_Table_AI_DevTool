// The Round Table's speech-to-text on this PC, without a microphone: Piper
// says a sentence into a WAV file, WhisperTranscriber writes it back down.
// Needs tool\install_piper.ps1 and tool\install_whisper.ps1; no tokens.
// Opt-in:
//
//   QT_WHISPER=1 flutter test test/real/real_whisper_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/roundtable/round_table.dart';
import 'package:quest_table/roundtable/round_table_mic.dart';
import 'package:quest_table/roundtable/round_table_voice.dart';

void main() {
  test(
    'Whisper writes down what Piper said, names and all',
    () async {
      final dir = Directory.systemTemp.createTempSync('qt_whisper_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final piper = PiperSpeech.defaultRoot();
      final whisper = WhisperTranscriber(
        root: WhisperTranscriber.defaultRoot(),
        hint: 'A meeting with Clyde, Codey, Merlin.',
      );
      expect(whisper.available, isTrue, reason: 'run install_whisper.ps1');

      final cases = {
        'Codey, what about performance on older phones?': (String t) =>
            RegExp(r'^Codey\b').hasMatch(t) && t.contains('older phones'),
        'Clyde, do you agree with that?': (String t) =>
            RegExp(r'^Clyde\b').hasMatch(t),
      };
      for (final MapEntry(key: sentence, value: ok) in cases.entries) {
        final wav = '${dir.path}\\${cases.keys.toList().indexOf(sentence)}.wav';
        final process = await Process.start('$piper\\piper\\piper.exe', [
          '--model',
          '$piper\\voices\\en_US-john-medium.onnx',
          '--output_file',
          wav,
        ]);
        process.stdin.add(utf8.encode('$sentence\n'));
        await process.stdin.close();
        await Future.wait([process.stdout.drain(), process.stderr.drain()]);
        expect(await process.exitCode, 0);

        final clock = Stopwatch()..start();
        final text = await whisper.transcribe(wav);
        stdout.writeln(
          '"$sentence" -> "$text" (${clock.elapsedMilliseconds} ms)',
        );
        expect(ok(text), isTrue, reason: text);
      }

      // A table hears the name as a direct question.
      final table = RoundTable(
        config: RoundTableConfig.parse(
          File('config/roundtable.yaml').readAsStringSync(),
        ),
        workingDirectory: dir.path,
      );
      addTearDown(table.dispose);
      expect(table.addressed('Codey? What about speed?'), isNotNull);
    },
    timeout: const Timeout(Duration(minutes: 2)),
    skip: Platform.environment['QT_WHISPER'] == '1'
        ? false
        : 'Set QT_WHISPER=1 to run (needs Piper and Whisper installed)',
  );
}
