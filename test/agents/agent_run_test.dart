import 'dart:io';

import 'dart:convert';
import 'package:quest_table/agents/agent_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_event.dart';
import 'package:quest_table/agents/agent_run.dart';
import 'package:quest_table/agents/tool_locator.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/roles/role_config.dart';

import '../support/fake_process.dart';

RoleConfig loadDeveloperRole() => RoleConfig.parse(
  common: File('config/roles/_common.yaml').readAsStringSync(),
  role: File('config/roles/developer.yaml').readAsStringSync(),
);

void main() {
  group('role config (config/roles/developer.yaml)', () {
    final role = loadDeveloperRole();

    test('reads name, order and per-tool tuning', () {
      expect(role.name, 'Developer');
      expect(role.order, [AgentTool.codex, AgentTool.claude]);
      final claude = role.tuningFor(AgentTool.claude);
      expect(claude.permissionMode, 'acceptEdits');
      expect(claude.allowedTools, contains('Bash(flutter *)'));
      final codex = role.tuningFor(AgentTool.codex);
      expect(codex.sandbox, 'workspace-write');
      expect(codex.reasoningEffort, 'medium');
    });

    test('combines shared rules, responsibilities and tool instructions', () {
      final claude = role.instructionsFor(AgentTool.claude);
      expect(claude, contains('STATUS: DONE'));
      expect(claude, contains('## Your role: Developer'));
      expect(claude, contains('You own the whole task'));
      expect(claude, contains('taking over from Codex'));
      expect(role.instructionsFor(AgentTool.codex), contains(r'$handoff'));
    });
  });

  group('AgentCommand', () {
    final role = loadDeveloperRole();

    test('Claude: prompt right after -p, allowed tools last, resume', () {
      final args = AgentCommand.claude(
        executable: 'claude.exe',
        prompt: 'Fix "the" bug & test',
        role: role,
        resumeSessionId: 's1',
      ).arguments;

      expect(args.first, '-p');
      expect(args[1], 'Fix "the" bug & test\n\n${AgentCommand.statusReminder}');
      expect(args, containsAllInOrder(['--output-format', 'stream-json']));
      expect(args, containsAllInOrder(['--permission-mode', 'acceptEdits']));
      expect(args, containsAllInOrder(['--resume', 's1']));
      expect(args[args.length - 2], '--allowedTools');
      expect(args.last, contains('Bash(flutter *)'));
      final system = args[args.indexOf('--append-system-prompt') + 1];
      expect(system, contains('## Your role: Developer'));
    });

    test('Codex: new run puts the role instructions in the prompt', () {
      final args = AgentCommand.codex(
        executable: 'codex.exe',
        prompt: 'Add a settings screen',
        role: role,
      ).arguments;

      expect(args.first, 'exec');
      expect(
        args,
        containsAllInOrder(['-c', 'sandbox_mode="workspace-write"']),
      );
      expect(
        args,
        containsAllInOrder(['-c', 'model_reasoning_effort="medium"']),
      );
      expect(args.last, startsWith('You are one role'));
      expect(
        args.last,
        endsWith(
          '---\n\nAdd a settings screen\n\n${AgentCommand.statusReminder}',
        ),
      );
    });

    test('Codex: resumed run passes the session id and the bare prompt', () {
      final args = AgentCommand.codex(
        executable: 'codex.exe',
        prompt: 'Now add tests',
        role: role,
        resumeSessionId: 't1',
      ).arguments;

      expect(args.take(2), ['exec', 'resume']);
      expect(args[args.length - 2], 't1');
      expect(args.last, startsWith('Now add tests'));
      expect(args.last, endsWith(AgentCommand.statusReminder));
    });

    test('a prompt starting with - is not read as an option', () {
      final args = AgentCommand.claude(
        executable: 'claude.exe',
        prompt: '--help me',
        role: role,
      ).arguments;
      expect(args[1], startsWith(' --help me'));
    });
  });

  group('AgentRun', () {
    Future<List<AgentEvent>> run(AgentTool tool, FakeProcess process) async {
      final run = await AgentRun.start(
        tool: tool,
        command: const AgentCommand('x.exe', []),
        workingDirectory: '.',
        starter: FakeStarter((_, _) => process).start,
      );
      return run.events.toList();
    }

    test('streams a captured Claude run', () async {
      final events = await run(
        AgentTool.claude,
        FakeProcess.fixture('claude_success.jsonl'),
      );
      expect(events.first, isA<SessionStarted>());
      expect((events.last as RunFinished).text, 'hi');
      expect(events.whereType<RunFinished>(), hasLength(1));
    });

    test('streams a captured Codex usage-limit run', () async {
      final events = await run(
        AgentTool.codex,
        FakeProcess.fixture('codex_usage_limit.jsonl', exitCode: 1),
      );
      expect(events.whereType<RateLimitStatus>().single.isLimited, isTrue);
      expect((events.last as RunFinished).isError, isTrue);
    });

    test('a process that exits without a result still finishes', () async {
      final events = await run(
        AgentTool.claude,
        FakeProcess(stderrText: 'error: unknown option\n', exitCode: 2),
      );
      final finished = events.single as RunFinished;
      expect(finished.isError, isTrue);
      expect(finished.text, 'error: unknown option');
    });

    test('stop kills the process and finishes the stream', () async {
      final process = FakeProcess(
        stdoutLines: ['{"type":"thread.started","thread_id":"t1"}'],
        runUntilKilled: true,
      );
      final run = await AgentRun.start(
        tool: AgentTool.codex,
        command: const AgentCommand('x.exe', []),
        workingDirectory: '.',
        starter: FakeStarter((_, _) => process).start,
      );
      final events = run.events.toList();
      await Future<void>.delayed(Duration.zero);
      run.stop();

      final finished = (await events).last as RunFinished;
      expect(process.killed, isTrue);
      expect(finished.isError, isTrue);
      expect(finished.text, 'Stopped.');
    });
  });

  group('codexPathFromConfig', () {
    test('reads single- and double-quoted paths', () {
      expect(
        codexPathFromConfig(r"CODEX_CLI_PATH = 'C:\Program Files\x\codex.exe'"),
        r'C:\Program Files\x\codex.exe',
      );
      expect(
        codexPathFromConfig(r'CODEX_CLI_PATH = "C:\\Apps\\codex.exe"'),
        r'C:\Apps\codex.exe',
      );
      expect(codexPathFromConfig('model = "x"'), isNull);
    });

    test('locator returns null without the environment it needs', () {
      final locator = ToolLocator(environment: const {});
      expect(locator.claude(), isNull);
      expect(locator.codex(), isNull);
    });
  });

  group('model, effort and access', () {
    final role = loadDeveloperRole();
    const opus = ModelOption(id: 'claude-opus-5-5', label: 'Opus 5.5');
    const sol = ModelOption(id: 'gpt-6.1-sol', label: 'GPT-6.1-Sol');

    List<String> claude({
      AgentSettings settings = const AgentSettings(),
      AccessLevel access = AccessLevel.approveForMe,
    }) => AgentCommand.claude(
      executable: 'claude.exe',
      prompt: 'x',
      role: role,
      settings: settings,
      access: access,
    ).arguments;

    List<String> codex({
      AgentSettings settings = const AgentSettings(),
      AccessLevel access = AccessLevel.approveForMe,
      String? resume,
    }) => AgentCommand.codex(
      executable: 'codex.exe',
      prompt: 'x',
      role: role,
      settings: settings,
      access: access,
      resumeSessionId: resume,
    ).arguments;

    test('Claude gets --model and --effort only when chosen', () {
      expect(claude(), isNot(contains('--model')));
      expect(claude(), isNot(contains('--effort')));
      final args = claude(
        settings: const AgentSettings(model: opus, effort: 'high'),
      );
      expect(args, containsAllInOrder(['--model', 'claude-opus-5-5']));
      expect(args, containsAllInOrder(['--effort', 'high']));
      // --allowedTools must stay last.
      expect(args[args.length - 2], '--allowedTools');
    });

    test('Claude access levels', () {
      final readOnly = claude(access: AccessLevel.readOnly);
      expect(readOnly, containsAllInOrder(['--permission-mode', 'default']));
      expect(
        readOnly.last,
        'Read,Glob,Grep,TaskCreate,TaskUpdate,TaskList,ToolSearch',
      );

      final full = claude(access: AccessLevel.fullAccess);
      expect(
        full,
        containsAllInOrder(['--permission-mode', 'bypassPermissions']),
      );
      expect(full, isNot(contains('--allowedTools')));
    });

    test('Codex gets -m and its effort replaces the role default', () {
      final args = codex(
        settings: const AgentSettings(model: sol, effort: 'xhigh'),
      );
      expect(args, containsAllInOrder(['-m', 'gpt-6.1-sol']));
      expect(args, contains('model_reasoning_effort="xhigh"'));
      expect(args, isNot(contains('model_reasoning_effort="medium"')));
      // Resumed runs too.
      expect(
        codex(
          settings: const AgentSettings(model: sol),
          resume: 't1',
        ),
        containsAllInOrder(['resume', '-m', 'gpt-6.1-sol']),
      );
    });

    test('Codex access levels', () {
      expect(
        codex(access: AccessLevel.readOnly),
        contains('sandbox_mode="read-only"'),
      );
      final full = codex(access: AccessLevel.fullAccess);
      expect(full, contains('--dangerously-bypass-approvals-and-sandbox'));
      expect(full.where((a) => a.startsWith('sandbox_mode')), isEmpty);
    });

    test("Codex's model list comes from its cache file", () {
      final models = codexModelsFromCache('''
        {"models": [
          {"slug": "b", "display_name": "B", "visibility": "list", "priority": 2,
           "supported_reasoning_levels": [{"effort": "low"}],
           "default_reasoning_level": "low"},
          {"slug": "hidden", "visibility": "hide", "priority": 1},
          {"slug": "a", "display_name": "A", "visibility": "list", "priority": 1,
           "supported_reasoning_levels": [{"effort": "low"}, {"effort": "max"}]}
        ]}
      ''');
      expect(models.map((m) => m.label), ['Default', 'A', 'B']);
      expect(models.first.id, isNull);
      expect(models[1].efforts, ['low', 'max']);
      expect(models[2].defaultEffort, 'low');
      // No or broken cache: just the default.
      expect(codexModelsFromCache(null).single.label, 'Default');
      expect(codexModelsFromCache('{oops').single.label, 'Default');
    });

    test('effort labels', () {
      expect(effortLabel('xhigh'), 'Extra high');
      expect(effortLabel('medium'), 'Medium');
    });
  });

  test('runs without a reported duration get a measured one', () async {
    final run = await AgentRun.start(
      tool: AgentTool.codex,
      command: const AgentCommand('x.exe', []),
      workingDirectory: '.',
      starter: FakeStarter(
        (_, _) => FakeProcess.fixture('codex_usage_limit.jsonl', exitCode: 1),
      ).start,
    );
    final finished = (await run.events.toList()).last as RunFinished;
    expect(finished.durationMs, isNotNull);
    expect(finished.durationMs, greaterThanOrEqualTo(0));
  });

  group('Quest Graph in the commands', () {
    final role = loadDeveloperRole();
    final url = Uri.parse('http://127.0.0.1:5123/mcp/secret');

    test('Claude gets an HTTP MCP config, the hint, and permission', () {
      final args = AgentCommand.claude(
        executable: 'claude.exe',
        prompt: 'x',
        role: role,
        questGraph: url,
      ).arguments;
      final config = jsonDecode(args[args.indexOf('--mcp-config') + 1]) as Map;
      expect(config, {
        'mcpServers': {
          'quest_graph': {'type': 'http', 'url': '$url'},
        },
      });
      final system = args[args.indexOf('--append-system-prompt') + 1];
      expect(system, contains('quest_context'));
      expect(args.last.split(','), contains('mcp__quest_graph'));

      // Read-only access still allows the read-only Quest Graph tools.
      final readOnly = AgentCommand.claude(
        executable: 'claude.exe',
        prompt: 'x',
        role: role,
        questGraph: url,
        access: AccessLevel.readOnly,
      ).arguments;
      expect(
        readOnly.last,
        'Read,Glob,Grep,TaskCreate,TaskUpdate,TaskList,ToolSearch,mcp__quest_graph',
      );
    });

    test('Codex gets the server URL and the hint', () {
      final args = AgentCommand.codex(
        executable: 'codex.exe',
        prompt: 'x',
        role: role,
        questGraph: url,
      ).arguments;
      expect(args, contains('mcp_servers.quest_graph.url="$url"'));
      expect(args.last, contains('quest_context'));
      final resumed = AgentCommand.codex(
        executable: 'codex.exe',
        prompt: 'x',
        role: role,
        questGraph: url,
        resumeSessionId: 't1',
      ).arguments;
      expect(resumed, contains('mcp_servers.quest_graph.url="$url"'));
    });

    test('without Quest Graph nothing is added', () {
      final claude = AgentCommand.claude(
        executable: 'claude.exe',
        prompt: 'x',
        role: role,
      ).arguments;
      expect(claude, isNot(contains('--mcp-config')));
      expect(claude.join(' '), isNot(contains('quest_graph')));
      final codex = AgentCommand.codex(
        executable: 'codex.exe',
        prompt: 'x',
        role: role,
      ).arguments;
      expect(codex.join(' '), isNot(contains('quest_graph')));
    });
  });
}
