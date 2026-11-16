import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_event.dart';
import 'package:quest_table/agents/status_line.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/step_labels.dart';

void main() {
  const codex = AgentTool.codex;
  const claude = AgentTool.claude;

  ToolUse bash(String id, String command) =>
      ToolUse(id: id, name: 'Bash', input: {'command': command});

  test('groups consecutive tool calls and matches their results', () {
    final chat = ChatController()
      ..applyEvent(claude, const SessionStarted(sessionId: 's'))
      ..applyEvent(claude, bash('a', 'flutter analyze'))
      ..applyEvent(
        claude,
        const ToolUse(id: 'b', name: 'Read', input: {'file_path': 'x.dart'}),
      )
      ..applyEvent(
        claude,
        const ToolResult(toolUseId: 'a', content: 'ok', isError: false),
      );

    final group = chat.items.single as StepGroup;
    expect(group.steps, hasLength(2));
    expect(group.steps[0].result?.content, 'ok');
    expect(group.steps[1].isRunning, isTrue);
    expect(group.isRunning, isTrue);
    expect(chat.isRunning, isTrue);
  });

  test('text between tool calls starts a new group', () {
    final chat = ChatController()
      ..applyEvent(claude, bash('a', 'ls'))
      ..applyEvent(claude, const AssistantText('Now the tests.'))
      ..applyEvent(claude, bash('b', 'flutter test'));

    expect(chat.items.map((i) => i.runtimeType), [
      StepGroup,
      AgentReply,
      StepGroup,
    ]);
  });

  test('a finished run reads the STATUS line', () {
    final chat = ChatController()
      ..applyEvent(claude, const AssistantText('Done.\nSTATUS: DONE'))
      ..applyEvent(
        claude,
        const RunFinished(
          isError: false,
          text: 'Done.\nSTATUS: DONE',
          usage: TokenUsage(inputTokens: 10, outputTokens: 5),
        ),
      );

    final summary = chat.items.last as RunSummary;
    expect(summary.status, RoleStatus.done);
    expect(summary.errorText, isNull);
    expect(summary.usage.total, 15);
    expect(chat.isRunning, isFalse);
  });

  test('a failed run shows its error once', () {
    final shownAsReply = ChatController()
      ..applyEvent(claude, const AssistantText('Not logged in'))
      ..applyEvent(
        claude,
        const RunFinished(
          isError: true,
          text: 'Not logged in',
          usage: TokenUsage.zero,
        ),
      );
    expect((shownAsReply.items.last as RunSummary).errorText, isNull);

    final notShown = ChatController()
      ..applyEvent(
        codex,
        const RunFinished(
          isError: true,
          text: 'Usage limit',
          usage: TokenUsage.zero,
        ),
      );
    expect((notShown.items.last as RunSummary).errorText, 'Usage limit');
  });

  test('a usage limit shows a notice that a handover clears', () {
    final resets = DateTime(2026, 11, 16, 0, 26);
    final chat = ChatController()
      ..applyEvent(
        codex,
        RateLimitStatus(status: 'rejected', resetsAt: resets),
      );

    expect(chat.limitNotice?.agent, codex);
    expect(chat.limitNotice?.resetsAt, resets);

    chat.handOver(from: codex, to: claude, reason: 'out of usage');
    expect(chat.activeAgent, claude);
    expect(chat.items.last, isA<HandoverNote>());

    // The handover answers the notice.
    expect(chat.limitNotice, isNull);
  });

  test('dismissing a notice keeps the active tool', () {
    final chat = ChatController()
      ..applyEvent(codex, const RateLimitStatus(status: 'rejected'))
      ..dismissLimitNotice();
    expect(chat.limitNotice, isNull);
    expect(chat.activeAgent, codex);
  });

  test('an allowed status clears that tool\'s notice', () {
    final chat = ChatController()
      ..applyEvent(codex, const RateLimitStatus(status: 'rejected'))
      ..applyEvent(codex, const RateLimitStatus(status: 'allowed'));
    expect(chat.limitNotice, isNull);
  });

  group('step labels', () {
    AgentStep step(String name, [Map<String, dynamic> input = const {}]) =>
        AgentStep(ToolUse(id: name, name: name, input: input));

    test('summarise a group', () {
      expect(
        summarizeSteps([step('Read'), step('Read'), step('Bash')]),
        'Read 2 files, ran a command',
      );
      expect(summarizeSteps([step('command')]), 'Ran a command');
      expect(
        summarizeSteps([step('Edit'), step('WebSearch'), step('Task')]),
        'Edited a file, searched the web, used a tool',
      );
    });

    test('title single steps', () {
      expect(
        stepTitle(step('Bash', {'command': 'flutter test'})),
        'flutter test',
      );
      expect(stepTitle(step('Read', {'file_path': 'a.dart'})), 'Read a.dart');
      expect(
        stepTitle(
          step('file_change', {
            'changes': [
              {'path': 'a.dart'},
              {'path': 'b.dart'},
            ],
          }),
        ),
        'Changed a.dart, b.dart',
      );
    });

    test('count added and removed lines', () {
      final changes = lineChanges([
        step('Edit', {'old_string': 'a\nb', 'new_string': 'a\nb\nc'}),
        step('Write', {'content': 'x\ny'}),
        step('file_change'),
      ]);
      expect(changes.added, 5);
      expect(changes.removed, 2);
    });

    test('format tokens and reset times', () {
      expect(formatTokens(950), '950 tokens');
      expect(formatTokens(31851), '31.9k tokens');
      expect(formatTokens(250000), '250k tokens');
      expect(formatResetTime(DateTime(2026, 11, 16, 0, 26)), 'Nov 16, 00:26');
    });
  });

  group('agent stats', () {
    test('track runs, tokens, context and outputs per tool', () {
      final chat = ChatController()
        ..applyEvent(claude, const SessionStarted(sessionId: 's', model: 'm'))
        ..applyEvent(
          claude,
          const ToolUse(id: 'a', name: 'Edit', input: {'file_path': 'a.dart'}),
        )
        ..applyEvent(
          claude,
          const ToolUse(id: 'b', name: 'Write', input: {'file_path': 'b.dart'}),
        )
        ..applyEvent(
          claude,
          const ToolUse(id: 'c', name: 'Edit', input: {'file_path': 'a.dart'}),
        )
        ..applyEvent(claude, const ContextSnapshot(250000))
        ..applyEvent(
          claude,
          const RunFinished(
            isError: false,
            text: 'STATUS: DONE',
            usage: TokenUsage(inputTokens: 100, outputTokens: 20),
            contextWindow: 1000000,
          ),
        );

      final stats = chat.stats(claude);
      expect(stats.sessionId, 's');
      expect(stats.model, 'm');
      expect(stats.runs, 1);
      expect(stats.totalTokens, 120);
      expect(stats.contextPercent, 25);
      expect(stats.lastStatus, RoleStatus.done);
      // Each file once, the most recently touched last.
      expect(stats.outputs.toList(), ['b.dart', 'a.dart']);
      // The other tool is untouched.
      expect(chat.stats(codex).runs, 0);
      expect(chat.stats(codex).contextPercent, isNull);
    });

    test('Codex file changes count as outputs', () {
      final chat = ChatController()
        ..applyEvent(
          codex,
          const ToolUse(
            id: 'x',
            name: 'file_change',
            input: {
              'changes': [
                {'path': 'lib/x.dart', 'kind': 'add'},
              ],
            },
          ),
        );
      expect(chat.stats(codex).outputs, {'lib/x.dart'});
    });

    test('a usage limit records its reset time', () {
      final chat = ChatController()
        ..applyEvent(
          codex,
          RateLimitStatus(
            status: 'rejected',
            resetsAt: DateTime(2026, 11, 16, 0, 26),
          ),
        );
      expect(chat.usageResets(codex), 'Nov 16, 00:26');
    });

    test('resetStats starts over', () {
      final chat = ChatController()
        ..applyEvent(claude, const ContextSnapshot(10))
        ..resetStats();
      expect(chat.stats(claude).contextTokens, isNull);
    });
  });

  group('quest metrics', () {
    RunFinished finished({bool error = false, int ms = 1000}) => RunFinished(
      isError: error,
      text: error ? 'limit' : 'STATUS: DONE',
      usage: const TokenUsage(
        inputTokens: 100,
        outputTokens: 20,
        cacheReadTokens: 300,
        cacheWriteTokens: 50,
      ),
      durationMs: ms,
    );

    test('add up over runs, with tool calls, time and failures', () {
      final chat = ChatController()
        ..applyEvent(codex, bash('a', 'ls'))
        ..applyEvent(codex, bash('b', 'flutter test'))
        ..applyEvent(codex, finished(error: true, ms: 2000))
        ..handOver(from: codex, to: claude, reason: 'limit')
        ..applyEvent(claude, bash('c', 'flutter analyze'))
        ..applyEvent(claude, finished(ms: 5000))
        ..applyEvent(claude, finished(ms: 1500));

      final codexStats = chat.stats(codex);
      expect(codexStats.toolCalls, 2);
      expect(codexStats.runs, 1);
      expect(codexStats.failedRuns, 1);
      expect(codexStats.durationMs, 2000);

      final claudeStats = chat.stats(claude);
      expect(claudeStats.runs, 2);
      expect(claudeStats.failedRuns, 0);
      expect(claudeStats.inputTokens, 200);
      expect(claudeStats.cachedTokens, 700);
      expect(claudeStats.outputTokens, 40);
      expect(claudeStats.totalTokens, 940);
      expect(claudeStats.durationMs, 6500);
      expect(chat.handovers, 1);
    });

    test('a new quest starts from zero', () {
      final chat = ChatController()
        ..applyEvent(claude, finished())
        ..handOver(from: codex, to: claude, reason: 'x')
        ..clear();
      expect(chat.stats(claude).runs, 0);
      expect(chat.handovers, 0);
    });
  });

  test('Quest Graph calls are counted per tool', () {
    final chat = ChatController()
      ..applyEvent(
        claude,
        const ToolUse(
          id: 'g1',
          name: 'mcp__quest_graph__quest_context',
          input: {'task': 'x'},
        ),
      )
      ..applyEvent(claude, bash('b', 'ls'))
      ..applyEvent(
        codex,
        const ToolUse(
          id: 'g2',
          name: 'mcp__quest_graph__quest_search',
          input: {},
        ),
      );
    expect(chat.stats(claude).graphCalls, 1);
    expect(chat.stats(claude).toolCalls, 2);
    expect(chat.stats(codex).graphCalls, 1);
  });
}
