import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Account usage comes from the CLI's authenticated app-server, not a model turn.
class CodexUsage {
  CodexUsage(
    this.percent,
    this.resetsAt, {
    this.contextTokens,
    this.contextWindow,
  });
  final double? percent;
  final DateTime? resetsAt;
  final int? contextTokens;
  final int? contextWindow;

  factory CodexUsage.parse(Map<String, dynamic> result) {
    final buckets = result['rateLimitsByLimitId'];
    final limits =
        (buckets is Map ? buckets['codex'] : null) ?? result['rateLimits'];
    final windows = <Map>[];
    if (limits is Map) {
      for (final key in ['primary', 'secondary']) {
        final window = limits[key];
        if (window is Map && window['usedPercent'] is num) windows.add(window);
      }
    }
    // Show the limiting window; a depleted weekly allowance must not be hidden.
    windows.sort(
      (a, b) => (b['usedPercent'] as num).compareTo(a['usedPercent'] as num),
    );
    if (windows.isEmpty) return CodexUsage(null, null);
    final window = windows.first;
    final reset = window['resetsAt'];
    return CodexUsage(
      (window['usedPercent'] as num).toDouble(),
      reset is num
          ? DateTime.fromMillisecondsSinceEpoch(reset.toInt() * 1000)
          : null,
    );
  }
}

typedef CodexUsageReader =
    Future<CodexUsage> Function(String executable, String? threadId);

Future<CodexUsage> readCodexUsage(String executable, String? threadId) async {
  final process = await Process.start(executable, ['app-server', '--stdio']);
  final pending = <int, Completer<Map<String, dynamic>>>{};
  var nextId = 0;
  final errors = process.stderr.listen((_) {});
  final output = process.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen(
        (line) {
          try {
            final message = jsonDecode(line);
            if (message is! Map) return;
            final reply = pending.remove(message['id']);
            if (reply == null) return;
            if (message['error'] != null) {
              reply.completeError(
                StateError('Codex could not read usage. Check CLI sign-in.'),
              );
            } else if (message['result'] is Map) {
              reply.complete(
                Map<String, dynamic>.from(message['result'] as Map),
              );
            } else {
              reply.completeError(StateError('Invalid Codex usage response.'));
            }
          } on FormatException {
            /* Ignore non-protocol startup output. */
          }
        },
        onDone: () {
          for (final reply in pending.values) {
            if (!reply.isCompleted) {
              reply.completeError(StateError('Codex usage service closed.'));
            }
          }
          pending.clear();
        },
      );
  Future<Map<String, dynamic>> request(
    String method,
    Map<String, Object?> params,
  ) {
    final id = ++nextId;
    final reply = Completer<Map<String, dynamic>>();
    pending[id] = reply;
    process.stdin.writeln(
      jsonEncode({'id': id, 'method': method, 'params': params}),
    );
    return reply.future.timeout(const Duration(seconds: 20));
  }

  try {
    await request('initialize', {
      'clientInfo': {'name': 'quest_table', 'version': '1.0.0'},
    });
    process.stdin.writeln(jsonEncode({'method': 'initialized'}));
    final usage = CodexUsage.parse(
      await request('account/rateLimits/read', {}),
    );
    if (threadId == null) return usage;
    // The exec stream omits context usage. Read only this quest's saved rollout.
    try {
      final result = await request('thread/read', {
        'threadId': threadId,
        'includeTurns': false,
      });
      final path = (result['thread'] as Map?)?['path'];
      if (path is! String) return usage;
      int? tokens;
      int? window;
      await for (final line in File(
        path,
      ).openRead().transform(utf8.decoder).transform(const LineSplitter())) {
        try {
          final row = jsonDecode(line);
          if (row is! Map || row['type'] != 'event_msg') continue;
          final payload = row['payload'];
          if (payload is! Map || payload['type'] != 'token_count') continue;
          final info = payload['info'];
          if (info is! Map) continue;
          final last = info['last_token_usage'];
          final used = last is Map ? last['total_tokens'] : null;
          final size = info['model_context_window'];
          if (used is num && size is num && size > 0) {
            tokens = used.toInt();
            window = size.toInt();
          }
        } on FormatException {
          /* A running CLI may have a partial last line. */
        }
      }
      return CodexUsage(
        usage.percent,
        usage.resetsAt,
        contextTokens: tokens,
        contextWindow: window,
      );
    } on Object {
      return usage; // Account usage remains useful if history is unavailable.
    }
  } finally {
    process.kill();
    await output.cancel();
    await errors.cancel();
    try {
      await process.stdin.close();
    } on IOException {
      /* The process may already have closed its pipe. */
    }
  }
}
