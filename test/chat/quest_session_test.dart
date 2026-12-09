import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:quest_table/agents/agent_settings.dart';
import 'package:quest_table/agents/codex/codex_usage.dart';
import 'package:quest_table/graph/graph_index.dart';
import 'package:quest_table/graph/quest_graph.dart';
import 'package:quest_table/handoff/git_tools.dart';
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

  test(
    'startup and usage refresh hold the quest slot; Stop prevents handover',
    () async {
      final starting = Completer<Process>();
      final readingUsage = Completer<CodexUsage>();
      var starts = 0;
      final session = QuestSession(
        chat: ChatController(role: role),
        locator: FakeLocator(hasClaude: false),
        starter: (exe, args, {workingDirectory, environment}) {
          starts++;
          return starting.future;
        },
        branchReader: (_) async => 'main',
        codexUsageReader: (_, _) => readingUsage.future,
      )..openProject(r'C:\demo');
      addTearDown(session.dispose);
      final sending = session.send('First quest');
      expect(session.isBusy, isTrue);
      await session.send('Must not start');
      session.openProject(r'C:\other');
      expect(session.projectDir, r'C:\demo');
      starting.complete(FakeProcess.fixture('codex_usage_limit.jsonl'));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(session.isBusy, isTrue);
      await session.send('Still must not start');
      session.stop();
      readingUsage.complete(CodexUsage(100, null));
      await sending;
      expect(starts, 1);
      expect(session.isBusy, isFalse);
      expect(session.chat.items.whereType<HandoverNote>(), isEmpty);
    },
  );

  test('Stop during process startup kills the late process', () async {
    final starting = Completer<Process>();
    final entered = Completer<void>();
    final session = QuestSession(
      chat: ChatController(role: role),
      locator: FakeLocator(hasClaude: false),
      starter: (exe, args, {workingDirectory, environment}) {
        entered.complete();
        return starting.future;
      },
      branchReader: (_) async => 'main',
    )..openProject(r'C:\demo');
    addTearDown(session.dispose);
    final sending = session.send('Start');
    await entered.future;
    session.stop();
    final process = FakeProcess(runUntilKilled: true);
    starting.complete(process);
    await sending;
    expect(process.killed, isTrue);
    expect(session.isBusy, isFalse);
  });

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

  /// Lets background work (like the usage refresh) finish.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  (QuestSession, FakeStarter) newSession({FakeLocator? locator}) {
    final starter = FakeStarter(realisticTools);
    final session = QuestSession(
      chat: ChatController(role: role),
      roles: [role, legal],
      locator: locator ?? FakeLocator(),
      starter: starter.start,
      branchReader: (dir) async => 'main',
      fileOpener: (path) async => opened.add(path),
      // No real Codex app-server in tests: usage stays unknown.
      codexUsageReader: (exe, thread) async => CodexUsage(null, null),
      // No real git either: these project folders don't exist.
      gitRunner: (dir, args) async => const GitResult(128, 'not a repo'),
    );
    return (session, starter);
  }

  group('Quest Graph context in the prompt', () {
    late Directory project;
    late Directory graphStore;

    setUp(() {
      project = Directory.systemTemp.createTempSync('qt_ctx_project_');
      graphStore = Directory.systemTemp.createTempSync('qt_ctx_store_');
      File('${project.path}/lib/login_screen.dart')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('class LoginScreen { void handleLogin() {} }');
      File(
        '${project.path}/lib/pigeons.dart',
      ).writeAsStringSync('class PigeonRecord {}');
    });

    tearDown(() async {
      await deleteWhenFree(project);
      await deleteWhenFree(graphStore);
    });

    (QuestSession, FakeStarter) withGraph({MemoryQuestStore? store}) {
      final starter = FakeStarter(realisticTools);
      final session = QuestSession(
        chat: ChatController(role: role),
        roles: [role, legal],
        locator: FakeLocator(),
        starter: starter.start,
        branchReader: (dir) async => 'main',
        codexUsageReader: (exe, thread) async => CodexUsage(null, null),
        gitRunner: (dir, args) async => const GitResult(128, 'no'),
        store: store,
        graphFactory: (dir) => QuestGraph(
          root: dir,
          dbPath: QuestGraph.dbPathFor(dir, graphStore.path),
        ),
      );
      addTearDown(session.dispose);
      return (session, starter);
    }

    String claudePrompt(FakeStarter starter) => starter.started
        .lastWhere(
          (p) =>
              p.executable == 'claude.exe' && !p.arguments.contains('/usage'),
        )
        .arguments[1];

    test('the agent gets the related files up front', () async {
      final (session, starter) = withGraph();
      session
        ..openProject(project.path)
        ..chat.selectAgent(AgentTool.claude);
      await session.graph!.refresh();

      await session.send('Fix the login redirect');
      await settle();

      final prompt = claudePrompt(starter);
      expect(prompt, startsWith('Fix the login redirect'));
      expect(prompt, contains('Quest Graph (a local index of this project)'));
      expect(prompt, contains('- `lib/login_screen.dart`:'));
      expect(prompt, isNot(contains('pigeons.dart')));
      expect(session.chat.stats(AgentTool.claude).graphContexts, 1);
      // Bernard's own message in the chat stays as he typed it.
      expect(
        session.chat.items.whereType<UserPrompt>().single.text,
        'Fix the login redirect',
      );
    });

    test('nothing is added with Quest Graph off for that agent', () async {
      final (session, starter) = withGraph();
      session
        ..openProject(project.path)
        ..chat.selectAgent(AgentTool.claude)
        ..setQuestGraph(AgentTool.claude, false);
      await session.graph!.refresh();

      await session.send('Fix the login redirect');
      await settle();

      expect(claudePrompt(starter), isNot(contains('Quest Graph')));
      expect(session.chat.stats(AgentTool.claude).graphContexts, 0);
    });

    test('the count survives reopening the quest', () async {
      final store = MemoryQuestStore();
      final (session, _) = withGraph(store: store);
      session
        ..openProject(project.path)
        ..chat.selectAgent(AgentTool.claude);
      await session.graph!.refresh();
      await session.send('Fix the login redirect');
      await settle();

      session.newQuest();
      expect(session.chat.stats(AgentTool.claude).graphContexts, 0);
      session.openQuest(store.quests.single);
      expect(session.chat.stats(AgentTool.claude).graphContexts, 1);
    });

    test('the section stays short', () {
      final section = graphContextSection([
        SearchHit(path: 'lib/a.dart', snippet: 'x' * 500),
      ]);
      expect(section, contains('- `lib/a.dart`: ${'x' * 157}…'));
      expect(section.length, lessThan(500));
    });
  });

  test(
    'a handover writes HANDOFF.md, commits, and briefs the next agent',
    () async {
      final project = Directory.systemTemp.createTempSync('qt_handoff_');
      addTearDown(() => project.deleteSync(recursive: true));
      File(
        '${project.path}/HANDOFF.md',
      ).writeAsStringSync('# Handoff\nNotes from the agents.\n');
      final gitCalls = <List<String>>[];
      final starter = FakeStarter(realisticTools);
      final session = QuestSession(
        chat: ChatController(role: role),
        roles: [role, legal],
        locator: FakeLocator(),
        starter: starter.start,
        branchReader: (dir) async => 'main',
        codexUsageReader: (exe, thread) async => CodexUsage(null, null),
        gitRunner: (dir, args) async {
          gitCalls.add(args);
          return switch (args.first) {
            'status' => const GitResult(0, ' M lib/settings.dart'),
            'diff' => const GitResult(0, ' lib/settings.dart | 4 ++'),
            'rev-parse' => const GitResult(0, 'abc1234'),
            _ => const GitResult(0, ''),
          };
        },
      );

      session.openProject(project.path);
      await session.send('Add a settings screen'); // Codey hits his limit
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final handoff = File('${project.path}/HANDOFF.md').readAsStringSync();
      expect(handoff, contains('## Quest Table handoff (automatic)'));
      expect(handoff, contains('- From: Codey (Codex) → To: Clyde (Claude)'));
      expect(handoff, contains(' M lib/settings.dart'));
      expect(handoff, contains('Notes from the agents.'));
      expect(
        gitCalls,
        anyElement(
          equals(['commit', '-m', 'handoff: Codey (Codex) → Clyde (Claude)']),
        ),
      );
      expect(
        session.chat.items.whereType<SystemNote>().map((n) => n.text),
        contains('Committed abc1234: handoff: Codey (Codex) → Clyde (Claude)'),
      );

      final clydePrompt = starter.started
          .lastWhere(
            (p) =>
                p.executable == 'claude.exe' && !p.arguments.contains('/usage'),
          )
          .arguments[1];
      expect(clydePrompt, contains('taking over this quest from Codex'));
      expect(clydePrompt, contains('## Quest Table handoff (automatic)'));
      expect(clydePrompt, contains('- Why: Codey ran out of usage'));
    },
  );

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

  test('without auto handover, Codex out of usage shows the card; '
      'the card hands over to Claude', () async {
    final (session, starter) = newSession();
    session
      ..autoHandover = false
      ..openProject(r'C:\flutterapps\demo');
    expect(session.chat.activeAgent, AgentTool.codex);

    await session.send('Add a settings screen');
    expect(session.chat.limitNotice?.agent, AgentTool.codex);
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
  });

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
      session.openProject(r'C:\flutterapps\demo');
      // Codey hits his limit; Clyde takes over automatically.
      await session.send('Add a settings screen');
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
          ..openProject(r'C:\flutterapps\demo')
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
        ..openProject(r'C:\flutterapps\demo')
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
        ..openProject(r'C:\flutterapps\demo')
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
      // Codey hits the limit, Clyde continues automatically.
      await session.send('Add a settings screen');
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
      expect(
        quest.arguments.last,
        'Read,Glob,Grep,TaskCreate,TaskUpdate,TaskList,ToolSearch',
      );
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

  group('automatic handover at the usage threshold', () {
    /// A Claude run whose reply ends with [text].
    FakeProcess claudeReply(String text) => FakeProcess(
      stdoutLines: [
        '{"type":"system","subtype":"init","session_id":"s1"}',
        jsonEncode({
          'type': 'result',
          'is_error': false,
          'result': text,
          'session_id': 's1',
          'usage': {'input_tokens': 10, 'output_tokens': 5},
        }),
      ],
    );

    /// Claude's `/usage` report at [percent].
    FakeProcess claudeUsage(int percent) => FakeProcess(
      stdoutLines: [
        jsonEncode({
          'type': 'result',
          'is_error': false,
          'result': 'Current session: $percent% used · resets Nov 16, 1:39am',
        }),
      ],
    );

    /// A session where Claude's usage reads [claudePercent] and Codex's
    /// [codexPercent]; Claude replies with [claudeText], Codex hits its limit.
    (QuestSession, FakeStarter) build({
      required int claudePercent,
      required int codexPercent,
      String claudeText = 'Working on it.',
    }) {
      final starter = FakeStarter((exe, args) {
        if (args.contains('/usage')) return claudeUsage(claudePercent);
        return exe == 'claude.exe'
            ? claudeReply(claudeText)
            : FakeProcess.fixture('codex_usage_limit.jsonl', exitCode: 1);
      });
      final session = QuestSession(
        chat: ChatController(role: role),
        roles: [role, legal],
        locator: FakeLocator(),
        starter: starter.start,
        branchReader: (dir) async => 'main',
        fileOpener: (path) async {},
        codexUsageReader: (exe, thread) async =>
            CodexUsage(codexPercent.toDouble(), null),
      );
      return (session, starter);
    }

    List<StartedProcess> quests(FakeStarter starter) => [
      for (final p in starter.started)
        if (!p.arguments.contains('/usage')) p,
    ];

    /// Opens the project and checks both tools' usage, as the app does at
    /// start-up and every two minutes.
    Future<QuestSession> opened(QuestSession session) async {
      session.openProject(r'C:\flutterapps\demo');
      await settle();
      await session.refreshUsage();
      return session;
    }

    test('the threshold comes from the role file (90 by default)', () {
      expect(role.handoverAt(AgentTool.codex), 90);
      expect(role.handoverAt(AgentTool.claude), 90);
      expect(legal.handoverAt(AgentTool.claude), 90);
    });

    test('an agent at the threshold hands over before the run', () async {
      final (session, starter) = build(claudePercent: 20, codexPercent: 95);
      await opened(session);
      expect(session.chat.activeAgent, AgentTool.codex);

      await session.send('Add a settings screen');
      await settle();

      final handover = session.chat.items.whereType<HandoverNote>().single;
      expect(handover.from.name, 'Codey');
      expect(handover.to.name, 'Clyde');
      expect(handover.reason, contains('Codey is at 95%'));
      expect(quests(starter).map((p) => p.executable), ['claude.exe']);
      // The original quest, not a continuation: Codey never started.
      expect(quests(starter).single.arguments[1], startsWith('Add a settings'));
    });

    test('both agents over the threshold pause the quest', () async {
      final (session, starter) = build(claudePercent: 93, codexPercent: 95);
      await opened(session);

      await session.send('Add a settings screen');

      expect(quests(starter), isEmpty);
      final note = session.chat.items.last as SystemNote;
      expect(note.text, startsWith('Paused:'));
      expect(note.text, contains('Codey is at 95%'));
      expect(note.text, contains('Clyde is at 93% (resets Nov 16, 1:39am)'));
    });

    test('a limit during a run continues with the other agent', () async {
      final (session, starter) = build(claudePercent: 20, codexPercent: 40);
      await opened(session);

      await session.send('Add a settings screen');
      await settle();

      expect(quests(starter).map((p) => p.executable), [
        'codex.exe',
        'claude.exe',
      ]);
      expect(
        quests(starter).last.arguments[1],
        contains('taking over this quest from Codex'),
      );
      final handover = session.chat.items.whereType<HandoverNote>().single;
      expect(handover.reason, 'Codey ran out of usage');
      expect(session.chat.limitNotice, isNull);
      expect(session.chat.handovers, 1);
    });

    test('crossing the threshold mid-quest hands over; no ping-pong', () async {
      // Clyde ends at 95% without finishing; Codey (40%) takes over and
      // hits his limit; Clyde is over the threshold, so it stops there.
      final (session, starter) = build(claudePercent: 95, codexPercent: 40);
      session.openProject(r'C:\flutterapps\demo');
      await settle();
      session.chat
        ..setUsagePercent(AgentTool.claude, 50) // under before the run
        ..selectAgent(AgentTool.claude);

      await session.send('Refactor the settings');
      await settle();

      expect(quests(starter).map((p) => p.executable), [
        'claude.exe',
        'codex.exe',
      ]);
      final notes = session.chat.items.whereType<HandoverNote>().toList();
      expect(notes.single.reason, contains('Clyde is at 95%'));
      expect(session.chat.limitNotice?.agent, AgentTool.codex);
    });

    test(
      'a finished quest is not continued, even over the threshold',
      () async {
        final (session, starter) = build(
          claudePercent: 95,
          codexPercent: 40,
          claudeText: 'All done.\nSTATUS: DONE',
        );
        session.openProject(r'C:\flutterapps\demo');
        await settle();
        session.chat
          ..setUsagePercent(AgentTool.claude, 50)
          ..selectAgent(AgentTool.claude);

        await session.send('Small fix');
        await settle();

        expect(quests(starter).map((p) => p.executable), ['claude.exe']);
        expect(session.chat.items.whereType<HandoverNote>(), isEmpty);
      },
    );

    test('CLuhan has no backup, so he pauses at the threshold', () async {
      final (session, starter) = build(claudePercent: 92, codexPercent: 10);
      await opened(session);
      session.selectRole(legal);

      await session.send('Check our licences');

      expect(quests(starter), isEmpty);
      expect(
        (session.chat.items.last as SystemNote).text,
        allOf(contains('CLuhan is at 92%'), contains('no backup')),
      );
    });

    test('with auto handover off, the chosen agent runs anyway', () async {
      final (session, starter) = build(claudePercent: 20, codexPercent: 95);
      await opened(session);
      session.autoHandover = false;

      await session.send('Add a settings screen');
      await settle();

      expect(quests(starter).map((p) => p.executable), ['codex.exe']);
      expect(session.chat.items.whereType<HandoverNote>(), isEmpty);
    });
  });
}
