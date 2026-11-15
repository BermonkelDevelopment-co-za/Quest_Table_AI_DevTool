import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_event.dart';
import 'package:quest_table/agents/claude/claude_stream_parser.dart';
import 'package:quest_table/agents/claude/claude_usage_report.dart';

void main() {
  test('reads the real /usage report from the captured run', () {
    const parser = ClaudeStreamParser();
    final finished = File('test/fixtures/claude_usage_report.jsonl')
        .readAsLinesSync()
        .expand(parser.parseLine)
        .whereType<RunFinished>()
        .single;

    // /usage is answered locally: no tokens, no cost.
    expect(finished.isError, isFalse);
    expect(finished.usage.total, 0);
    expect(finished.costUsd, 0);

    final report = ClaudeUsageReport.parse(finished.text)!;
    expect(report.windows, hasLength(3));

    expect(report.session!.label, 'Current session');
    expect(report.session!.percentUsed, 20);
    expect(report.session!.resetsText, 'Nov 16, 1:39am (Africa/Johannesburg)');

    expect(report.weekAllModels!.percentUsed, 3);
    expect(report.weekAllModels!.resetsText, startsWith('Nov 21, 12:59am'));

    expect(report.windows[2].label, 'Current week (Fable)');
    expect(report.windows[2].percentUsed, 0);
  });

  test('reads decimals and lines without a reset time', () {
    final report = ClaudeUsageReport.parse(
      'Current session: 47.5% used\n'
      'Current week (all models): 12% used • resets Nov 21, 1am',
    )!;
    expect(report.session!.percentUsed, 47.5);
    expect(report.session!.resetsText, isNull);
    expect(report.weekAllModels!.resetsText, 'Nov 21, 1am');
  });

  test('returns null when the format is not recognised', () {
    expect(ClaudeUsageReport.parse(''), isNull);
    expect(
      ClaudeUsageReport.parse('Usage information is unavailable.'),
      isNull,
    );
  });
}
