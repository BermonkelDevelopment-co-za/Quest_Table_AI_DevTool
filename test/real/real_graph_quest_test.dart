// One real, read-only Clyde quest on this project with Quest Graph on, run
// through QuestSession like the app does. Uses real Claude tokens. Opt-in:
//
//   QT_GRAPH_QUEST=1 flutter test test/real/real_graph_quest_test.dart
//
// Add QT_GRAPH_OFF=1 to run the same quest with Quest Graph switched off.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_settings.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/graph/quest_graph.dart';
import 'package:quest_table/roles/role_config.dart';

void main() {
  test(
    'a real read-only Clyde quest with Quest Graph',
    () async {
      final graphOn = Platform.environment['QT_GRAPH_OFF'] != '1';
      final store = Directory.systemTemp.createTempSync('qt_graph_quest_');
      final role = RoleConfig.parse(
        common: File('config/roles/_common.yaml').readAsStringSync(),
        role: File('config/roles/developer.yaml').readAsStringSync(),
      );
      final session = QuestSession(
        chat: ChatController(role: role),
        graphFactory: (dir) => QuestGraph(
          root: dir,
          dbPath: QuestGraph.dbPathFor(dir, store.path),
        ),
      )..autoHandover = false; // nothing gets handed over or committed
      addTearDown(() {
        session.dispose();
        store.deleteSync(recursive: true);
      });

      session
        ..openProject(Directory.current.path)
        ..setAccess(AccessLevel.readOnly)
        ..setQuestGraph(AgentTool.claude, graphOn)
        ..chat.selectAgent(AgentTool.claude);
      await session.graph!.refresh();
      for (var i = 0; i < 50 && session.questGraphUrl == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }

      await session.send(
        'Where does Quest Table decide to hand a quest over to the other '
        'agent automatically? Name the file and the functions involved, in a '
        'few sentences. Do not change anything.',
      );

      final stats = session.chat.stats(AgentTool.claude);
      stdout.writeln('--- Quest Graph ${graphOn ? 'ON' : 'OFF'} ---');
      for (final item in session.chat.items) {
        if (item is StepGroup) {
          for (final step in item.steps) {
            stdout.writeln(
              'TOOL  ${step.use.name} ${step.use.input.values.join(' ').replaceAll('\n', ' ')}',
            );
          }
        }
        if (item is AgentReply) {
          stdout.writeln('REPLY ${item.text.replaceAll('\n', ' | ')}');
        }
        if (item is RunSummary) {
          stdout.writeln('END   error=${item.isError} status=${item.status}');
        }
      }
      stdout.writeln(
        'METRICS tokens=${stats.totalTokens} (new ${stats.inputTokens}, '
        'cached ${stats.cachedTokens}, out ${stats.outputTokens}) '
        'toolCalls=${stats.toolCalls} graphCalls=${stats.graphCalls} '
        'time=${stats.durationMs} ms',
      );
      expect(stats.runs, 1);
    },
    skip: Platform.environment['QT_GRAPH_QUEST'] == '1'
        ? false
        : 'Set QT_GRAPH_QUEST=1 (uses real Claude tokens)',
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
