import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_event.dart';
import 'package:quest_table/agents/claude/claude_stream_parser.dart';

/// Parses a captured fixture file line by line, like the app will do with a
/// running process's stdout.
List<AgentEvent> parseFixture(String name) {
  const parser = ClaudeStreamParser();
  return File(
    'test/fixtures/$name',
  ).readAsLinesSync().expand(parser.parseLine).toList();
}

void main() {
  group('successful run (claude_success.jsonl)', () {
    final events = parseFixture('claude_success.jsonl');

    test('starts a session with the model', () {
      final started = events.whereType<SessionStarted>().single;
      expect(started.sessionId, isNotEmpty);
      expect(started.model, 'claude-sonnet-5');
    });

    test('reads the reply text', () {
      expect(events.whereType<AssistantText>().single.text, 'hi');
    });

    test('reads the rate-limit status without a percentage', () {
      final limit = events.whereType<RateLimitStatus>().single;
      expect(limit.status, 'allowed');
      expect(limit.isLimited, isFalse);
      expect(limit.windowType, 'five_hour');
      expect(
        limit.resetsAt,
        DateTime.fromMillisecondsSinceEpoch(1794786000 * 1000, isUtc: true),
      );
    });

    test('reports the context size and window', () {
      expect(events.whereType<ContextSnapshot>().single.tokens, 31847);
      expect((events.last as RunFinished).contextWindow, 1000000);
    });

    test('finishes with usage and cost', () {
      final finished = events.last as RunFinished;
      expect(finished.isError, isFalse);
      expect(finished.text, 'hi');
      expect(finished.usage.inputTokens, 2857);
      expect(finished.usage.outputTokens, 4);
      expect(finished.usage.cacheReadTokens, 0);
      expect(finished.usage.cacheWriteTokens, 28990);
      expect(finished.usage.total, 31851);
      expect(finished.costUsd, closeTo(0.1826, 0.0001));
      expect(
        finished.sessionId,
        events.whereType<SessionStarted>().single.sessionId,
      );
    });
  });

  test('not logged in is an error even though subtype says success', () {
    final finished = parseFixture(
      'claude_not_logged_in.jsonl',
    ).whereType<RunFinished>().single;
    expect(finished.isError, isTrue);
    expect(finished.text, contains('Not logged in'));
    expect(finished.usage.total, 0);
  });

  group('parseLine', () {
    const parser = ClaudeStreamParser();

    test('ignores empty lines, invalid JSON and unknown event types', () {
      expect(parser.parseLine(''), isEmpty);
      expect(
        parser.parseLine('Waiting for background work to finish'),
        isEmpty,
      );
      expect(parser.parseLine('[1, 2]'), isEmpty);
      expect(parser.parseLine('{"type": "something_new"}'), isEmpty);
      expect(
        parser.parseLine('{"type": "system", "subtype": "post_turn_summary"}'),
        isEmpty,
      );
    });

    test('reads tool calls and skips empty thinking blocks', () {
      final events = parser.parseLine(
        '{"type":"assistant","message":{"content":['
        '{"type":"thinking","thinking":""},'
        '{"type":"text","text":"Running the tests."},'
        '{"type":"tool_use","id":"toolu_1","name":"Bash","input":{"command":"flutter test"}}'
        ']}}',
      );
      expect(events, hasLength(2));
      expect((events[0] as AssistantText).text, 'Running the tests.');
      final tool = events[1] as ToolUse;
      expect(tool.id, 'toolu_1');
      expect(tool.name, 'Bash');
      expect(tool.input['command'], 'flutter test');
    });

    test('reads tool results as a string or a list of text blocks', () {
      final asString = parser.parseLine(
        '{"type":"user","message":{"content":['
        '{"type":"tool_result","tool_use_id":"toolu_1","content":"All tests passed!"}'
        ']}}',
      );
      final asList = parser.parseLine(
        '{"type":"user","message":{"content":['
        '{"type":"tool_result","tool_use_id":"toolu_2","is_error":true,'
        '"content":[{"type":"text","text":"line 1"},{"type":"text","text":"line 2"}]}'
        ']}}',
      );

      final first = asString.single as ToolResult;
      expect(first.toolUseId, 'toolu_1');
      expect(first.content, 'All tests passed!');
      expect(first.isError, isFalse);

      final second = asList.single as ToolResult;
      expect(second.content, 'line 1\nline 2');
      expect(second.isError, isTrue);
    });

    test('treats a status other than allowed as limited', () {
      final limit =
          parser
                  .parseLine(
                    '{"type":"rate_limit_event","rate_limit_info":{"status":"rejected"}}',
                  )
                  .single
              as RateLimitStatus;
      expect(limit.isLimited, isTrue);
      expect(limit.resetsAt, isNull);
    });
  });

  test('reads the run duration Claude reports', () {
    final finished = parseFixture('claude_success.jsonl').last as RunFinished;
    expect(finished.durationMs, 3246);
  });
}
