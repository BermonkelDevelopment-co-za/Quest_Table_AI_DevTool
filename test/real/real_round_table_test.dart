// One real Round Table round (Clyde on Claude Code, Codey on Codex) in an
// almost empty temp folder, timed against the spec's Phase 1 target: two
// blind answers and one rebuttal each in under 60 seconds. Uses real tokens
// from both accounts. Opt-in:
//
//   QT_ROUNDTABLE=1 flutter test test/real/real_round_table_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/roundtable/round_table.dart';

void main() {
  test(
    'one real round: two blind answers and two rebuttals',
    () async {
      final dir = Directory.systemTemp.createTempSync('qt_roundtable_');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/README.md').writeAsStringSync(
        '# Todo app\nA small Flutter todo app idea. Nothing built yet.\n',
      );
      final table = RoundTable(
        config: RoundTableConfig.parse(
          File('config/roundtable.yaml').readAsStringSync(),
        ),
        workingDirectory: dir.path,
      );
      addTearDown(table.dispose);

      final clock = Stopwatch()..start();
      final times = <Turn, int>{};
      table.addListener(() {
        for (final turn in table.turns) {
          times.putIfAbsent(turn, () => clock.elapsedMilliseconds);
        }
      });
      await table.say(
        'Should the todo app store tasks locally with SQLite or in the cloud '
        'with Supabase from day one?',
      );
      final total = clock.elapsedMilliseconds;

      for (final turn in table.turns) {
        final at = ((times[turn] ?? 0) / 1000).toStringAsFixed(1);
        stdout.writeln(
          '[$at s] ${turn.name} (${turn.phase.name}): ${turn.text}\n',
        );
      }
      stdout.writeln('TOTAL ${(total / 1000).toStringAsFixed(1)} s');

      final agentTurns = table.turns.where((t) => t.tool != null).toList();
      expect(
        [for (final t in agentTurns) t.phase],
        [
          TurnPhase.blind,
          TurnPhase.blind,
          TurnPhase.rebuttal,
          TurnPhase.rebuttal,
        ],
        reason: 'every agent turn should arrive (see the transcript above)',
      );
    },
    timeout: const Timeout(Duration(minutes: 8)),
    skip: Platform.environment['QT_ROUNDTABLE'] == '1'
        ? false
        : 'Set QT_ROUNDTABLE=1 to run (uses real tokens)',
  );
}
