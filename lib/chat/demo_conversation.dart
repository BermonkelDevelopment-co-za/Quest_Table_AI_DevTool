import '../agents/agent_event.dart';
import 'chat_controller.dart';
import 'chat_item.dart';

/// Fills [chat] with a sample quest so the screen can be previewed before the
/// agents are connected. Everything goes through [ChatController.applyEvent],
/// the same path real runs will use. Marked as a preview in the header.
void loadDemoConversation(ChatController chat) {
  const codex = AgentTool.codex;
  const claude = AgentTool.claude;

  chat
    ..setUsagePercent(codex, 100)
    ..setUsagePercent(claude, 20)
    ..addPrompt('Add a settings screen with a dark mode toggle.');

  for (final event in <AgentEvent>[
    const SessionStarted(sessionId: 'demo-codex'),
    const AssistantText(
      "I'll check how the app is structured before adding the screen.",
    ),
    const ToolUse(id: 'c1', name: 'command', input: {'command': 'ls lib'}),
    const ToolResult(
      toolUseId: 'c1',
      content: 'agents\nchat\nmain.dart\ntheme',
      isError: false,
    ),
    const ToolUse(
      id: 'c2',
      name: 'file_change',
      input: {
        'changes': [
          {'path': 'lib/settings/settings_screen.dart', 'kind': 'add'},
        ],
      },
    ),
    const ToolResult(toolUseId: 'c2', content: '', isError: false),
    const ToolUse(
      id: 'c3',
      name: 'command',
      input: {'command': 'flutter analyze'},
    ),
    const ToolResult(
      toolUseId: 'c3',
      content:
          "Analyzing quest_table...\n\n"
          "   info • Missing a required trailing comma • "
          "lib/settings/settings_screen.dart:14:30\n\n1 issue found.",
      isError: true,
    ),
    RateLimitStatus(
      status: 'rejected',
      resetsAt: DateTime.now().add(const Duration(hours: 1, minutes: 34)),
      windowType: 'usage_limit',
    ),
    const RunFinished(
      isError: true,
      text: "You've hit your usage limit. Try again later.",
      usage: TokenUsage(inputTokens: 18400, outputTokens: 2100),
    ),
  ]) {
    chat.applyEvent(codex, event);
  }

  chat.handOver(from: codex, to: claude, reason: 'Codex ran out of usage');

  for (final event in <AgentEvent>[
    const SessionStarted(sessionId: 'demo-claude'),
    const AssistantText(
      "Picking up from **HANDOFF.md**. Codex created the screen but "
      "`flutter analyze` reported one issue, so I'll fix that first.",
    ),
    const ToolUse(id: 't1', name: 'Read', input: {'file_path': 'HANDOFF.md'}),
    const ToolResult(toolUseId: 't1', content: '# Handoff\n…', isError: false),
    const ToolUse(
      id: 't2',
      name: 'Read',
      input: {'file_path': 'lib/settings/settings_screen.dart'},
    ),
    const ToolResult(toolUseId: 't2', content: '…', isError: false),
    const ToolUse(
      id: 't3',
      name: 'Edit',
      input: {
        'file_path': 'lib/settings/settings_screen.dart',
        'old_string':
            "SwitchListTile(title: Text('Dark mode'), value: dark, "
            'onChanged: onChanged)',
        'new_string':
            'SwitchListTile(\n'
            "  title: const Text('Dark mode'),\n"
            '  value: dark,\n'
            '  onChanged: onChanged,\n'
            ')',
      },
    ),
    const ToolResult(toolUseId: 't3', content: 'Updated.', isError: false),
    const ToolUse(
      id: 't4',
      name: 'Bash',
      input: {'command': 'flutter analyze && flutter test'},
    ),
    const ToolResult(
      toolUseId: 't4',
      content: 'No issues found!\n00:02 +25: All tests passed!',
      isError: false,
    ),
    const AssistantText(
      'The settings screen is in place and the analyzer is clean.\n\n'
      '**What changed**\n'
      '- `lib/settings/settings_screen.dart`: new screen with a '
      '**Dark mode** switch\n'
      '- Fixed the formatting issue `flutter analyze` reported\n\n'
      '| Check | Result |\n'
      '|---|---|\n'
      '| `flutter analyze` | No issues |\n'
      '| `flutter test` | 25 passed |\n\n'
      'STATUS: DONE',
    ),
    const ContextSnapshot(31300),
    const RunFinished(
      isError: false,
      text: 'STATUS: DONE',
      contextWindow: 1000000,
      usage: TokenUsage(
        inputTokens: 3100,
        outputTokens: 900,
        cacheReadTokens: 24000,
        cacheWriteTokens: 4200,
      ),
    ),
  ]) {
    chat.applyEvent(claude, event);
  }
}
