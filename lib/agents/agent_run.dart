import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../chat/chat_item.dart';
import '../roles/role_config.dart';
import 'agent_event.dart';
import 'agent_settings.dart';
import 'claude/claude_stream_parser.dart';
import 'codex/codex_stream_parser.dart';

/// Starts a process. Swapped for a fake in tests.
typedef ProcessStarter =
    Future<Process> Function(
      String executable,
      List<String> arguments, {
      String? workingDirectory,
      Map<String, String>? environment,
    });

/// Extra [environment] variables are added to the app's own environment.
Future<Process> _startProcess(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
  Map<String, String>? environment,
}) => Process.start(
  executable,
  arguments,
  workingDirectory: workingDirectory,
  environment: environment,
);

/// The program, arguments and extra environment variables for one run.
class AgentCommand {
  const AgentCommand(
    this.executable,
    this.arguments, {
    this.environment = const {},
  });

  final String executable;
  final List<String> arguments;

  /// Set for this run only, e.g. Ponytail's level for this agent.
  final Map<String, String> environment;

  /// The variable Ponytail's session-start hook reads first
  /// (before its config file), so each run can have its own level.
  static const ponytailVariable = 'PONYTAIL_DEFAULT_MODE';

  /// A quest for Claude Code. The prompt goes right after `-p`, because
  /// `--allowedTools` takes every argument that follows it.
  factory AgentCommand.claude({
    required String executable,
    required String prompt,
    required RoleConfig role,
    String? resumeSessionId,
    AgentSettings settings = const AgentSettings(),
    AccessLevel access = AccessLevel.approveForMe,
    Uri? questGraph,
    List<String> images = const [],
  }) {
    access = role.accessFor(access);
    final tuning = role.tuningFor(AgentTool.claude);
    // Read only: just the reading tools, and the default mode denies the rest
    // (nobody is there to approve). Full access: no permission checks.
    final (String? mode, List<String> baseAllowed) = switch (access) {
      AccessLevel.readOnly => ('default', const ['Read', 'Glob', 'Grep']),
      AccessLevel.approveForMe => (tuning.permissionMode, tuning.allowedTools),
      AccessLevel.fullAccess => ('bypassPermissions', const <String>[]),
    };
    // Quest Graph's tools are read-only, so they're allowed at every level;
    // so is Claude Code's own step list (shown above the prompt bar).
    final allowed = [
      ...baseAllowed,
      if (access != AccessLevel.fullAccess) ...planTools,
      if (questGraph != null && access != AccessLevel.fullAccess)
        'mcp__$questGraphServer',
    ];
    return AgentCommand(executable, [
      '-p',
      _safePrompt(prompt),
      '--output-format',
      'stream-json',
      '--verbose',
      '--append-system-prompt',
      [
        role.instructionsFor(AgentTool.claude),
        if (questGraph != null) questGraphHint,
      ].join('\n\n'),
      if (questGraph != null) ...[
        '--mcp-config',
        jsonEncode({
          'mcpServers': {
            questGraphServer: {'type': 'http', 'url': '$questGraph'},
          },
        }),
      ],
      if (settings.model?.id case final model?) ...['--model', model],
      if (settings.effort case final effort?) ...['--effort', effort],
      if (mode != null) ...['--permission-mode', mode],
      if (resumeSessionId != null) ...['--resume', resumeSessionId],
      for (final dir in {for (final image in images) _folderOf(image)})
        '--add-dir=$dir',
      if (allowed.isNotEmpty) ...['--allowedTools', allowed.join(',')],
    ], environment: ponytailEnvironment(settings));
  }

  /// This run's Ponytail level. Harmless when Ponytail isn't installed.
  static Map<String, String> ponytailEnvironment(AgentSettings settings) => {
    ponytailVariable: settings.ponytail.name,
  };

  /// Codex's environment: the Ponytail level, and PATH without the folder of
  /// Microsoft Store app shortcuts. Codex's Windows sandbox can't start those
  /// (`CreateProcessAsUserW failed: 5`), and the Store's `pwsh.exe` there
  /// would be Codex's first choice of shell, so every command failed. Without
  /// it Codex uses Windows PowerShell, which the sandbox can start.
  static Map<String, String> codexEnvironment(
    AgentSettings settings, {
    String? path,
  }) {
    final current =
        path ?? (Platform.isWindows ? Platform.environment['PATH'] : null);
    return {
      ...ponytailEnvironment(settings),
      if (current != null) 'PATH': withoutStoreApps(current),
    };
  }

  /// [path] minus `...\AppData\Local\Microsoft\WindowsApps`.
  static String withoutStoreApps(String path) => path
      .split(';')
      .where(
        (dir) => !RegExp(
          r'[\\/]AppData[\\/]Local[\\/]Microsoft[\\/]WindowsApps[\\/]?$',
          caseSensitive: false,
        ).hasMatch(dir.trim()),
      )
      .join(';');

  /// `claude -p "/usage"`: answered locally, costs no tokens.
  factory AgentCommand.claudeUsage(String executable) => AgentCommand(
    executable,
    const ['-p', '/usage', '--output-format', 'stream-json', '--verbose'],
  );

  /// A quest for Codex. New runs get the role instructions in front of the
  /// prompt; resumed runs already have them in the session.
  factory AgentCommand.codex({
    required String executable,
    required String prompt,
    required RoleConfig role,
    String? resumeSessionId,
    AgentSettings settings = const AgentSettings(),
    AccessLevel access = AccessLevel.approveForMe,
    Uri? questGraph,
    List<String> images = const [],
    bool ponytailInstalled = false,
  }) {
    access = role.accessFor(access);
    final tuning = role.tuningFor(AgentTool.codex);
    // shortcut: `codex exec` seemed not to run Ponytail's SessionStart hook
    // (2026-11-16, unverified: usage limit), so the level goes in the prompt.
    final level = settings.ponytail;
    final briefed = ponytailInstalled && level != PonytailLevel.off
        ? 'Use the ponytail skill at level ${level.name}.\n\n$prompt'
        : prompt;
    final sandbox = switch (access) {
      AccessLevel.readOnly => 'read-only',
      AccessLevel.approveForMe => tuning.sandbox,
      AccessLevel.fullAccess => null,
    };
    final effort = settings.effort ?? tuning.reasoningEffort;
    final options = [
      '--json',
      '--skip-git-repo-check',
      if (settings.model?.id case final model?) ...['-m', model],
      if (access == AccessLevel.fullAccess)
        '--dangerously-bypass-approvals-and-sandbox',
      // -c works for both new and resumed runs (resume has no --sandbox).
      if (sandbox != null) ...['-c', 'sandbox_mode="$sandbox"'],
      if (effort != null) ...['-c', 'model_reasoning_effort="$effort"'],
      if (questGraph != null) ...[
        '-c',
        'mcp_servers.$questGraphServer.url="$questGraph"',
      ],
      for (final image in images) '--image=$image',
    ];
    if (resumeSessionId != null) {
      return AgentCommand(executable, [
        'exec',
        'resume',
        ...options,
        resumeSessionId,
        _safePrompt(briefed),
      ], environment: codexEnvironment(settings));
    }
    return AgentCommand(executable, environment: codexEnvironment(settings), [
      'exec',
      ...options,
      _safePrompt(
        [
          role.instructionsFor(AgentTool.codex),
          if (questGraph != null) questGraphHint,
          '---',
          briefed,
        ].join('\n\n'),
      ),
    ]);
  }

  /// One Round Table turn: always read-only, no STATUS line, no role. Claude
  /// gets [preamble] as system prompt; Codex gets it in front of a new
  /// session's prompt (resumed sessions already have it).
  factory AgentCommand.meeting({
    required AgentTool tool,
    required String executable,
    required String prompt,
    required String preamble,
    String? resumeSessionId,
    AgentSettings settings = const AgentSettings(),
  }) {
    final safe = prompt.startsWith('-') ? ' $prompt' : prompt;
    return switch (tool) {
      AgentTool.claude => AgentCommand(executable, [
        '-p',
        safe,
        '--output-format',
        'stream-json',
        '--verbose',
        '--append-system-prompt',
        preamble,
        if (settings.model?.id case final model?) ...['--model', model],
        if (settings.effort case final effort?) ...['--effort', effort],
        '--permission-mode',
        'default',
        if (resumeSessionId != null) ...['--resume', resumeSessionId],
        '--allowedTools',
        'Read,Glob,Grep',
      ], environment: ponytailEnvironment(settings)),
      AgentTool.codex => AgentCommand(executable, [
        'exec',
        if (resumeSessionId != null) 'resume',
        '--json',
        '--skip-git-repo-check',
        if (settings.model?.id case final model?) ...['-m', model],
        '-c',
        'sandbox_mode="read-only"',
        if (settings.effort case final effort?) ...[
          '-c',
          'model_reasoning_effort="$effort"',
        ],
        ?resumeSessionId,
        resumeSessionId == null ? '$preamble\n\n---\n\n$prompt' : safe,
      ], environment: codexEnvironment(settings)),
    };
  }

  /// The folder a file is in (either slash).
  static String _folderOf(String path) {
    final cut = path.lastIndexOf(RegExp(r'[\\/]'));
    return cut > 0 ? path.substring(0, cut) : path;
  }

  /// Claude Code's task-list tools (and ToolSearch, which loads them). They
  /// only keep the agent's step list; nothing outside the session changes.
  static const planTools = [
    'TaskCreate',
    'TaskUpdate',
    'TaskList',
    'ToolSearch',
  ];

  /// The MCP server name both tools get for Quest Graph.
  static const questGraphServer = 'quest_graph';

  /// Tells the agent Quest Graph is there and when to use it.
  static const questGraphHint =
      'Quest Graph (MCP server "quest_graph") indexes this project. Before '
      'searching or listing files yourself, call its quest_context tool with '
      'the task to find where to start, then read only the files you need. '
      'Use quest_search for exact names and quest_changes for the git state.';

  /// Repeated at the end of every quest prompt: agents skip the STATUS rule
  /// when it only appears in the role instructions (seen with Claude).
  static const statusReminder =
      'End your reply with exactly one STATUS line as the very last line: '
      'STATUS: DONE, STATUS: NEEDS_FIX or STATUS: BLOCKED.';

  /// Adds the [statusReminder]. A prompt starting with "-" gets a leading
  /// space so it isn't read as an option.
  static String _safePrompt(String prompt) {
    final withReminder = '$prompt\n\n$statusReminder';
    return withReminder.startsWith('-') ? ' $withReminder' : withReminder;
  }
}

/// One running agent process, turned into a stream of [AgentEvent]s.
///
/// The stream always ends with a [RunFinished], also when the process crashes,
/// is stopped, or exits without reporting a result.
class AgentRun {
  AgentRun._(this.tool, this._process);

  final AgentTool tool;
  final Process _process;
  final _events = StreamController<AgentEvent>();
  bool _finished = false;
  bool _stopped = false;
  final _clock = Stopwatch()..start();

  Stream<AgentEvent> get events => _events.stream;

  static Future<AgentRun> start({
    required AgentTool tool,
    required AgentCommand command,
    required String workingDirectory,
    ProcessStarter starter = _startProcess,
  }) async {
    final process = await starter(
      command.executable,
      command.arguments,
      workingDirectory: workingDirectory,
      environment: command.environment.isEmpty ? null : command.environment,
    );
    // Codex waits for extra input on stdin otherwise.
    unawaited(process.stdin.close());
    return AgentRun._(tool, process).._listen();
  }

  void _listen() {
    final parse = switch (tool) {
      AgentTool.claude => const ClaudeStreamParser().parseLine,
      AgentTool.codex => CodexStreamParser().parseLine,
    };
    final stderr = StringBuffer();

    final stdoutDone = _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .forEach((line) {
          for (final event in parse(line)) {
            if (event is RunFinished) {
              _finished = true;
              _events.add(
                event.durationMs == null
                    ? event.withDuration(_clock.elapsedMilliseconds)
                    : event,
              );
            } else {
              _events.add(event);
            }
          }
        });
    final stderrDone = _process.stderr
        .transform(utf8.decoder)
        .forEach(stderr.write);

    Future.wait([stdoutDone, stderrDone, _process.exitCode]).then(
      (results) => _close(results[2] as int, stderr.toString()),
      onError: (Object error) => _close(-1, '$error'),
    );
  }

  void _close(int exitCode, String stderr) {
    if (!_finished) {
      _events.add(
        RunFinished(
          isError: true,
          text: _stopped
              ? 'Stopped.'
              : _lastLines(stderr) ??
                    '${tool.label} exited with code $exitCode without a result.',
          usage: TokenUsage.zero,
          durationMs: _clock.elapsedMilliseconds,
        ),
      );
    }
    _events.close();
  }

  /// Stops the run. The stream still ends with a [RunFinished].
  void stop() {
    _stopped = true;
    _process.kill();
  }

  static String? _lastLines(String text) {
    final lines = text.trim().split('\n').where((l) => l.trim().isNotEmpty);
    if (lines.isEmpty) return null;
    return lines.skip(lines.length > 5 ? lines.length - 5 : 0).join('\n');
  }
}
