// Checks that the real Claude Code CLI connects to Quest Graph's MCP server.
// Uses `/usage`, which runs locally (no model tokens); Claude Code still
// connects its MCP servers at start-up and reports them. Opt-in:
//
//   QT_MCP=1 flutter test test/real/mcp_connect_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_run.dart';
import 'package:quest_table/agents/tool_locator.dart';
import 'package:quest_table/graph/mcp_server.dart';
import 'package:quest_table/graph/quest_graph.dart';

void main() {
  test(
    'Claude Code connects to Quest Graph',
    () async {
      final store = Directory.systemTemp.createTempSync('qt_mcp_real_');
      final graph = QuestGraph(
        root: Directory.current.path,
        dbPath: QuestGraph.dbPathFor(Directory.current.path, store.path),
      );
      await graph.refresh();
      final server = QuestGraphMcpServer(graph: graph);
      await server.start();
      addTearDown(() async {
        await server.close();
        graph.dispose();
        store.deleteSync(recursive: true);
      });

      final claude = ToolLocator().claude();
      expect(claude, isNotNull, reason: 'Claude Code CLI not found');
      final usage = AgentCommand.claudeUsage(claude!);
      final command = AgentCommand(claude, [
        ...usage.arguments,
        '--mcp-config',
        '{"mcpServers":{"quest_graph":{"type":"http","url":"${server.url}"}}}',
      ]);
      final raw = <String>[];
      final process = await Process.start(
        command.executable,
        command.arguments,
        workingDirectory: Directory.current.path,
      );
      await process.stdin.close();
      await process.stdout
          .transform(const SystemEncoding().decoder)
          .forEach(raw.add);
      await process.exitCode;

      final init = raw
          .join()
          .split('\n')
          .firstWhere((line) => line.contains('"subtype":"init"'));
      stdout.writeln(
        'init mcp_servers: ${RegExp(r'"mcp_servers":\[[^\]]*\]').firstMatch(init)?.group(0)}',
      );
      expect(init, contains('"name":"quest_graph"'));
      expect(init, contains('"status":"connected"'));
      // The tools are offered to the model, not just connected.
      expect(init, contains('"mcp__quest_graph__quest_context"'));
      expect(init, contains('"mcp__quest_graph__quest_search"'));
      expect(init, contains('"mcp__quest_graph__quest_changes"'));
    },
    skip: Platform.environment['QT_MCP'] == '1' ? false : 'Set QT_MCP=1',
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
