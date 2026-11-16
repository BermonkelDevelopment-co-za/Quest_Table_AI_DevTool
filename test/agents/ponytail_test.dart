import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_run.dart';
import 'package:quest_table/agents/agent_settings.dart';
import 'package:quest_table/agents/ponytail.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/history/quest_store.dart';
import 'package:quest_table/roles/role_config.dart';

import '../support/fake_process.dart';

void main() {
  group('install detection', () {
    test('Claude: an enabled ponytail@… plugin', () {
      expect(
        claudeHasPonytail('{"enabledPlugins": {"ponytail@ponytail": true}}'),
        isTrue,
      );
      expect(
        claudeHasPonytail('{"enabledPlugins": {"ponytail@ponytail": false}}'),
        isFalse,
      );
      // Only the marketplace added (what happened at first): not installed.
      expect(
        claudeHasPonytail(
          '{"extraKnownMarketplaces": {"ponytail": {"source": {}}}}',
        ),
        isFalse,
      );
      expect(claudeHasPonytail('not json'), isFalse);
      expect(claudeHasPonytail(null), isFalse);
    });

    test('Codex: an enabled [plugins."ponytail@…"] table', () {
      const marketplaceOnly = '''
[marketplaces.ponytail]
source_type = "git"
source = "https://github.com/DietrichGebert/ponytail.git"

[plugins."codex-app-tools@openai-bundled"]
enabled = true
''';
      expect(codexHasPonytail(marketplaceOnly), isFalse);

      // The table can be in the middle or last in the file.
      expect(
        codexHasPonytail(
          '$marketplaceOnly\n[plugins."ponytail@ponytail"]\nenabled = true\n'
          '\n[windows]\nsandbox = "x"\n',
        ),
        isTrue,
      );
      expect(
        codexHasPonytail('$marketplaceOnly\n[plugins."ponytail@ponytail"]\n'),
        isTrue,
      );
      expect(
        codexHasPonytail(
          '[plugins."ponytail@ponytail"]\nenabled = false\n[windows]\n',
        ),
        isFalse,
      );
      expect(codexHasPonytail(null), isFalse);
    });
  });

  group('per-agent level', () {
    final role = RoleConfig.parse(
      common: File('config/roles/_common.yaml').readAsStringSync(),
      role: File('config/roles/developer.yaml').readAsStringSync(),
    );

    test(
      'every run carries its level in the environment (Full by default)',
      () {
        Map<String, String> claudeEnv(AgentSettings settings) =>
            AgentCommand.claude(
              executable: 'claude.exe',
              prompt: 'x',
              role: role,
              settings: settings,
            ).environment;
        Map<String, String> codexEnv(
          AgentSettings settings, {
          String? resume,
        }) => AgentCommand.codex(
          executable: 'codex.exe',
          prompt: 'x',
          role: role,
          settings: settings,
          resumeSessionId: resume,
        ).environment;

        expect(claudeEnv(const AgentSettings()), {
          'PONYTAIL_DEFAULT_MODE': 'full',
        });
        expect(
          codexEnv(const AgentSettings(ponytail: PonytailLevel.ultra)),
          containsPair('PONYTAIL_DEFAULT_MODE', 'ultra'),
        );
        expect(
          codexEnv(
            const AgentSettings(ponytail: PonytailLevel.off),
            resume: 't',
          ),
          containsPair('PONYTAIL_DEFAULT_MODE', 'off'),
        );
      },
    );

    test('Codex prompts name the level when Ponytail is installed', () {
      String codexPrompt(
        PonytailLevel level, {
        bool installed = true,
        String? resume,
      }) => AgentCommand.codex(
        executable: 'codex.exe',
        prompt: 'Fix it',
        role: role,
        settings: AgentSettings(ponytail: level),
        resumeSessionId: resume,
        ponytailInstalled: installed,
      ).arguments.last;

      const line = 'Use the ponytail skill at level';
      expect(codexPrompt(PonytailLevel.lite), contains('$line lite.'));
      expect(
        codexPrompt(PonytailLevel.ultra, resume: 't'),
        startsWith('$line ultra.'),
      );
      expect(codexPrompt(PonytailLevel.off), isNot(contains(line)));
      expect(
        codexPrompt(PonytailLevel.full, installed: false),
        isNot(contains(line)),
      );
    });

    test('Codey and Clyde keep separate levels; models keep the level', () {
      final session = QuestSession(
        chat: ChatController(role: role),
        locator: FakeLocator(),
      )..setPonytail(AgentTool.codex, PonytailLevel.lite);
      expect(session.settingsFor(AgentTool.codex).ponytail, PonytailLevel.lite);
      expect(
        session.settingsFor(AgentTool.claude).ponytail,
        PonytailLevel.full,
      );

      session
        ..setModel(AgentTool.codex, session.modelsFor(AgentTool.codex).first)
        ..setEffort(AgentTool.codex, null);
      expect(session.settingsFor(AgentTool.codex).ponytail, PonytailLevel.lite);
    });

    test('runs get the level, and it is logged and replayed', () async {
      final store = MemoryQuestStore();
      final starter = FakeStarter(
        (exe, args) => args.contains('/usage')
            ? FakeProcess.fixture('claude_usage_report.jsonl')
            : FakeProcess.fixture('claude_success.jsonl'),
      );
      final session = QuestSession(
        chat: ChatController(role: role),
        locator: FakeLocator(),
        starter: starter.start,
        branchReader: (dir) async => 'main',
        store: store,
        ponytailDetector: () =>
            const PonytailInstall(claude: true, codex: false),
      );
      session
        ..refreshPonytail()
        ..openProject(r'C:\flutterapps\demo')
        ..chat.selectAgent(AgentTool.claude)
        ..setPonytail(AgentTool.claude, PonytailLevel.ultra);
      await session.send('Say hi');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final run = starter.started.lastWhere(
        (p) => !p.arguments.contains('/usage'),
      );
      expect(run.environment, {'PONYTAIL_DEFAULT_MODE': 'ultra'});
      expect(session.chat.stats(AgentTool.claude).ponytail, 'ultra');
      expect(
        store.load(store.quests.single.id).where((e) => e['t'] == 'run').single,
        {
          't': 'run',
          'tool': 'claude',
          'ponytail': 'ultra',
          'questGraph': false,
        },
      );

      session
        ..openProject(r'C:\flutterapps\other')
        ..openQuest(store.quests.single);
      expect(session.chat.stats(AgentTool.claude).ponytail, 'ultra');
    });

    test('a tool without Ponytail installed is logged as such', () async {
      final store = MemoryQuestStore();
      final session = QuestSession(
        chat: ChatController(role: role),
        locator: FakeLocator(),
        starter: FakeStarter(
          (exe, args) => FakeProcess.fixture('claude_success.jsonl'),
        ).start,
        branchReader: (dir) async => 'main',
        store: store,
        ponytailDetector: () =>
            const PonytailInstall(claude: false, codex: false),
      )..refreshPonytail();
      session
        ..openProject(r'C:\flutterapps\demo')
        ..chat.selectAgent(AgentTool.claude);
      await session.send('Say hi');
      expect(session.chat.stats(AgentTool.claude).ponytail, 'not installed');
    });
  });
}
