import 'dart:convert';

import '../agent_event.dart';

/// Parses the output of
/// `claude -p <prompt> --output-format stream-json --verbose`,
/// one JSON object per line.
///
/// Lines the app doesn't use (other system events, thinking blocks, invalid
/// JSON) produce no events, so a newer Claude Code version that adds event
/// types doesn't break the parser.
class ClaudeStreamParser {
  const ClaudeStreamParser();

  /// Returns the events in one output line. An assistant message can hold
  /// several blocks (text and tool calls), so this can return more than one.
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
      'system' => _system(decoded),
      'assistant' => _assistant(decoded),
      'user' => _user(decoded),
      'rate_limit_event' => _rateLimit(decoded),
      'result' => [_result(decoded)],
      _ => const [],
    };
  }

  List<AgentEvent> _system(Map<String, dynamic> json) {
    if (json['subtype'] != 'init') return const [];
    final sessionId = json['session_id'];
    if (sessionId is! String) return const [];
    return [
      SessionStarted(sessionId: sessionId, model: _string(json['model'])),
    ];
  }

  List<AgentEvent> _assistant(Map<String, dynamic> json) {
    final events = <AgentEvent>[];
    final message = json['message'];
    if (message is Map<String, dynamic> &&
        message['usage'] is Map<String, dynamic>) {
      final context = _usage(message['usage'] as Map<String, dynamic>);
      final tokens =
          context.inputTokens +
          context.cacheReadTokens +
          context.cacheWriteTokens;
      if (tokens > 0) events.add(ContextSnapshot(tokens));
    }
    for (final block in _contentBlocks(json)) {
      switch (block['type']) {
        case 'text':
          final text = _string(block['text']);
          if (text != null && text.isNotEmpty) events.add(AssistantText(text));
        case 'tool_use':
          final input = block['input'];
          events.add(
            ToolUse(
              id: _string(block['id']) ?? '',
              name: _string(block['name']) ?? '',
              input: input is Map<String, dynamic> ? input : const {},
            ),
          );
      }
    }
    return events;
  }

  /// Tool results come back in `user` messages.
  List<AgentEvent> _user(Map<String, dynamic> json) {
    return [
      for (final block in _contentBlocks(json))
        if (block['type'] == 'tool_result')
          ToolResult(
            toolUseId: _string(block['tool_use_id']) ?? '',
            content: _toolResultText(block['content']),
            isError: block['is_error'] == true,
          ),
    ];
  }

  List<AgentEvent> _rateLimit(Map<String, dynamic> json) {
    final info = json['rate_limit_info'];
    if (info is! Map<String, dynamic>) return const [];
    final resetsAt = info['resetsAt'];
    return [
      RateLimitStatus(
        status: _string(info['status']) ?? 'unknown',
        resetsAt: resetsAt is num
            ? DateTime.fromMillisecondsSinceEpoch(
                (resetsAt * 1000).round(),
                isUtc: true,
              )
            : null,
        windowType: _string(info['rateLimitType']),
      ),
    ];
  }

  RunFinished _result(Map<String, dynamic> json) {
    final usage = json['usage'];
    final cost = json['total_cost_usd'];
    return RunFinished(
      contextWindow: _contextWindow(json['modelUsage']),
      durationMs: json['duration_ms'] is num
          ? (json['duration_ms'] as num).toInt()
          : null,
      isError: json['is_error'] == true,
      text: _string(json['result']) ?? '',
      usage: usage is Map<String, dynamic> ? _usage(usage) : TokenUsage.zero,
      costUsd: cost is num ? cost.toDouble() : null,
      sessionId: _string(json['session_id']),
    );
  }

  /// The largest context window among the models the run used.
  int? _contextWindow(Object? modelUsage) {
    if (modelUsage is! Map) return null;
    int? window;
    for (final model in modelUsage.values) {
      if (model is Map && model['contextWindow'] is num) {
        final size = (model['contextWindow'] as num).toInt();
        if (window == null || size > window) window = size;
      }
    }
    return window;
  }

  TokenUsage _usage(Map<String, dynamic> json) => TokenUsage(
    inputTokens: _int(json['input_tokens']),
    outputTokens: _int(json['output_tokens']),
    cacheReadTokens: _int(json['cache_read_input_tokens']),
    cacheWriteTokens: _int(json['cache_creation_input_tokens']),
  );

  Iterable<Map<String, dynamic>> _contentBlocks(Map<String, dynamic> json) {
    final message = json['message'];
    if (message is! Map<String, dynamic>) return const [];
    final content = message['content'];
    if (content is! List) return const [];
    return content.whereType<Map<String, dynamic>>();
  }

  /// Tool result content is either a string or a list of text blocks.
  String _toolResultText(Object? content) {
    if (content is String) return content;
    if (content is List) {
      return content
          .whereType<Map<String, dynamic>>()
          .map((block) => _string(block['text']) ?? '')
          .where((text) => text.isNotEmpty)
          .join('\n');
    }
    return '';
  }

  static String? _string(Object? value) => value is String ? value : null;

  static int _int(Object? value) => value is num ? value.toInt() : 0;
}
