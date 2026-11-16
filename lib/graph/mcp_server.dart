import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../handoff/git_tools.dart';
import 'graph_index.dart';
import 'quest_graph.dart';

/// Quest Graph as a local MCP server, hosted inside Quest Table over HTTP
/// (MCP "streamable HTTP" transport, plain JSON replies). Codey and Clyde get
/// its URL for their runs and can ask it where things are instead of
/// searching the project themselves.
///
/// Read-only. Listens on 127.0.0.1 only, under a random secret path, and
/// refuses requests from web pages (Origin header).
class QuestGraphMcpServer {
  QuestGraphMcpServer({required this.graph, GitRunner? git})
    : _git = git ?? runGit;

  final QuestGraph graph;
  final GitRunner _git;

  /// The server's name in the agents' config; tools appear to Claude as
  /// `mcp__quest_graph__<tool>`.
  static const name = 'quest_graph';

  /// Tool output is cut to about this many characters (~4,000 tokens).
  static const budgetChars = 16000;

  HttpServer? _server;
  final String _secret = _randomSecret();

  /// Where agents connect, once [start]ed.
  Uri? get url {
    final server = _server;
    return server == null
        ? null
        : Uri.parse('http://127.0.0.1:${server.port}/mcp/$_secret');
  }

  Future<void> start() async {
    if (_server != null) return;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen((request) => unawaited(_handle(request)));
  }

  Future<void> close() async {
    await _server?.close(force: true);
    _server = null;
  }

  static String _randomSecret() {
    final random = Random.secure();
    return List.generate(
      24,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      if (request.uri.path != '/mcp/$_secret') {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      if (request.headers.value('origin') case final origin?
          when !const {
            'localhost',
            '127.0.0.1',
          }.contains(Uri.tryParse(origin)?.host)) {
        response.statusCode = HttpStatus.forbidden;
        return;
      }
      if (request.method != 'POST') {
        // No server-to-client stream: every reply comes with its request.
        response.statusCode = HttpStatus.methodNotAllowed;
        return;
      }

      final body = await utf8.decodeStream(request);
      final Object? message;
      try {
        message = jsonDecode(body);
      } on FormatException {
        _json(response, _error(null, -32700, 'Parse error'));
        return;
      }
      final replies = [
        if (message is List)
          for (final m in message) ?await _reply(m)
        else
          ?await _reply(message),
      ];
      if (replies.isEmpty) {
        response.statusCode = HttpStatus.accepted; // notifications only
      } else {
        _json(response, message is List ? replies : replies.single);
      }
    } finally {
      await response.close();
    }
  }

  void _json(HttpResponse response, Object? value) {
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(value));
  }

  /// Answers one JSON-RPC message; null for notifications.
  Future<Map<String, Object?>?> _reply(Object? message) async {
    if (message is! Map) return _error(null, -32600, 'Invalid request');
    final id = message['id'];
    final method = message['method'];
    final params = message['params'] is Map ? message['params'] as Map : {};
    if (id == null) return null; // a notification, e.g. initialized

    Map<String, Object?> result(Object? value) => {
      'jsonrpc': '2.0',
      'id': id,
      'result': value,
    };

    switch (method) {
      case 'initialize':
        return result({
          'protocolVersion': params['protocolVersion'] ?? '2025-06-18',
          'capabilities': {
            'tools': {'listChanged': false},
          },
          'serverInfo': {'name': 'quest-graph', 'version': '0.1.0'},
          'instructions':
              "Quest Graph indexes this project. Call quest_context with "
              'the task first to find where to start, then read only the '
              'files you need.',
        });
      case 'ping':
        return result({});
      case 'tools/list':
        return result({'tools': _tools});
      case 'tools/call':
        final args = params['arguments'] is Map
            ? params['arguments'] as Map
            : const {};
        try {
          final text = await _call('${params['name']}', args);
          return result({
            'content': [
              {'type': 'text', 'text': _cut(text)},
            ],
            'isError': false,
          });
        } on ArgumentError catch (error) {
          return result({
            'content': [
              {'type': 'text', 'text': '${error.message}'},
            ],
            'isError': true,
          });
        }
      default:
        return _error(id, -32601, 'Method not found: $method');
    }
  }

  static Map<String, Object?> _error(Object? id, int code, String message) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };

  static const _tools = [
    {
      'name': 'quest_context',
      'description':
          'Start here. Give the task in your own words; returns the project '
          'files most related to it, with the matching lines, plus the '
          "current uncommitted changes. Read-only.",
      'inputSchema': {
        'type': 'object',
        'properties': {
          'task': {'type': 'string', 'description': 'What you are about to do'},
          'limit': {'type': 'integer', 'minimum': 1, 'maximum': 20},
        },
        'required': ['task'],
      },
    },
    {
      'name': 'quest_search',
      'description':
          'Exact search of file paths and contents: every word must match, '
          'as a prefix (auth finds AuthService). Read-only.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'query': {'type': 'string'},
          'limit': {'type': 'integer', 'minimum': 1, 'maximum': 30},
        },
        'required': ['query'],
      },
    },
    {
      'name': 'quest_changes',
      'description':
          'The git state of the project: changed files, a diff summary '
          'and the last commits. Read-only.',
      'inputSchema': {'type': 'object', 'properties': <String, Object?>{}},
    },
  ];

  Future<String> _call(String tool, Map<dynamic, dynamic> args) async {
    int limit(int fallback, int max) {
      final value = args['limit'];
      return value is num ? value.toInt().clamp(1, max) : fallback;
    }

    String text(String key) {
      final value = args[key];
      if (value is! String || value.trim().isEmpty) {
        throw ArgumentError('"$key" is required.');
      }
      return value;
    }

    switch (tool) {
      case 'quest_context':
        final task = text('task');
        final hits = await graph.searchAny(task, limit: limit(8, 20));
        final changes = await _git(graph.root, ['status', '--short']);
        return [
          'Files related to: $task',
          if (hits.isEmpty) '(no matches; try quest_search with exact names)',
          ..._formatHits(hits),
          '',
          'Uncommitted changes (git status --short):',
          changes.ok && changes.output.trim().isNotEmpty
              ? changes.output
              : '(none)',
          '',
          'Read the files you need; use quest_search for exact names.',
        ].join('\n');
      case 'quest_search':
        final hits = await graph.search(text('query'), limit: limit(10, 30));
        return hits.isEmpty ? 'No matches.' : _formatHits(hits).join('\n');
      case 'quest_changes':
        final status = await _git(graph.root, ['status', '--short']);
        var diff = await _git(graph.root, ['diff', 'HEAD', '--stat']);
        if (!diff.ok) diff = await _git(graph.root, ['diff', '--stat']);
        final log = await _git(graph.root, ['log', '--oneline', '-5']);
        if (!status.ok) return 'This project is not a git repository.';
        return [
          'Changed files:',
          status.output.trim().isEmpty ? '(none)' : status.output,
          '',
          'Diff summary:',
          diff.ok && diff.output.trim().isNotEmpty ? diff.output : '(none)',
          '',
          'Last commits:',
          log.ok ? log.output : '(none)',
        ].join('\n');
      default:
        throw ArgumentError('Unknown tool: $tool');
    }
  }

  static List<String> _formatHits(List<SearchHit> hits) => [
    for (final (i, hit) in hits.indexed)
      '${i + 1}. ${hit.path}\n   ${hit.snippet.replaceAll(RegExp(r'\s+'), ' ')}',
  ];

  static String _cut(String text) => text.length <= budgetChars
      ? text
      : '${text.substring(0, budgetChars)}\n… (cut to stay small)';
}
