import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/graph/mcp_server.dart';
import 'package:quest_table/graph/quest_graph.dart';
import 'package:quest_table/handoff/git_tools.dart';

void main() {
  late Directory project;
  late Directory store;
  late QuestGraph graph;
  late QuestGraphMcpServer server;
  final client = HttpClient();

  setUp(() async {
    project = Directory.systemTemp.createTempSync('qt_mcp_project_');
    store = Directory.systemTemp.createTempSync('qt_mcp_store_');
    File('${project.path}/lib/auth_service.dart')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        'class AuthService { Future<void> login() async {} }',
      );
    File('${project.path}/lib/login_screen.dart').writeAsStringSync(
      'class LoginScreen { void handleLogin() => AuthService().login(); }',
    );
    File('${project.path}/README.md').writeAsStringSync('Pigeon pedigrees.');
    graph = QuestGraph(
      root: project.path,
      dbPath: QuestGraph.dbPathFor(project.path, store.path),
    );
    await graph.refresh();
    server = QuestGraphMcpServer(
      graph: graph,
      git: (dir, args) async => switch (args.first) {
        'status' => const GitResult(0, ' M lib/login_screen.dart'),
        'diff' => const GitResult(0, ' lib/login_screen.dart | 2 +-'),
        'log' => const GitResult(0, 'abc1234 feat: login'),
        _ => const GitResult(0, ''),
      },
    );
    await server.start();
  });

  tearDown(() async {
    await server.close();
    graph.dispose();
    project.deleteSync(recursive: true);
    store.deleteSync(recursive: true);
  });

  /// Sends [body] like an MCP client; returns (status, decoded JSON or null).
  Future<(int, Object?)> post(
    Object? body, {
    Uri? url,
    String method = 'POST',
    String? origin,
  }) async {
    final request = await client.openUrl(method, url ?? server.url!);
    request.headers
      ..contentType = ContentType.json
      ..set('accept', 'application/json, text/event-stream');
    if (origin != null) request.headers.set('origin', origin);
    if (body != null) request.write(jsonEncode(body));
    final response = await request.close();
    final text = await utf8.decodeStream(response);
    return (response.statusCode, text.isEmpty ? null : jsonDecode(text));
  }

  Future<Map<String, dynamic>> call(
    String tool,
    Map<String, Object?> args,
  ) async {
    final (_, json) = await post({
      'jsonrpc': '2.0',
      'id': 7,
      'method': 'tools/call',
      'params': {'name': tool, 'arguments': args},
    });
    return (json! as Map<String, dynamic>)['result'] as Map<String, dynamic>;
  }

  String textOf(Map<String, dynamic> result) =>
      ((result['content'] as List).single as Map)['text'] as String;

  test('listens on localhost under a secret path', () {
    final url = server.url!;
    expect(url.host, '127.0.0.1');
    expect(url.path, matches(RegExp(r'^/mcp/[0-9a-f]{48}$')));
  });

  test('initializes like an MCP server', () async {
    final (status, json) = await post({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
      'params': {
        'protocolVersion': '2025-06-18',
        'capabilities': <String, Object?>{},
        'clientInfo': {'name': 'test', 'version': '1'},
      },
    });
    expect(status, 200);
    final result = (json! as Map)['result'] as Map;
    expect(result['protocolVersion'], '2025-06-18');
    expect((result['capabilities'] as Map).containsKey('tools'), isTrue);
    expect((result['serverInfo'] as Map)['name'], 'quest-graph');

    // The "initialized" notification gets 202 and no body.
    final (noteStatus, noteBody) = await post({
      'jsonrpc': '2.0',
      'method': 'notifications/initialized',
    });
    expect(noteStatus, 202);
    expect(noteBody, isNull);
  });

  test('lists its three read-only tools', () async {
    final (_, json) = await post({
      'jsonrpc': '2.0',
      'id': 2,
      'method': 'tools/list',
    });
    final tools = ((json! as Map)['result'] as Map)['tools'] as List;
    expect(tools.map((t) => (t as Map)['name']), [
      'quest_context',
      'quest_search',
      'quest_changes',
    ]);
  });

  test('quest_context finds the files for a task, with git changes', () async {
    final result = await call('quest_context', {
      'task': 'Fix the login redirect after authentication',
    });
    expect(result['isError'], isFalse);
    final text = textOf(result);
    expect(text, contains('lib/login_screen.dart'));
    expect(text, contains('lib/auth_service.dart'));
    expect(text, isNot(contains('README.md')));
    expect(text, contains(' M lib/login_screen.dart'));
  });

  test('quest_search and quest_changes', () async {
    final search = textOf(await call('quest_search', {'query': 'handleLogin'}));
    expect(search, contains('lib/login_screen.dart'));
    expect(textOf(await call('quest_search', {'query': 'zzz'})), 'No matches.');

    final changes = textOf(await call('quest_changes', {}));
    expect(changes, contains(' M lib/login_screen.dart'));
    expect(changes, contains('abc1234 feat: login'));
  });

  test('bad calls are errors, not crashes', () async {
    final missing = await call('quest_search', {});
    expect(missing['isError'], isTrue);
    expect(textOf(missing), contains('"query" is required'));

    final (_, json) = await post({
      'jsonrpc': '2.0',
      'id': 3,
      'method': 'resources/list',
    });
    expect(((json! as Map)['error'] as Map)['code'], -32601);
  });

  test('refuses other paths, GET streams and web pages', () async {
    final wrong = server.url!.replace(path: '/mcp/guess');
    expect((await post({'id': 1}, url: wrong)).$1, 404);
    expect((await post(null, method: 'GET')).$1, 405);
    expect(
      (await post({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'ping',
      }, origin: 'https://evil-localhost.com')).$1,
      403,
    );
    expect(
      (await post({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'ping',
      }, origin: 'http://localhost:3000')).$1,
      200,
    );
  });
}
