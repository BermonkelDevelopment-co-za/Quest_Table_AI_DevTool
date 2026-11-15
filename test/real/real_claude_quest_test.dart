// Runs one real Claude Code quest through QuestSession. It uses real tokens,
// so it only runs when asked:
//
//   QT_REAL=1 flutter test test/real
//
// Needs the Claude Code CLI installed with npm and logged in.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/status_line.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/roles/role_config.dart';

void main() {
  final enabled = Platform.environment['QT_REAL'] == '1';

  test(
    'a real Claude quest creates a file and ends with STATUS: DONE',
    () async {
      final project = Directory.systemTemp.createTempSync('quest_table_real_');
      addTearDown(() => project.deleteSync(recursive: true));
      Process.runSync('git', ['init', '-q'], workingDirectory: project.path);

      final role = RoleConfig.parse(
        common: File('config/roles/_common.yaml').readAsStringSync(),
        role: File('config/roles/developer.yaml').readAsStringSync(),
      );
      final chat = ChatController(role: role.name);
      final session = QuestSession(chat: chat, role: role)
        ..openProject(project.path);
      chat.selectAgent(AgentTool.claude);

      await session.send(
        'Create a file called hello.txt containing exactly the text: hi. '
        'Do nothing else.',
      );
      // Let the usage refresh after the run finish too.
      await Future<void>.delayed(const Duration(seconds: 15));

      for (final item in chat.items) {
        stdout.writeln(switch (item) {
          UserPrompt(:final text) => 'PROMPT  $text',
          AgentReply(:final text) => 'REPLY   ${text.replaceAll('\n', ' | ')}',
          StepGroup(:final steps) =>
            'STEPS   ${steps.map((s) => '${s.use.name}${s.failed ? ' (failed)' : ''}').join(', ')}',
          RunSummary() =>
            'SUMMARY error=${item.isError} status=${item.status} '
                'tokens=${item.usage.total} ${item.errorText ?? ''}',
          SystemNote(:final text) => 'NOTE    $text',
          HandoverNote() => 'HANDOVER',
        });
      }
      stdout.writeln('USAGE   Claude ${chat.usagePercent(AgentTool.claude)}%');

      final summary = chat.items.whereType<RunSummary>().last;
      expect(summary.isError, isFalse);
      expect(summary.status, RoleStatus.done);
      expect(
        File(
          '${project.path}${Platform.pathSeparator}hello.txt',
        ).readAsStringSync().trim(),
        'hi',
      );
      expect(chat.usagePercent(AgentTool.claude), isNotNull);
    },
    skip: enabled ? false : 'Set QT_REAL=1 to run against the real Claude CLI',
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
