// Opt-in: does Clyde keep a step list in a real run? Uses real (small)
// Claude usage with Haiku, in a throwaway temp folder.
//   QT_PLAN=1 flutter test test/real/real_step_list_test.dart
@Tags(['real'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_run.dart';
import 'package:quest_table/agents/agent_settings.dart';
import 'package:quest_table/roles/role_config.dart';

void main() {
  test(
    'Clyde starts a multi-step task with TaskCreate',
    () async {
      final role = RoleConfig.parse(
        common: File('config/roles/_common.yaml').readAsStringSync(),
        role: File('config/roles/developer.yaml').readAsStringSync(),
      );
      final dir = Directory.systemTemp.createTempSync('qt_plan');
      addTearDown(() => dir.deleteSync(recursive: true));
      final command = AgentCommand.claude(
        executable:
            '${Platform.environment['APPDATA']}\\npm\\node_modules\\'
            '@anthropic-ai\\claude-code\\bin\\claude.exe',
        prompt:
            'Create notes/a.txt containing "alpha", then notes/b.txt '
            'containing "beta", then append "gamma" to notes/a.txt.',
        role: role,
        settings: AgentSettings(
          model: claudeModels.firstWhere((m) => (m.id ?? '').contains('haiku')),
        ),
      );
      final process = await Process.start(
        command.executable,
        command.arguments,
        workingDirectory: dir.path,
        environment: command.environment,
      );
      await process.stdin.close();
      final tools = <String>[];
      await for (final line
          in process.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        for (final m in RegExp(
          r'"type":"tool_use","id":"[^"]*","name":"([A-Za-z_]+)"',
        ).allMatches(line)) {
          tools.add(m.group(1)!);
        }
      }
      await process.exitCode;
      // ignore: avoid_print
      print('Tools in order: ${tools.join(', ')}');
      expect(tools, contains('TaskCreate'));
      expect(tools, contains('TaskUpdate'));
      const planTools = {'ToolSearch', 'TaskCreate', 'TaskUpdate', 'TaskList'};
      final firstWork = tools.indexWhere((t) => !planTools.contains(t));
      expect(firstWork, greaterThan(0), reason: 'some real work happened');
      expect(
        tools.indexOf('TaskCreate'),
        lessThan(firstWork),
        reason: 'the list comes before the first real action',
      );
    },
    skip: Platform.environment['QT_PLAN'] == null
        ? 'set QT_PLAN=1 to run'
        : false,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
