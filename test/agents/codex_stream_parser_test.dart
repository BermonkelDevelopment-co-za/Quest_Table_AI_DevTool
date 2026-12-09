import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_event.dart';
import 'package:quest_table/agents/codex/codex_stream_parser.dart';

List<AgentEvent> parseLines(Iterable<String> lines) {
  final parser = CodexStreamParser();
  return lines.expand(parser.parseLine).toList();
}

void main() {
  group('usage limit (real capture: codex_usage_limit.jsonl)', () {
    final events = parseLines(
      File('test/fixtures/codex_usage_limit.jsonl').readAsLinesSync(),
    );

    test('starts a session with the thread id', () {
      expect(
        events.whereType<SessionStarted>().single.sessionId,
        '01a1e0da-393a-78b1-9659-08cedcb11f47',
      );
    });

    test('reports the limit with its reset time', () {
      final limit = events.whereType<RateLimitStatus>().single;
      expect(limit.isLimited, isTrue);
      expect(limit.resetsAt, DateTime(2026, 11, 16, 0, 26));
    });

    test('finishes as an error with the message', () {
      final finished = events.last as RunFinished;
      expect(finished.isError, isTrue);
      expect(finished.text, contains('usage limit'));
      expect(finished.sessionId, '01a1e0da-393a-78b1-9659-08cedcb11f47');
    });
  });

  // Hand-written from the event and field names in the installed Codex binary;
  // not yet checked against a captured successful run.
  group('successful run (unverified sample)', () {
    final events = parseLines([
      '{"type":"thread.started","thread_id":"t1"}',
      '{"type":"turn.started"}',
      '{"type":"item.completed","item":{"id":"i0","type":"reasoning","text":"Thinking..."}}',
      '{"type":"item.started","item":{"id":"i1","type":"command_execution",'
          '"command":"flutter test","aggregated_output":"","status":"in_progress"}}',
      '{"type":"item.completed","item":{"id":"i1","type":"command_execution",'
          '"command":"flutter test","aggregated_output":"All tests passed!","exit_code":0,"status":"completed"}}',
      '{"type":"item.completed","item":{"id":"i2","type":"file_change",'
          '"changes":[{"path":"lib/main.dart","kind":"update"}],"status":"completed"}}',
      '{"type":"item.completed","item":{"id":"i3","type":"agent_message","text":"Done.\\nSTATUS: DONE"}}',
      '{"type":"turn.completed","usage":{"input_tokens":1200,"cached_input_tokens":1000,"output_tokens":50}}',
    ]);

    test('maps items to events and skips reasoning', () {
      expect(events.map((e) => e.runtimeType), [
        SessionStarted,
        ToolUse,
        ToolResult,
        ToolUse,
        ToolResult,
        AssistantText,
        RunFinished,
      ]);
      final command = events[1] as ToolUse;
      expect(command.name, 'command');
      expect(command.input['command'], 'flutter test');
      final result = events[2] as ToolResult;
      expect(result.toolUseId, 'i1');
      expect(result.content, 'All tests passed!');
      expect(result.isError, isFalse);
      expect((events[3] as ToolUse).name, 'file_change');
    });

    test('finishes with the last message and usage', () {
      final finished = events.last as RunFinished;
      expect(finished.isError, isFalse);
      expect(finished.text, 'Done.\nSTATUS: DONE');
      expect(finished.usage.inputTokens, 200);
      expect(finished.usage.cacheReadTokens, 1000);
      expect(finished.usage.outputTokens, 50);
      expect(finished.sessionId, 't1');
    });
  });

  test('a failed command is an error result', () {
    final events = parseLines([
      '{"type":"item.completed","item":{"id":"i1","type":"command_execution",'
          '"command":"flutter analyze","aggregated_output":"1 issue found","exit_code":1,"status":"failed"}}',
    ]);
    expect((events.single as ToolResult).isError, isTrue);
  });

  test('fully cached input is not counted twice', () {
    final event =
        parseLines([
              '{"type":"turn.completed","usage":{"input_tokens":1000,'
                  '"cached_input_tokens":1000,"output_tokens":20}}',
            ]).single
            as RunFinished;
    expect(event.usage.inputTokens, 0);
    expect(event.usage.total, 1020);
  });

  test('turn.failed alone reports a usage limit for automatic handover', () {
    final events = parseLines([
      '{"type":"turn.failed","error":{"message":"You have hit your usage limit"}}',
    ]);
    expect(events.whereType<RateLimitStatus>().single.isLimited, isTrue);
    expect((events.last as RunFinished).isError, isTrue);
  });

  test('declined commands and failed patches have error results', () {
    final events = parseLines([
      '{"type":"item.completed","item":{"id":"c","type":"command_execution",'
          '"status":"declined","exit_code":null}}',
      '{"type":"item.completed","item":{"id":"p","type":"file_change",'
          '"changes":[],"status":"failed"}}',
    ]);
    expect(events.whereType<ToolResult>().map((e) => e.isError), [true, true]);
  });

  test('ignores empty lines, stderr text and unknown events', () {
    expect(
      parseLines([
        '',
        'Reading additional input from stdin...',
        '{"type":"turn.started"}',
        '{"type":"something_new"}',
      ]),
      isEmpty,
    );
  });

  group('parseCodexRetryAt', () {
    test('reads AM and PM times', () {
      expect(
        parseCodexRetryAt('try again at Nov 16th, 2026 12:26 AM.'),
        DateTime(2026, 11, 16, 0, 26),
      );
      expect(
        parseCodexRetryAt('try again at Dec 1st, 2026 3:05 PM'),
        DateTime(2026, 12, 1, 15, 5),
      );
    });

    test('returns null without a recognisable time', () {
      expect(parseCodexRetryAt('try again later'), isNull);
    });
  });

  test('MCP tool calls become tool uses named like Claude\'s', () {
    final events = parseLines([
      '{"type":"item.started","item":{"id":"m1","type":"mcp_tool_call",'
          '"server":"quest_graph","tool":"quest_context",'
          '"arguments":{"task":"login"},"status":"in_progress"}}',
      '{"type":"item.completed","item":{"id":"m1","type":"mcp_tool_call",'
          '"server":"quest_graph","tool":"quest_context",'
          '"result":{"content":[]},"status":"completed"}}',
    ]);
    final use = events.first as ToolUse;
    expect(use.name, 'mcp__quest_graph__quest_context');
    expect(use.input['task'], 'login');
    final result = events.last as ToolResult;
    expect(result.toolUseId, 'm1');
    expect(result.isError, isFalse);
  });
}
