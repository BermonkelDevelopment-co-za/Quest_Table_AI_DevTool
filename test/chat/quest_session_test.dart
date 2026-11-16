import 'dart:io';

import 'package:quest_table/agents/agent_settings.dart';
import 'package:quest_table/history/quest_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/roles/role_config.dart';

import '../support/fake_process.dart';

void main() {
  RoleConfig load(String file) => RoleConfig.parse(
    common: File('config/roles/_common.yaml').readAsStringSync(),
    role: File('config/roles/$file').readAsStringSync(),
  );
  final role = load('developer.yaml');
  final legal = load('legal.yaml');

  /// Answers like the real tools did in the captured runs:
  /// Claude says "hi", `/usage` reports 20%, Codex is out of usage.
  FakeProcess realisticTools(String executable, List<String> arguments) {
    if (arguments.contains('/usage')) {
      return FakeProcess.fixture('claude_usage_report.jsonl');
    }
    return executable == 'claude.exe'
        ? FakeProcess.fixture('claude_success.jsonl')
        : FakeProcess.fixture('codex_usage_limit.jsonl', exitCode: 1);
  }

  final opened = <String>[];

  (QuestSession, FakeStarter) newSession({FakeLocator? locator}) {
    final starter = FakeStarter(realisticTools);
    final session = QuestSession(
      chat: ChatController(role: role),
      roles: [role, legal],
      locator: locator ?? FakeLocator(),
      starter: starter.start,
      branchReader: (dir) async => 'main',
      fileOpener: (path) async => opened.add(path),
    );
    return (session, starter);
  }

  /// Lets background work (like the usage refresh) finish.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  test('needs a project folder before sending', () async {
    final (session, starter) = newSession();
    await session.send('Fix the bug');

    expect(starter.started, isEmpty);
    expect((session.chat.items.last as SystemNote).text, contains('project'));
  });

  test('opening a project refreshes Claude usage with /usage', () async {
    final (session, starter) = newSession();
    session.openProject(r'C:\flutterapps\demo');
    await settle();

    expect(session.projectName, 'demo');
    expect(starter.started.single.arguments, contains('/usage'));
    expect(session.chat.usagePercent(AgentTool.claude), 20);
  });

  test('a Claude quest streams into the chat in the project folder', () async {
    final (session, starter) = newSession();
    session
      ..openProject(r'C:\flutterapps\demo')
      ..chat.selectAgent(AgentTool.claude);
    await session.send('Say hi');
    await settle();

    final quest = starter.started.firstWhere(
      (p) => !p.arguments.contains('/usage'),
    );
    expect(quest.executable, 'claude.exe');
    expect(quest.workingDirectory, r'C:\flutterapps\demo');
    expect(quest.arguments[1], startsWith('Say hi'));
    expect(quest.arguments[1], endsWith('STATUS: BLOCKED.'));
    expect(session.isBusy, isFalse);
    expect(session.chat.items.whereType<AgentReply>().single.text, 'hi');
    expect(session.chat.items.last, isA<RunSummary>());
  });

  test('a follow-up resumes the same Claude session', () async {
    final (session, starter) = newSession();
    session
      ..openProject(r'C:\flutterapps\demo')
      ..chat.selectAgent(AgentTool.claude);
    await session.send('Say hi');
    await session.send('Again');
    await settle();

    final quests = starter.started
        .where((p) => !p.arguments.contains('/usage'))
        .toList();
    expect(quests, hasLength(2));
    expect(quests.first.arguments, isNot(contains('--resume')));
    expect(quests.last.arguments, contains('--resume'));
  });

  test(
    'Codex out of usage shows the card; handover continues with Claude',
    () async {
      final (session, starter) = newSession();
      session.openProject(r'C:\flutterapps\demo');
      expect(session.chat.activeAgent, AgentTool.codex);

      await session.send('Add a settings screen');
      expect(session.chat.limitNotice?.agent, AgentTool.codex);
      expect(session.chat.usagePercent(AgentTool.codex), 100);

      await session.handOver();
      await settle();

      expect(session.chat.activeAgent, AgentTool.claude);
      expect(session.chat.limitNotice, isNull);
      final claudeQuest = starter.started.lastWhere(
        (p) => p.executable == 'claude.exe' && !p.arguments.contains('/usage'),
      );
      expect(
        claudeQuest.arguments[1],
        contains('taking over this quest from Codex'),
      );
      expect(claudeQuest.arguments[1], contains('Add a settings screen'));
    },
  );

  test('a missing tool is explained instead of failing silently', () async {
    final (session, starter) = newSession(
      locator: FakeLocator(hasCodex: false),
    );
    session.openProject(r'C:\flutterapps\demo');
    await settle();
    await session.send('Hello');

    expect(
      (session.chat.items.last as SystemNote).text,
      contains("Couldn't find Codex"),
    );
    expect(starter.started.where((p) => p.executable == 'codex.exe'), isEmpty);
  });

  group('characters', () {
    test('the role files give each tool its character', () {
      expect(role.speaker(AgentTool.codex).name, 'Codey');
      expect(role.speaker(AgentTool.claude).name, 'Clyde');
      expect(legal.speaker(AgentTool.claude).name, 'CLuhan');
      expect(
        legal.speaker(AgentTool.claude).avatar,
        'assets/avatars/cluhan.webp',
      );
      // No character: the tool's own name.
      expect(RoleConfig.basic.speaker(AgentTool.codex).name, 'Codex');
    });

    test('replies and handovers carry the characters', () async {
      final (session, _) = newSession();
      session.openProject(r'C:lutterapps\demo');
      await session.send('Add a settings screen');
      await session.handOver();
      await settle();

      final handover = session.chat.items.whereType<HandoverNote>().single;
      expect(handover.from.name, 'Codey');
      expect(handover.to.name, 'Clyde');
      expect(handover.reason, 'Codey ran out of usage');
      final reply = session.chat.items.whereType<AgentReply>().last;
      expect(reply.speaker.name, 'Clyde');
      expect(reply.speaker.role, 'Developer');
    });

    test(
      'switching to CLuhan uses the Legal Advisor role with Claude only',
      () async {
        final (session, starter) = newSession();
        session
          ..openProject(r'C:lutterapps\demo')
          ..selectRole(legal);

        expect(session.role.name, 'Legal Advisor');
        expect(session.chat.activeAgent, AgentTool.claude);
        expect(
          (session.chat.items.last as SystemNote).text,
          'Now talking to CLuhan · Legal Advisor',
        );

        // Codex doesn't play this role, so it can't be picked.
        session.chat.selectAgent(AgentTool.codex);
        expect(session.chat.activeAgent, AgentTool.claude);

        await session.send('Check our licences');
        await settle();
        final quest = starter.started.lastWhere(
          (p) => !p.arguments.contains('/usage'),
        );
        final system = quest
            .arguments[quest.arguments.indexOf('--append-system-prompt') + 1];
        expect(system, contains('## Your role: Legal Advisor'));
        expect(
          session.chat.items.whereType<AgentReply>().last.speaker.name,
          'CLuhan',
        );
      },
    );

    test('CLuhan has no backup to hand over to', () async {
      final (session, starter) = newSession();
      session
        ..openProject(r'C:lutterapps\demo')
        ..selectRole(legal);
      expect(session.canHandOver(AgentTool.claude), isFalse);

      final before = starter.started.length;
      await session.handOver();
      expect(starter.started.length, before);
      expect(
        (session.chat.items.last as SystemNote).text,
        contains('no backup'),
      );
    });

    test('each role keeps its own Claude session', () async {
      final (session, starter) = newSession();
      session
        ..openProject(r'C:lutterapps\demo')
        ..chat.selectAgent(AgentTool.claude);
      await session.send('As Clyde');
      session.selectRole(legal);
      await session.send('As CLuhan');
      await settle();

      final quests = starter.started
          .where((p) => !p.arguments.contains('/usage'))
          .toList();
      expect(quests, hasLength(2));
      expect(quests.last.arguments, isNot(contains('--resume')));
    });
  });

  group('insights', () {
    test('opening a project reads the branch and the usage reset', () async {
      final (session, _) = newSession();
      session.openProject(r'C:\flutterapps\demo');
      await settle();

      expect(session.branch, 'main');
      expect(
        session.chat.usageResets(AgentTool.claude),
        'Nov 16, 1:39am (Africa/Johannesburg)',
      );
    });

    test('a Claude run fills in context and runs', () async {
      final (session, _) = newSession();
      session
        ..openProject(r'C:\flutterapps\demo')
        ..chat.selectAgent(AgentTool.claude);
      await session.send('Say hi');
      await settle();

      final stats = session.chat.stats(AgentTool.claude);
      expect(stats.runs, 1);
      expect(stats.contextPercent, closeTo(3.18, 0.01));
    });

    test('outputs open from the project folder', () async {
      final (session, _) = newSession();
      session.openProject(r'C:\flutterapps\demo');
      opened.clear();
      await session.openOutput('lib/main.dart');
      await session.openOutput(r'D:\other\notes.md');
      expect(opened, [
        r'C:\flutterapps\demo\lib\main.dart',
        r'D:\other\notes.md',
      ]);
    });

    test('paths show relative to the project when inside it', () {
      expect(
        displayOutputPath(
          r'C:\flutterapps\demo\lib\a.dart',
          projectDir: r'C:\flutterapps\demo',
        ),
        'lib/a.dart',
      );
      expect(
        displayOutputPath('lib/b.dart', projectDir: r'C:\flutterapps\demo'),
        'lib/b.dart',
      );
      expect(
        displayOutputPath(r'D:\x.md', projectDir: r'C:\flutterapps\demo'),
        r'D:\x.md',
      );
    });
  });

  group('quest history', () {
    (QuestSession, FakeStarter, MemoryQuestStore) withStore() {
      final store = MemoryQuestStore();
      final starter = FakeStarter(realisticTools);
      final session = QuestSession(
        chat: ChatController(role: role),
        roles: [role, legal],
        locator: FakeLocator(),
        starter: starter.start,
        branchReader: (dir) async => 'main',
        fileOpener: (path) async {},
        store: store,
      );
      return (session, starter, store);
    }

    test('the first prompt saves a quest titled after it', () async {
      final (session, _, store) = withStore();
      session
        ..openProject(r'C:\flutterapps\demo')
        ..chat.selectAgent(AgentTool.claude);
      expect(session.questId, isNull);
      expect(store.projects.single.name, 'demo');

      await session.send('Say hi\nand more detail');
      await settle();

      final quest = store.quests.single;
      expect(quest.title, 'Say hi');
      expect(session.questId, quest.id);
      final kinds = store.load(quest.id).map((e) => e['t']).toList();
      expect(kinds.take(2), ['role', 'prompt']);
      expect(kinds, contains('event'));
    });

    test(
      'reopening a quest rebuilds the chat and resumes the session',
      () async {
        final (session, starter, store) = withStore();
        session
          ..openProject(r'C:\flutterapps\demo')
          ..chat.selectAgent(AgentTool.claude);
        await session.send('Say hi');
        await settle();
        final quest = store.quests.single;

        // Somewhere else, then back to the quest.
        session.openProject(r'C:\flutterapps\other');
        expect(session.chat.items.whereType<AgentReply>(), isEmpty);
        session.openQuest(quest);

        expect(session.projectDir, r'C:\flutterapps\demo');
        expect(session.questId, quest.id);
        expect(
          session.chat.items.whereType<UserPrompt>().single.text,
          'Say hi',
        );
        expect(session.chat.items.whereType<AgentReply>().single.text, 'hi');
        expect(session.chat.isRunning, isFalse);
        expect(session.chat.stats(AgentTool.claude).runs, 1);

        await session.send('Again');
        await settle();
        final last = starter.started.lastWhere(
          (p) => !p.arguments.contains('/usage'),
        );
        expect(last.arguments, contains('--resume'));
      },
    );

    test('a new quest starts fresh sessions', () async {
      final (session, starter, store) = withStore();
      session
        ..openProject(r'C:\flutterapps\demo')
        ..chat.selectAgent(AgentTool.claude);
      await session.send('First');
      session.newQuest();
      expect(session.questId, isNull);
      expect(session.chat.items.whereType<UserPrompt>(), isEmpty);

      await session.send('Second');
      await settle();
      expect(store.quests, hasLength(2));
      final last = starter.started.lastWhere(
        (p) => !p.arguments.contains('/usage'),
      );
      expect(last.arguments, isNot(contains('--resume')));
    });

    test('role switches and handovers are replayed', () async {
      final (session, _, store) = withStore();
      session.openProject(r'C:\flutterapps\demo');
      await session.send('Add a settings screen'); // Codey hits the limit
      await session.handOver(); // Clyde continues
      await settle();
      session.selectRole(legal);
      final quest = store.quests.single;

      session
        ..openProject(r'C:\flutterapps\other')
        ..openQuest(quest);

      final handover = session.chat.items.whereType<HandoverNote>().single;
      expect(handover.from.name, 'Codey');
      expect(handover.to.name, 'Clyde');
      expect(session.role.name, 'Legal Advisor');
      // An old usage-limit notice isn't shown again.
      expect(session.chat.limitNotice, isNull);
    });

    test('titles are the first line, shortened', () {
      expect(questTitle('  Fix   the\tlogin \n more'), 'Fix the login');
      expect(questTitle('x' * 80), '${'x' * 57}…');
    });
  });

  group('model and access settings', () {
    test('each tool keeps its own model; unsupported effort is dropped', () {
      final (session, _) = newSession();
      const haiku = ModelOption(
        id: 'claude-haiku-5-5',
        label: 'Haiku 5.5',
        efforts: ['low', 'medium'],
      );
      session
        ..setModel(AgentTool.claude, claudeModels[1])
        ..setEffort(AgentTool.claude, 'max');
      expect(session.settingsFor(AgentTool.claude).effort, 'max');
      expect(session.settingsFor(AgentTool.codex).model, isNull);

      session.setModel(AgentTool.claude, haiku);
      expect(session.settingsFor(AgentTool.claude).model, haiku);
      expect(session.settingsFor(AgentTool.claude).effort, isNull);

      session
        ..setEffort(AgentTool.claude, 'low')
        ..setEffort(AgentTool.claude, null);
      expect(session.settingsFor(AgentTool.claude).effort, isNull);
      expect(session.settingsFor(AgentTool.claude).model, haiku);
    });

    test('the chosen model and access reach the command', () async {
      final (session, starter) = newSession();
      session
        ..openProject(r'C:\flutterapps\demo')
        ..chat.selectAgent(AgentTool.claude)
        ..setModel(AgentTool.claude, claudeModels[1])
        ..setAccess(AccessLevel.readOnly);
      await session.send('Look around');
      await settle();

      final quest = starter.started.lastWhere(
        (p) => !p.arguments.contains('/usage'),
      );
      expect(
        quest.arguments,
        containsAllInOrder(['--model', 'claude-opus-5-5']),
      );
      expect(quest.arguments.last, 'Read,Glob,Grep');
    });
  });

  test('a reopened quest shows the same metrics', () async {
    final store = MemoryQuestStore();
    final session = QuestSession(
      chat: ChatController(role: role),
      roles: [role, legal],
      locator: FakeLocator(),
      starter: FakeStarter(realisticTools).start,
      branchReader: (dir) async => 'main',
      fileOpener: (path) async {},
      store: store,
    );
    session
      ..openProject(r'C:\flutterapps\demo')
      ..chat.selectAgent(AgentTool.claude);
    await session.send('Say hi');
    await settle();
    final before = session.chat.stats(AgentTool.claude);
    final snapshot = (
      before.runs,
      before.totalTokens,
      before.toolCalls,
      before.durationMs,
    );

    session
      ..openProject(r'C:\flutterapps\other')
      ..openQuest(store.quests.single);

    final after = session.chat.stats(AgentTool.claude);
    expect((
      after.runs,
      after.totalTokens,
      after.toolCalls,
      after.durationMs,
    ), snapshot);
    expect(after.durationMs, 3246); // Claude's own figure from the capture
  });
}
