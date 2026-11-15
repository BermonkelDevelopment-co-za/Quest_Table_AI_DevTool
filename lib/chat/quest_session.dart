import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../agents/agent_event.dart';
import '../agents/agent_run.dart';
import '../agents/claude/claude_usage_report.dart';
import '../agents/tool_locator.dart';
import '../roles/role_config.dart';
import 'chat_controller.dart';
import 'chat_item.dart';

/// Runs quests for one project folder: starts the right tool, streams its
/// events into the chat, and handles stop and handover. One run at a time.
class QuestSession extends ChangeNotifier {
  QuestSession({
    required this.chat,
    List<RoleConfig>? roles,
    ToolLocator? locator,
    this.starter,
  }) : roles = roles ?? [chat.role],
       _locator = locator ?? ToolLocator();

  final ChatController chat;

  /// The roles Bernard can switch between, e.g. Developer and Legal Advisor.
  final List<RoleConfig> roles;
  final ToolLocator _locator;

  /// The role the agents play right now (kept in the chat).
  RoleConfig get role => chat.role;

  /// Starts processes; replaced by a fake in tests.
  final ProcessStarter? starter;

  String? _projectDir;
  String? get projectDir => _projectDir;

  /// Each role's session per tool in this project, so follow-up prompts
  /// continue it. Keyed by role, so CLuhan never resumes Codey's session.
  final Map<(String, AgentTool), String> _sessionIds = {};

  AgentRun? _run;
  bool get isBusy => _run != null;

  /// The last quest Bernard sent, passed on when a handover happens.
  String? _lastQuest;

  String? get projectName {
    final dir = _projectDir;
    if (dir == null) return null;
    final parts = dir.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
    return parts.isEmpty ? dir : parts.last;
  }

  void openProject(String dir) {
    if (isBusy) return;
    _projectDir = dir;
    _sessionIds.clear();
    _lastQuest = null;
    chat.addSystemNote('Working in $dir');
    notifyListeners();
    unawaited(refreshClaudeUsage());
  }

  /// Switches to another role, e.g. from the Developers to CLuhan.
  void selectRole(RoleConfig next) {
    if (isBusy || identical(next, role)) return;
    chat.setRole(next);
    final speaker = chat.activeSpeaker;
    chat.addSystemNote('Now talking to ${speaker.name} · ${speaker.role}');
    notifyListeners();
  }

  /// A handover needs a second tool that plays the same role.
  bool canHandOver(AgentTool from) =>
      role.order.contains(from.other) && role.order.contains(from);

  Future<void> send(String quest) async {
    if (isBusy) return;
    chat.addPrompt(quest);
    if (chat.isPreview) {
      chat.addSystemNote(
        "This is the preview, so the quest wasn't sent to an agent.",
      );
      return;
    }
    if (_projectDir == null) {
      chat.addSystemNote('Choose a project folder first.');
      return;
    }
    _lastQuest = quest;
    await _runTool(chat.activeAgent, quest);
  }

  /// Hands the quest to the other tool and lets it continue from HANDOFF.md.
  Future<void> handOver() async {
    if (isBusy) return;
    final notice = chat.limitNotice;
    final from = notice?.agent ?? chat.activeAgent;
    final to = from.other;
    if (!canHandOver(from)) {
      chat.addSystemNote(
        '${role.speaker(from).name} has no backup in the ${role.name} role.',
      );
      return;
    }
    chat.handOver(
      from: from,
      to: to,
      reason: notice != null
          ? '${role.speaker(from).name} ran out of usage'
          : 'Handed over by you',
    );
    final quest = _lastQuest;
    if (quest != null && _projectDir != null && !chat.isPreview) {
      await _runTool(to, continuationPrompt(from: from, quest: quest));
    }
  }

  void stop() => _run?.stop();

  Future<void> _runTool(AgentTool tool, String prompt) async {
    final executable = switch (tool) {
      AgentTool.claude => _locator.claude(),
      AgentTool.codex => _locator.codex(),
    };
    if (executable == null) {
      chat.addSystemNote(
        "Couldn't find ${tool.label} on this PC. "
        '${tool == AgentTool.claude ? 'Install it with npm and log in.' : 'Open the Codex app once so it records its path.'}',
      );
      return;
    }

    final key = (role.name, tool);
    final resumeId = _sessionIds[key];
    final command = switch (tool) {
      AgentTool.claude => AgentCommand.claude(
        executable: executable,
        prompt: prompt,
        role: role,
        resumeSessionId: resumeId,
      ),
      AgentTool.codex => AgentCommand.codex(
        executable: executable,
        prompt: prompt,
        role: role,
        resumeSessionId: resumeId,
      ),
    };

    final AgentRun run;
    try {
      run = await _start(tool, command, _projectDir!);
    } on ProcessException catch (error) {
      chat.addSystemNote("Couldn't start ${tool.label}: ${error.message}");
      return;
    }

    _run = run;
    notifyListeners();
    await for (final event in run.events) {
      if (event is SessionStarted) _sessionIds[key] = event.sessionId;
      if (event is RateLimitStatus && event.isLimited) {
        chat.setUsagePercent(tool, 100);
      }
      chat.applyEvent(tool, event);
    }
    _run = null;
    notifyListeners();

    if (tool == AgentTool.claude) unawaited(refreshClaudeUsage());
  }

  /// Updates the Claude pill from `claude -p "/usage"` (no tokens used).
  /// Leaves the pill unchanged when the report can't be read.
  Future<void> refreshClaudeUsage() async {
    if (chat.isPreview) return;
    final executable = _locator.claude();
    if (executable == null) return;
    try {
      final run = await _start(
        AgentTool.claude,
        AgentCommand.claudeUsage(executable),
        _projectDir ?? Directory.systemTemp.path,
      );
      await for (final event in run.events) {
        if (event is RunFinished && !event.isError) {
          final session = ClaudeUsageReport.parse(event.text)?.session;
          if (session != null) {
            chat.setUsagePercent(AgentTool.claude, session.percentUsed);
          }
        }
      }
    } on ProcessException {
      // Not fatal: the pill just stays as it was.
    }
  }

  Future<AgentRun> _start(AgentTool tool, AgentCommand command, String dir) {
    final starter = this.starter;
    return starter == null
        ? AgentRun.start(tool: tool, command: command, workingDirectory: dir)
        : AgentRun.start(
            tool: tool,
            command: command,
            workingDirectory: dir,
            starter: starter,
          );
  }
}

/// What the next tool is told when it takes over a quest.
String continuationPrompt({required AgentTool from, required String quest}) =>
    'You are taking over this quest from ${from.label}, which stopped before '
    'finishing (it ran out of usage). Read HANDOFF.md, then run `git status` '
    'and `git diff` to see the unfinished work, and continue from there.\n\n'
    'The original quest was:\n\n$quest';
