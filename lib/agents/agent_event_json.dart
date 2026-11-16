import 'agent_event.dart';

/// Turns an event into JSON for the quest history.
Map<String, Object?> eventToJson(AgentEvent event) => switch (event) {
  SessionStarted() => {
    'type': 'session',
    'sessionId': event.sessionId,
    'model': event.model,
  },
  AssistantText() => {'type': 'text', 'text': event.text},
  ToolUse() => {
    'type': 'toolUse',
    'id': event.id,
    'name': event.name,
    'input': event.input,
  },
  ToolResult() => {
    'type': 'toolResult',
    'toolUseId': event.toolUseId,
    'content': event.content,
    'isError': event.isError,
  },
  RateLimitStatus() => {
    'type': 'rateLimit',
    'status': event.status,
    'resetsAt': event.resetsAt?.toUtc().toIso8601String(),
    'windowType': event.windowType,
  },
  ContextSnapshot() => {
    'type': 'context',
    'tokens': event.tokens,
    'window': event.window,
  },
  RunFinished() => {
    'type': 'finished',
    'isError': event.isError,
    'text': event.text,
    'usage': {
      'input': event.usage.inputTokens,
      'output': event.usage.outputTokens,
      'cacheRead': event.usage.cacheReadTokens,
      'cacheWrite': event.usage.cacheWriteTokens,
    },
    'costUsd': event.costUsd,
    'sessionId': event.sessionId,
    'contextWindow': event.contextWindow,
    'durationMs': event.durationMs,
  },
};

/// Reads an event saved by [eventToJson]; null for anything unrecognised,
/// so an old or damaged history line is skipped instead of failing.
AgentEvent? eventFromJson(Object? json) {
  if (json is! Map) return null;
  String? s(String key) => json[key] is String ? json[key] as String : null;
  int i(Object? value) => value is num ? value.toInt() : 0;

  switch (json['type']) {
    case 'session':
      final id = s('sessionId');
      return id == null
          ? null
          : SessionStarted(sessionId: id, model: s('model'));
    case 'text':
      final text = s('text');
      return text == null ? null : AssistantText(text);
    case 'toolUse':
      final input = json['input'];
      return ToolUse(
        id: s('id') ?? '',
        name: s('name') ?? '',
        input: input is Map ? Map<String, dynamic>.from(input) : const {},
      );
    case 'toolResult':
      return ToolResult(
        toolUseId: s('toolUseId') ?? '',
        content: s('content') ?? '',
        isError: json['isError'] == true,
      );
    case 'rateLimit':
      return RateLimitStatus(
        status: s('status') ?? 'unknown',
        resetsAt: DateTime.tryParse(s('resetsAt') ?? ''),
        windowType: s('windowType'),
      );
    case 'context':
      return ContextSnapshot(
        i(json['tokens']),
        window: (json['window'] as num?)?.toInt(),
      );
    case 'finished':
      final usage = json['usage'];
      final u = usage is Map ? usage : const {};
      final cost = json['costUsd'];
      final window = json['contextWindow'];
      return RunFinished(
        isError: json['isError'] == true,
        text: s('text') ?? '',
        usage: TokenUsage(
          inputTokens: i(u['input']),
          outputTokens: i(u['output']),
          cacheReadTokens: i(u['cacheRead']),
          cacheWriteTokens: i(u['cacheWrite']),
        ),
        costUsd: cost is num ? cost.toDouble() : null,
        sessionId: s('sessionId'),
        contextWindow: window is num ? window.toInt() : null,
        durationMs: json['durationMs'] is num
            ? (json['durationMs'] as num).toInt()
            : null,
      );
  }
  return null;
}
