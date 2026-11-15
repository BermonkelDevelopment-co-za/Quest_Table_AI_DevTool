import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_event.dart';
import 'package:quest_table/agents/agent_event_json.dart';
import 'package:quest_table/agents/codex/codex_usage.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/quest_session.dart';

import '../support/fake_process.dart';

void main() {
  test('uses the Codex bucket and the most-used window with its reset', () {
    final usage = CodexUsage.parse({
      'rateLimits': {
        'primary': {'usedPercent': 1},
      },
      'rateLimitsByLimitId': {
        'codex': {
          'primary': {'usedPercent': 20, 'resetsAt': 100},
          'secondary': {'usedPercent': 93, 'resetsAt': 200},
        },
        'other': {
          'primary': {'usedPercent': 100},
        },
      },
    });
    expect(usage.percent, 93);
    expect(usage.resetsAt!.millisecondsSinceEpoch, 200000);
    expect(CodexUsage.parse({'rateLimits': {}}).percent, isNull);
    expect(
      CodexUsage.parse({
        'rateLimits': {
          'primary': {'usedPercent': 0},
        },
      }).percent,
      0,
    );
  });

  test('both accounts refresh without a project or a model turn', () async {
    final starter = FakeStarter((_, args) {
      expect(args, contains('/usage'));
      return FakeProcess.fixture('claude_usage_report.jsonl');
    });
    final session = QuestSession(
      chat: ChatController(),
      locator: FakeLocator(),
      starter: starter.start,
      codexUsageReader: (_, id) async {
        expect(id, isNull);
        return CodexUsage(42, null);
      },
    );
    addTearDown(session.dispose);
    await session.refreshUsage();
    expect(session.projectDir, isNull);
    expect(session.chat.usagePercent(AgentTool.codex), 42);
    expect(session.chat.usagePercent(AgentTool.claude), 20);
    expect(session.chat.stats(AgentTool.claude).runs, 0);
    expect(session.chat.stats(AgentTool.codex).runs, 0);
  });

  test('failure clears stale usage and reset and explains recovery', () async {
    final chat = ChatController()
      ..setUsagePercent(AgentTool.codex, 93, resets: 'old');
    final session = QuestSession(
      chat: chat,
      locator: FakeLocator(),
      codexUsageReader: (_, _) async => throw StateError('offline'),
    );
    addTearDown(session.dispose);
    await session.refreshCodexUsage();
    expect(chat.usagePercent(AgentTool.codex), isNull);
    expect(chat.usageResets(AgentTool.codex), isNull);
    expect(session.usageStatus[AgentTool.codex], contains('refresh'));
  });

  test(
    'an old quest refresh cannot overwrite a newly selected quest context',
    () async {
      final result = Completer<CodexUsage>();
      final chat = ChatController()
        ..applyEvent(AgentTool.codex, const SessionStarted(sessionId: 'old'));
      final session = QuestSession(
        chat: chat,
        locator: FakeLocator(),
        codexUsageReader: (_, _) => result.future,
      );
      addTearDown(session.dispose);
      final refresh = session.refreshCodexUsage();
      chat.clear();
      chat.applyEvent(AgentTool.codex, const SessionStarted(sessionId: 'new'));
      result.complete(
        CodexUsage(12, null, contextTokens: 150, contextWindow: 1000),
      );
      await refresh;
      expect(chat.stats(AgentTool.codex).contextPercent, isNull);
      expect(chat.usagePercent(AgentTool.codex), 12);
    },
  );

  test(
    'context snapshot round-trips through history and updates the meter',
    () {
      final chat = ChatController();
      final event = eventFromJson(
        eventToJson(const ContextSnapshot(250, window: 1000)),
      )!;
      chat.applyEvent(AgentTool.codex, event);
      expect(chat.stats(AgentTool.codex).contextPercent, 25);
      expect(
        (eventFromJson({'type': 'context', 'tokens': 50}) as ContextSnapshot)
            .window,
        isNull,
      );
    },
  );
}
