import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_event.dart';
import 'package:quest_table/agents/agent_event_json.dart';
import 'package:quest_table/history/quest_store.dart';

void main() {
  group('event JSON', () {
    final events = <AgentEvent>[
      const SessionStarted(sessionId: 's1', model: 'claude-sonnet-5'),
      const AssistantText('Done.\nSTATUS: DONE'),
      const ToolUse(id: 't1', name: 'Edit', input: {'file_path': 'a.dart'}),
      const ToolResult(toolUseId: 't1', content: 'ok', isError: true),
      RateLimitStatus(
        status: 'rejected',
        resetsAt: DateTime.utc(2026, 11, 16, 0, 26),
        windowType: 'five_hour',
      ),
      const ContextSnapshot(31847),
      const RunFinished(
        isError: false,
        text: 'hi',
        usage: TokenUsage(
          inputTokens: 1,
          outputTokens: 2,
          cacheReadTokens: 3,
          cacheWriteTokens: 4,
        ),
        costUsd: 0.18,
        sessionId: 's1',
        contextWindow: 1000000,
      ),
    ];

    test('every event survives a round trip through JSON text', () {
      for (final event in events) {
        final text = jsonEncode(eventToJson(event));
        final back = eventFromJson(jsonDecode(text));
        expect(back.runtimeType, event.runtimeType);
        expect(jsonEncode(eventToJson(back!)), text);
      }
    });

    test('unknown or damaged entries are skipped', () {
      expect(eventFromJson({'type': 'something_new'}), isNull);
      expect(eventFromJson('not a map'), isNull);
      expect(eventFromJson({'type': 'session'}), isNull);
    });
  });

  group('FileQuestStore', () {
    late Directory root;
    setUp(() => root = Directory.systemTemp.createTempSync('quest_store_'));
    tearDown(() => root.deleteSync(recursive: true));

    test('keeps projects, quests and logs across restarts', () {
      final first = FileQuestStore(root)
        ..touchProject(r'C:\apps\one')
        ..touchProject(r'C:\apps\two');
      final quest = first.createQuest(
        project: r'C:\apps\one',
        title: 'Fix login',
      );
      first
        ..append(quest.id, {'t': 'prompt', 'text': 'Fix login'})
        ..append(quest.id, {'t': 'note', 'text': 'hello'});

      final second = FileQuestStore(root);
      expect(second.projects.map((p) => p.name), ['two', 'one']);
      expect(second.quests.single.title, 'Fix login');
      expect(second.questsIn(r'c:/APPS/one'), hasLength(1));
      expect(second.load(quest.id), [
        {'t': 'prompt', 'text': 'Fix login'},
        {'t': 'note', 'text': 'hello'},
      ]);
    });

    test('a cut-off log line is skipped', () {
      final store = FileQuestStore(root);
      final quest = store.createQuest(project: r'C:\a', title: 'x');
      store.append(quest.id, {'t': 'note', 'text': 'kept'});
      File(
        '${root.path}/quests/${quest.id}.jsonl',
      ).writeAsStringSync('{"t": "no', mode: FileMode.append);

      expect(FileQuestStore(root).load(quest.id), [
        {'t': 'note', 'text': 'kept'},
      ]);
    });

    test('a new prompt moves its quest to the top', () {
      var now = DateTime(2026);
      final store = MemoryQuestStore(
        clock: () => now = now.add(const Duration(minutes: 1)),
      );
      final older = store.createQuest(project: 'p', title: 'older');
      store.createQuest(project: 'p', title: 'newer');
      store.append(older.id, {'t': 'prompt', 'text': 'again'});
      expect(store.quests.first.title, 'older');
    });
  });

  test('run duration survives the quest log', () {
    const event = RunFinished(
      isError: false,
      text: 'ok',
      usage: TokenUsage.zero,
      durationMs: 61000,
    );
    final back =
        eventFromJson(jsonDecode(jsonEncode(eventToJson(event))))
            as RunFinished;
    expect(back.durationMs, 61000);
  });
}
