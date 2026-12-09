import 'dart:convert';

import '../agent_event.dart';

/// Parses the output of `codex exec --json <prompt>`, one JSON object per line.
///
/// Verified against real output: `thread.started`, `turn.started`, `error`,
/// `turn.failed` (see test/fixtures/codex_usage_limit.jsonl).
/// Not yet seen in real output, built from the event and field names in the
/// installed Codex binary: `item.started`/`item.completed` with
/// `agent_message`, `command_execution`, `file_change`, and `turn.completed`
/// with `usage`. Re-check against a captured successful run.
///
/// Codex has no single final "result" event with the reply text, so this
/// parser keeps state across lines. Use one instance per run.
class CodexStreamParser {
  CodexStreamParser();

  String? _threadId;
  String _lastMessage = '';
  String? _errorMessage;
  bool _reportedLimit = false;

  List<AgentEvent> parseLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return const [];

    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return const [];
    }
    if (decoded is! Map<String, dynamic>) return const [];

    return switch (decoded['type']) {
      'thread.started' => _threadStarted(decoded),
      'item.started' => _itemStarted(_item(decoded)),
      'item.updated' => _todoList(_item(decoded)),
      'item.completed' => _itemCompleted(_item(decoded)),
      'error' => _error(decoded),
      'turn.completed' => [_turnCompleted(decoded)],
      'turn.failed' => _turnFailed(decoded),
      _ => const [],
    };
  }

  List<AgentEvent> _threadStarted(Map<String, dynamic> json) {
    final threadId = _string(json['thread_id']);
    if (threadId == null) return const [];
    _threadId = threadId;
    return [SessionStarted(sessionId: threadId)];
  }

  /// A command shows up as soon as it starts, so the chat can show it running.
  List<AgentEvent> _itemStarted(Map<String, dynamic> item) =>
      switch (item['type']) {
        'command_execution' => [_commandToolUse(item)],
        'mcp_tool_call' => [_mcpToolUse(item)],
        'todo_list' => _todoList(item),
        _ => const [],
      };

  /// Codex's plan (`todo_list`, items of `{text, completed}`), as a tool use
  /// the chat turns into its step list. Shape from the binary, not yet seen
  /// in a captured run.
  List<AgentEvent> _todoList(Map<String, dynamic> item) {
    if (item['type'] != 'todo_list') return const [];
    final items = item['items'];
    return [
      ToolUse(
        id: _string(item['id']) ?? 'todo_list',
        name: 'todo_list',
        input: {'items': items is List ? items : const []},
      ),
    ];
  }

  /// An MCP tool call, named like Claude's (`mcp__<server>__<tool>`) so both
  /// tools' calls count the same way. Field names (`server`, `tool`,
  /// `arguments`, `result`, `error`) are from the binary, not yet seen in a
  /// captured run.
  ToolUse _mcpToolUse(Map<String, dynamic> item) {
    final arguments = item['arguments'];
    return ToolUse(
      id: _string(item['id']) ?? '',
      name:
          'mcp__${_string(item['server']) ?? 'mcp'}__'
          '${_string(item['tool']) ?? 'tool'}',
      input: arguments is Map<String, dynamic> ? arguments : const {},
    );
  }

  List<AgentEvent> _itemCompleted(Map<String, dynamic> item) {
    final id = _string(item['id']) ?? '';
    switch (item['type']) {
      case 'todo_list':
        return _todoList(item);
      case 'agent_message':
        final text = _string(item['text']);
        if (text == null || text.isEmpty) return const [];
        _lastMessage = text;
        return [AssistantText(text)];
      case 'command_execution':
        final exitCode = item['exit_code'];
        return [
          ToolResult(
            toolUseId: id,
            content: _string(item['aggregated_output']) ?? '',
            isError:
                (exitCode is num && exitCode != 0) ||
                item['status'] == 'failed' ||
                item['status'] == 'declined',
          ),
        ];
      case 'mcp_tool_call':
        final error = item['error'];
        final result = item['result'];
        return [
          ToolResult(
            toolUseId: id,
            content: error != null
                ? '$error'
                : result is String
                ? result
                : result == null
                ? ''
                : jsonEncode(result),
            isError: error != null || item['status'] == 'failed',
          ),
        ];
      case 'file_change':
        final changes = item['changes'];
        return [
          ToolUse(
            id: id,
            name: 'file_change',
            input: {'changes': changes is List ? changes : const []},
          ),
          ToolResult(
            toolUseId: id,
            content: item['status'] == 'failed' ? 'Patch failed.' : '',
            isError: item['status'] == 'failed',
          ),
        ];
      default:
        return const [];
    }
  }

  ToolUse _commandToolUse(Map<String, dynamic> item) => ToolUse(
    id: _string(item['id']) ?? '',
    name: 'command',
    input: {'command': _string(item['command']) ?? ''},
  );

  /// Remembers the message so [_turnFailed] can report it. A usage-limit error
  /// also produces a [RateLimitStatus] so the app can hand over to Claude.
  List<AgentEvent> _error(Map<String, dynamic> json) {
    final message = _string(json['message']) ?? '';
    _errorMessage = message;
    return _limit(message);
  }

  List<AgentEvent> _limit(String message) {
    if (_reportedLimit || !isCodexUsageLimitMessage(message)) return const [];
    _reportedLimit = true;
    return [
      RateLimitStatus(
        status: 'rejected',
        resetsAt: parseCodexRetryAt(message),
        windowType: 'usage_limit',
      ),
    ];
  }

  RunFinished _turnCompleted(Map<String, dynamic> json) {
    final usage = json['usage'];
    return RunFinished(
      isError: false,
      text: _lastMessage,
      usage: usage is Map<String, dynamic> ? _usage(usage) : TokenUsage.zero,
      sessionId: _threadId,
    );
  }

  List<AgentEvent> _turnFailed(Map<String, dynamic> json) {
    final error = json['error'];
    final message =
        (error is Map<String, dynamic> ? _string(error['message']) : null) ??
        _errorMessage ??
        'Codex turn failed';
    return [
      ..._limit(message),
      RunFinished(
        isError: true,
        text: message,
        usage: TokenUsage.zero,
        sessionId: _threadId,
      ),
    ];
  }

  /// Assumes OpenAI's convention that `input_tokens` includes the cached
  /// tokens, so fresh input = input - cached. Unverified for Codex.
  TokenUsage _usage(Map<String, dynamic> json) {
    final input = _int(json['input_tokens']);
    final cached = _int(json['cached_input_tokens']);
    return TokenUsage(
      inputTokens: (input - cached).clamp(0, input),
      outputTokens: _int(json['output_tokens']),
      cacheReadTokens: cached,
      cacheWriteTokens: _int(json['cache_write_input_tokens']),
    );
  }

  Map<String, dynamic> _item(Map<String, dynamic> json) {
    final item = json['item'];
    return item is Map<String, dynamic> ? item : const {};
  }

  static String? _string(Object? value) => value is String ? value : null;

  static int _int(Object? value) => value is num ? value.toInt() : 0;
}

/// True for Codex's "You've hit your usage limit" error.
bool isCodexUsageLimitMessage(String message) =>
    message.toLowerCase().contains('usage limit');

final _retryAt = RegExp(
  r'try again at ([A-Za-z]{3})[a-z]* (\d{1,2})(?:st|nd|rd|th)?,? (\d{4}),? '
  r'(\d{1,2}):(\d{2}) ?([AP]M)',
  caseSensitive: false,
);

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, //
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

/// Reads the reset time from a usage-limit message such as
/// "... try again at Nov 16th, 2026 12:26 AM." as local time.
/// Returns null when the message has no recognisable time.
DateTime? parseCodexRetryAt(String message) {
  final match = _retryAt.firstMatch(message);
  if (match == null) return null;

  final month = _months[match.group(1)!.toLowerCase()];
  if (month == null) return null;

  var hour = int.parse(match.group(4)!) % 12;
  if (match.group(6)!.toUpperCase() == 'PM') hour += 12;

  return DateTime(
    int.parse(match.group(3)!),
    month,
    int.parse(match.group(2)!),
    hour,
    int.parse(match.group(5)!),
  );
}
