import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/foundation.dart';

import '../agents/agent_event.dart';
import '../agents/agent_event_json.dart';
import '../agents/agent_run.dart';
import '../agents/agent_settings.dart';
import '../agents/claude_mods.dart';
import '../agents/claude/claude_usage_report.dart';
import '../agents/codex/codex_usage.dart';
import '../agents/ponytail.dart';
import '../agents/status_line.dart';
import '../agents/tool_locator.dart';
import '../board/board.dart';
import '../cloud/cloud.dart';
import '../graph/graph_index.dart';
import '../graph/mcp_server.dart';
import '../graph/quest_graph.dart';
import '../handoff/git_tools.dart';
import '../handoff/handoff_report.dart';
import '../history/quest_store.dart';
import '../history/settings_store.dart';
import '../roles/role_config.dart';
import 'chat_controller.dart';
import 'chat_item.dart';
import 'checks.dart';
import 'step_labels.dart';

/// Runs quests for one project folder: starts the right tool, streams its
/// events into the chat, and handles stop and handover. One run at a time.
class QuestSession extends ChangeNotifier {
  QuestSession({
    required this.chat,
    List<RoleConfig>? roles,
    ToolLocator? locator,
    this.starter,
    BranchReader? branchReader,
    FileOpener? fileOpener,
    GitRunner? gitRunner,
    this.graphFactory,
    PonytailInstall Function()? ponytailDetector,
    ClaudeModsFiles? modsFiles,
    this.store,
    List<ModelOption>? codexModels,
    CodexUsageReader? codexUsageReader,
    this._boardStore,
    this.manager = const BoardManager(),
    this.hr,
    this.cloud,
    CheckRunner? checkRunner,
    this.settingsStore,
  }) : _runCheck =
           checkRunner ??
           (starter == null
               ? runCheck
               // Tests with fake agents never run real commands.
               : ((command, _) async => CheckResult(
                   command: command,
                   exitCode: 0,
                   output: '',
                   duration: Duration.zero,
                 ))),
       codexModels = codexModels ?? codexModelsFromCache(null),
       roles = roles ?? [chat.role],
       _readBranch = branchReader ?? _gitBranch,
       _git = gitRunner ?? runGit,
       _detectPonytail = ponytailDetector ?? PonytailInstall.detect,
       // Tests with fake agents never touch the real ~/.claude.
       _modsFiles =
           modsFiles ?? (starter == null ? ClaudeModsFiles.home() : null),
       _openFile = fileOpener ?? _openWithWindows,
       _codexUsageReader =
           codexUsageReader ??
           (starter == null
               ? readCodexUsage
               : ((_, _) async => CodexUsage(null, null))),
       _locator = locator ?? ToolLocator() {
    // The preview has no project folder, so it gets one sample board.
    if (chat.isPreview) {
      _board = _boardStore?.load('preview')?..addListener(_boardChanged);
    }
    _restoreSettings();
  }

  /// Stimulation I is showing on the prompt bar.
  bool gameOn = false;

  /// Best Stimulation I score, saved with the settings.
  int gameBest = 0;

  /// The jutsu scroll (plugins) is open above the prompt bar.
  bool jutsuOpen = false;

  void setJutsuOpen(bool on) {
    jutsuOpen = on;
    if (on) graphOpen = false;
    notifyListeners();
  }

  /// The Quest Graph map is open on the prompt bar.
  bool graphOpen = false;

  void setGraphOpen(bool on) {
    graphOpen = on;
    if (on) jutsuOpen = false;
    notifyListeners();
  }

  void setGameOn(bool on) {
    gameOn = on;
    notifyListeners();
  }

  void recordGameScore(int score) {
    if (score <= gameBest) return;
    gameBest = score;
    _saveSettings();
    notifyListeners();
  }

  /// Stimulation II is open above the prompt bar.
  bool climberOn = false;

  /// Best Stimulation II height, saved with the settings.
  int climberBest = 0;

  void setClimberOn(bool on) {
    climberOn = on;
    notifyListeners();
  }

  void recordClimberScore(int score) {
    if (score <= climberBest) return;
    climberBest = score;
    _saveSettings();
    notifyListeners();
  }

  /// Set when a mini-game auto-closes because the run finished while the
  /// player had already died; shown near the bar until dismissed.
  String? miniGameNotice;

  void dismissMiniGameNotice() {
    miniGameNotice = null;
    notifyListeners();
  }

  /// Closes Stimulation I/II and leaves its final score as [miniGameNotice].
  void closeMiniGame({required bool climber, required int score}) {
    if (climber) {
      climberOn = false;
      miniGameNotice = score >= climberBest && score > 0
          ? 'Stimulation II closed — new best height: $score!'
          : 'Stimulation II closed — height: $score';
    } else {
      gameOn = false;
      miniGameNotice = score >= gameBest && score > 0
          ? 'Stimulation I closed — new best score: $score!'
          : 'Stimulation I closed — score: $score';
    }
    notifyListeners();
  }

  /// Light, dark, or following Windows (the default).
  ThemeMode themeMode = ThemeMode.system;

  void setThemeMode(ThemeMode mode) {
    themeMode = mode;
    _saveSettings();
    notifyListeners();
  }

  /// Where the choices below are kept between restarts; null keeps them in
  /// memory only (tests that don't care).
  final SettingsStore? settingsStore;

  /// Reads the saved models, efforts, Ponytail levels, access, automatic
  /// handover and Quest Graph switches. Full access is never restored: the
  /// app always starts without it.
  void _restoreSettings() {
    final saved = settingsStore?.load();
    if (saved == null || saved.isEmpty) return;
    final tools = saved['tools'];
    for (final tool in AgentTool.values) {
      final entry = tools is Map ? tools[tool.name] : null;
      if (entry is! Map) continue;
      final model = modelsFor(
        tool,
      ).where((m) => m.id == entry['model']).firstOrNull;
      final effort = entry['effort'];
      _settings[tool] = AgentSettings(
        model: model,
        effort: effort is String && (model?.efforts.contains(effort) ?? false)
            ? effort
            : null,
        ponytail:
            PonytailLevel.values
                .where((p) => p.name == entry['ponytail'])
                .firstOrNull ??
            PonytailLevel.full,
      );
      if (entry['questGraph'] case final bool on) _questGraphOn[tool] = on;
    }
    final access = AccessLevel.values
        .where((a) => a.name == saved['access'])
        .firstOrNull;
    if (access != null && access != AccessLevel.fullAccess) _access = access;
    if (saved['autoHandover'] case final bool on) autoHandover = on;
    themeMode =
        ThemeMode.values.where((m) => m.name == saved['theme']).firstOrNull ??
        ThemeMode.system;
    if (saved['gameBest'] case final int best) gameBest = best;
    if (saved['climberBest'] case final int best) climberBest = best;
  }

  void _saveSettings() => settingsStore?.save({
    'tools': {
      for (final tool in AgentTool.values)
        tool.name: {
          'model': settingsFor(tool).model?.id,
          'effort': settingsFor(tool).effort,
          'ponytail': settingsFor(tool).ponytail.name,
          'questGraph': questGraphFor(tool),
        },
    },
    'access': _access.name,
    'autoHandover': autoHandover,
    'theme': themeMode.name,
    'gameBest': gameBest,
    'climberBest': climberBest,
  });

  final ChatController chat;

  /// The Branch Master and the dev team's board for the open project. Null
  /// without a project or a board store (most tests).
  final BoardManager manager;
  final BoardStore? _boardStore;
  Board? _board;
  Board? get board => _board;

  /// The role the board hands work to: the one with two agents (Developer).
  RoleConfig? get devRole =>
      roles.where((r) => r.name == 'Developer').firstOrNull ??
      roles.where((r) => r.order.length > 1).firstOrNull;

  /// True while the Branch Master is picked in the staff menu: the board is
  /// open and the prompt bar adds cards instead of starting quests.
  bool managerSelected = false;

  /// "Later" on the Branch Master's note hides it until the next run ends.
  bool boardNoteHidden = false;

  bool get boardAvailable => _boardStore != null && devRole != null;

  /// Merlin isn't an agent, so his board stays reachable during a run; only
  /// switching staff (which an agent) is locked while one is busy.
  void selectManager() {
    if (!boardAvailable) return;
    managerSelected = true;
    hrSelected = false;
    notifyListeners();
  }

  /// HR (Bertha, from config/hr.yaml): the staff files. Null hides her.
  final BoardManager? hr;

  /// True while HR is picked: her staff cards are open above the bar.
  bool hrSelected = false;

  /// Merlin or Bertha is picked, not an agent: the bar sends nothing.
  bool get officeSelected => managerSelected || hrSelected;

  /// Bertha isn't an agent either, so her staff cards stay reachable
  /// during a run.
  void selectHr() {
    if (hr == null) return;
    hrSelected = true;
    managerSelected = false;
    notifyListeners();
  }

  /// Leaves Merlin's board or Bertha's staff files for the staff chip's
  /// last agent. `role`/`chat.activeAgent` never change while one of them
  /// is picked, so there's nothing to restore beyond the flags; works even
  /// mid-run, like picking Merlin or Bertha does.
  void closeOffice() {
    if (!officeSelected) return;
    managerSelected = false;
    hrSelected = false;
    notifyListeners();
  }

  /// Adds a card to To do from the prompt bar: the first line is the title.
  /// The shared cards in Supabase (the phone inbox); null when the app has
  /// no cloud config (tests, preview).
  final Cloud? cloud;

  /// Puts a phone card on the open project's board, with its photos, and
  /// marks it as taken by this project in the cloud. False if no board.
  Future<bool> takeFromInbox(
    CloudCard card, {
    BoardColumn column = BoardColumn.ideas,
  }) async {
    final board = _board;
    final cloud = this.cloud;
    final project = projectName;
    if (board == null || cloud == null || project == null) return false;
    final local = board.add(card.title, text: card.text, column: column);
    for (final path in card.photos) {
      final bytes = await cloud.downloadPhoto(path);
      final name = path.split('/').last;
      final temp = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}qt-$name',
      )..writeAsBytesSync(bytes);
      board.addPhoto(local, temp.path);
      try {
        temp.deleteSync();
      } on FileSystemException {
        // The board kept its own copy; the temp file is harmless.
      }
    }
    await cloud.claim(card, project: project, column: column.name);
    local
      ..cloudId = card.id
      ..cloudPhotos = card.photos
      // Someone else's card (a stakeholder), not one you sent yourself.
      ..stakeholder = card.from != null && card.from != cloud.email
          ? card.from
          : null;
    board.changed();
    return true;
  }

  /// Cards done here are removed from Supabase, so the portal stops showing
  /// them. Failed deletes (offline) are tried again on the next board change.
  void _removeDoneFromCloud() {
    final board = _board;
    final cloud = this.cloud;
    if (board == null || cloud == null || !cloud.signedIn) return;
    for (final card in board.inColumn(BoardColumn.done)) {
      final id = card.cloudId;
      if (id == null || !_deleting.add(id)) continue;
      cloud
          .delete(
            CloudCard(id: id, title: card.title, photos: card.cloudPhotos),
          )
          .then((_) {
            card.cloudId = null;
            card.cloudPhotos = const [];
            board.changed();
          }, onError: (_) {})
          .whenComplete(() => _deleting.remove(id));
    }
  }

  final _deleting = <String>{};

  void _boardChanged() {
    _removeDoneFromCloud();
    notifyListeners();
  }

  void addCard(String text, {BoardColumn column = BoardColumn.todo}) {
    final board = _board;
    final trimmed = text.trim();
    if (board == null || trimmed.isEmpty) return;
    final cut = trimmed.indexOf('\n');
    board.add(
      cut < 0 ? trimmed : trimmed.substring(0, cut),
      text: cut < 0 ? '' : trimmed.substring(cut + 1),
      column: column,
    );
  }

  void hideBoardNote() {
    boardNoteHidden = true;
    notifyListeners();
  }

  /// Gives [card] to [tool] in the Developer role and runs it as a quest.
  /// While another run is going, the card waits as "Queued".
  Future<void> startCard(TaskCard card, AgentTool tool) async {
    final board = _board;
    final dev = devRole;
    if (board == null || dev == null || !board.cards.contains(card)) return;
    if (isBusy && card.column == BoardColumn.inProgress) return;
    card.agent = tool;
    if (isBusy) {
      board.move(card, BoardColumn.todo, badge: TaskCard.queued);
      return;
    }
    managerSelected = false;
    hrSelected = false;
    selectStaff(dev, tool);
    await _operate(() async {
      board.move(card, BoardColumn.inProgress);
      _photosForNextRun = card.photos;
      var outcome = await _send(card.prompt);
      if (board.qaCheck) outcome = await _followRoles(card, outcome);
      card.questId = _questId;
      if (board.cards.contains(card)) {
        switch (outcome?.status) {
          case RoleStatus.done:
            board.move(card, BoardColumn.done);
          case RoleStatus.needsFix:
            board.move(card, BoardColumn.todo, badge: 'Needs fix');
          case RoleStatus.blocked:
            board.move(card, BoardColumn.todo, badge: 'Blocked');
          case null:
            board.move(card, BoardColumn.todo, badge: 'Not finished');
        }
      }
    });
  }

  /// Extra runs the QA check may add to one card: QA, the Developer's fix,
  /// and QA's retest. Odd, so a Developer ↔ QA loop always ends on QA.
  static const maxChainRuns = 3;

  /// Hands [card] on along the roles' `on_pass` / `on_fail` (Developer DONE
  /// → QA Engineer, QA NEEDS_FIX → Developer with the tester's report) until
  /// a role finishes, a run doesn't end with DONE or NEEDS_FIX, or
  /// [maxChainRuns] is used up. Returns the last run's outcome.
  Future<_RunOutcome?> _followRoles(TaskCard card, _RunOutcome? outcome) async {
    for (var runs = 0; runs < maxChainRuns; runs++) {
      if (_cancelled) return null;
      final from = role;
      final nextName = switch (outcome?.status) {
        RoleStatus.done => from.onPass,
        RoleStatus.needsFix => from.onFail,
        _ => null,
      };
      final next = roles.where((r) => r.name == nextName).firstOrNull;
      // Its own on_fail is the role's retry, which _verify already did.
      if (next == null || identical(next, from)) return outcome;
      final fromName = from.speaker(chat.activeAgent).name;
      final reply = chat.items.whereType<AgentReply>().lastOrNull?.text ?? '';
      final tool = next.order.contains(card.agent) && next == devRole
          ? card.agent!
          : next.order.first;
      _selectStaff(next, tool);
      if (!identical(role, next)) return outcome;
      outcome = await _send(switch (outcome!.status) {
        RoleStatus.needsFix =>
          '$fromName (${from.name}) checked the task below and found '
              'problems. Fix them, then run the checks again.\n\n'
              'Task: ${card.prompt}\n\nReport:\n$reply',
        _ =>
          '$fromName (${from.name}) finished the task below. Check it '
              '(start from `git diff`).\n\nTask: ${card.prompt}',
      });
    }
    return outcome;
  }

  /// After a run: show the note again and start the next queued card.
  void _afterRun() {
    if (_disposed) return;
    boardNoteHidden = false;
    notifyListeners();
    if (!_cancelled) _runNextOnBoard();
  }

  /// Turns Auto-start on or off: skips the start confirmation, and while
  /// on, works through To do with the dev team's first developer until
  /// none are left, then turns itself off. Switching it off while a quest
  /// is running just stops it picking up the next card once that one ends.
  void setBoardAutoStart(bool on) {
    final board = _board;
    if (board == null) return;
    board.setAutoStart(on);
    if (on) _runNextOnBoard();
  }

  void setBoardQaCheck(bool on) => _board?.setQaCheck(on);

  /// Starts the next card explicitly dropped on an agent while busy
  /// ("Queued"), or — while Auto-start is on — the next plain To do card
  /// with the dev team's first developer.
  void _runNextOnBoard() {
    final board = _board;
    if (board == null || isBusy) return;
    final queued = board.cards
        .where((c) => c.badge == TaskCard.queued && c.agent != null)
        .firstOrNull;
    if (queued != null) {
      unawaited(startCard(queued, queued.agent!));
      return;
    }
    if (!board.autoStart) return;
    final next = board
        .inColumn(BoardColumn.todo)
        // A badged card (Blocked, Needs fix, …) already had its run; picking
        // it again would loop on it. Moving it by hand clears the badge.
        .where((c) => c.badge == null)
        .firstOrNull;
    final dev = devRole;
    if (next == null || dev == null) {
      board.setAutoStart(false);
      return;
    }
    unawaited(startCard(next, dev.order.first));
  }

  /// The roles Bernard can switch between, e.g. Developer and Legal Advisor.
  final List<RoleConfig> roles;
  final ToolLocator _locator;

  /// Finds the CLIs; the Round Table uses the same one.
  ToolLocator get locator => _locator;
  final CodexUsageReader _codexUsageReader;
  final Map<AgentTool, String> usageStatus = {};
  final Set<AgentTool> _refreshingUsage = {};

  /// Hands work to the other agent automatically when one reaches the role's
  /// usage threshold (90% by default) or hits its limit during a run.
  bool autoHandover = true;

  void setAutoHandover(bool on) {
    autoHandover = on;
    _saveSettings();
    notifyListeners();
  }

  /// At most this many automatic handovers per message, so a quest can't
  /// bounce between two agents that are both nearly out.
  static const maxAutoHandovers = 2;
  Timer? _usageTimer;
  bool _disposed = false;

  void startUsageMonitoring() {
    if (chat.isPreview || _usageTimer != null) return;
    unawaited(refreshUsage());
    _usageTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      if (!isBusy) unawaited(refreshUsage());
    });
  }

  Future<void> refreshUsage() async {
    refreshPonytail(); // cheap: two small config files
    await Future.wait([refreshClaudeUsage(), refreshCodexUsage()]);
  }

  @override
  void dispose() {
    _disposed = true;
    _run?.stop();
    _board?.removeListener(_boardChanged);
    _usageTimer?.cancel();
    _graph?.dispose();
    unawaited(_mcp?.close());
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  /// Creates Quest Graph per project; null keeps it off (tests, preview).
  final GraphFactory? graphFactory;
  QuestGraph? _graph;
  QuestGraphMcpServer? _mcp;

  /// Quest Graph for the open project, or null when it's off.
  QuestGraph? get graph => _graph;

  /// The address agents use to reach Quest Graph, once it's running.
  Uri? get questGraphUrl => _mcp?.url;

  final Map<AgentTool, bool> _questGraphOn = {};

  /// Whether [tool]'s runs get Quest Graph (on unless switched off).
  bool questGraphFor(AgentTool tool) => _questGraphOn[tool] ?? true;

  void setQuestGraph(AgentTool tool, bool on) {
    _questGraphOn[tool] = on;
    _saveSettings();
    notifyListeners();
  }

  Future<void> refreshCodexUsage() async {
    if (chat.isPreview || _disposed || !_refreshingUsage.add(AgentTool.codex)) {
      return;
    }
    final threadId = chat.stats(AgentTool.codex).sessionId;
    usageStatus[AgentTool.codex] = 'Checking account usage…';
    notifyListeners();
    try {
      final exe = _locator.codex();
      if (exe == null) throw StateError('Codex CLI not found.');
      final usage = await _codexUsageReader(exe, threadId);
      if (_disposed) return;
      chat.setUsagePercent(
        AgentTool.codex,
        usage.percent,
        resets: usage.resetsAt == null
            ? null
            : formatResetTime(usage.resetsAt!),
      );
      usageStatus[AgentTool.codex] = usage.percent == null
          ? 'No account allowance reported. Check Codex sign-in.'
          : 'Account usage · most-used limit window';
      if (threadId != null &&
          chat.stats(AgentTool.codex).sessionId == threadId &&
          usage.contextTokens != null &&
          usage.contextWindow != null) {
        final event = ContextSnapshot(
          usage.contextTokens!,
          window: usage.contextWindow,
        );
        chat.applyEvent(AgentTool.codex, event);
        _record({'t': 'event', 'tool': 'codex', 'e': eventToJson(event)});
      }
    } on Object {
      if (!_disposed) {
        chat.setUsagePercent(AgentTool.codex, null);
        usageStatus[AgentTool.codex] =
            'Usage check failed. Check Codex sign-in and connection, then refresh.';
      }
    } finally {
      _refreshingUsage.remove(AgentTool.codex);
      if (!_disposed) notifyListeners();
    }
  }

  /// The role the agents play right now (kept in the chat).
  RoleConfig get role => chat.role;

  /// Starts processes; replaced by a fake in tests.
  final ProcessStarter? starter;

  /// Where quests are saved; null keeps nothing.
  final QuestStore? store;

  /// Codex's models, read from its own cache file.
  final List<ModelOption> codexModels;

  List<ModelOption> modelsFor(AgentTool tool) =>
      tool == AgentTool.claude ? claudeModels : codexModels;

  final Map<AgentTool, AgentSettings> _settings = {};

  /// The model and effort chosen for [tool] (defaults until changed).
  AgentSettings settingsFor(AgentTool tool) =>
      _settings[tool] ?? const AgentSettings();

  /// Picks a model; an effort the new model doesn't support is dropped.
  void setModel(AgentTool tool, ModelOption model) {
    final current = settingsFor(tool);
    final effort = current.effort;
    _settings[tool] = AgentSettings(
      model: model,
      effort: effort != null && model.efforts.contains(effort) ? effort : null,
      ponytail: current.ponytail,
    );
    _saveSettings();
    notifyListeners();
  }

  /// Picks [tool]'s Ponytail level, sent with each of its runs.
  void setPonytail(AgentTool tool, PonytailLevel level) {
    _settings[tool] = settingsFor(tool).copyWith(ponytail: level);
    _saveSettings();
    notifyListeners();
  }

  final PonytailInstall Function() _detectPonytail;
  PonytailInstall _ponytail = const PonytailInstall(
    claude: false,
    codex: false,
  );

  /// Whether Ponytail's plugin is enabled in each tool (checked on start-up
  /// and with every usage refresh).
  PonytailInstall get ponytail => _ponytail;

  void refreshPonytail() {
    if (chat.isPreview) return;
    _ponytail = _detectPonytail();
    _mods = _modsFiles?.read() ?? const ClaudeMods();
    notifyListeners();
  }

  final ClaudeModsFiles? _modsFiles;
  ClaudeMods _mods = const ClaudeMods();

  /// The token-saving mods enabled in Claude Code (refreshed with Ponytail).
  ClaudeMods get mods => _mods;

  /// Switches a mod on or off for every Claude run (and the desktop app).
  void setModOn(String mod, bool on) {
    final files = _modsFiles;
    if (files == null) return;
    try {
      files.setOn(mod, on);
    } on FileSystemException {
      return; // left as it was; the switch shows the file's real state
    }
    _mods = files.read();
    notifyListeners();
  }

  /// Picks an effort level; null goes back to the model's default.
  void setEffort(AgentTool tool, String? effort) {
    final current = settingsFor(tool);
    _settings[tool] = effort == null
        ? current.withoutEffort()
        : current.copyWith(effort: effort);
    _saveSettings();
    notifyListeners();
  }

  AccessLevel _access = AccessLevel.approveForMe;

  /// How much the agents may do without approval, for both tools.
  AccessLevel get access => _access;

  void setAccess(AccessLevel level) {
    if (isBusy || level == _access) return;
    _access = level;
    _saveSettings();
    notifyListeners();
  }

  String? _questId;

  /// The saved quest shown in the chat, or null before the first prompt.
  String? get questId => _questId;
  final BranchReader _readBranch;
  final FileOpener _openFile;
  final GitRunner _git;

  /// Writes Quest Table's handoff into the project's HANDOFF.md, commits the
  /// work so far, and returns the handoff text for the next agent's prompt.
  /// Null in the preview or without a project.
  Future<String?> _writeHandoff({
    required AgentTool from,
    required AgentTool to,
    required String reason,
    required String quest,
  }) async {
    final dir = _projectDir;
    if (dir == null || chat.isPreview) return null;
    final stats = chat.stats(from);
    final fromName = '${role.speaker(from).name} (${from.label})';
    final toName = '${role.speaker(to).name} (${to.label})';

    final status = await _git(dir, ['status', '--short']);
    var diff = await _git(dir, ['diff', 'HEAD', '--stat']);
    if (!diff.ok) diff = await _git(dir, ['diff', '--stat']); // no commits yet
    final report = HandoffReport(
      project: projectName ?? dir,
      questId: _questId,
      questTitle: questTitle(quest),
      from: fromName,
      to: toName,
      reason: reason,
      objective: quest,
      time: DateTime.now(),
      lastReply: chat.items.reversed
          .whereType<AgentReply>()
          .where((reply) => reply.agent == from)
          .firstOrNull
          ?.text,
      lastStatus: stats.lastFailed == true
          ? 'the last run failed'
          : switch (stats.lastStatus) {
              RoleStatus.done => 'DONE',
              RoleStatus.needsFix => 'NEEDS_FIX',
              RoleStatus.blocked => 'BLOCKED',
              null => null,
            },
      changedFiles: [
        for (final path in stats.outputs)
          displayOutputPath(path, projectDir: dir),
      ],
      branch: _branch,
      gitStatus: status.ok ? status.output : null,
      diffStat: diff.ok ? diff.output : null,
      lastCheck: _lastCheck(from),
    ).toMarkdown();

    final file = File('$dir${Platform.pathSeparator}HANDOFF.md');
    try {
      final existing = file.existsSync() ? file.readAsStringSync() : null;
      file.writeAsStringSync(withHandoffSection(existing, report));
    } on FileSystemException catch (error) {
      _note("Couldn't write HANDOFF.md: ${error.message}");
      return report;
    }
    _note(await commitHandoff(_git, dir, 'handoff: $fromName → $toName'));
    return report;
  }

  /// The last test or analyze command [tool] ran in this quest, and whether
  /// it passed (as the agent ran it; the app doesn't re-run it).
  String? _lastCheck(AgentTool tool) {
    for (final item in chat.items.reversed) {
      if (item is! StepGroup || item.agent != tool) continue;
      for (final step in item.steps.reversed) {
        final command = '${step.use.input['command'] ?? ''}';
        if (!RegExp(r'\b(test|analyze)\b').hasMatch(command)) continue;
        final result = step.isRunning
            ? 'did not finish'
            : step.failed
            ? 'failed'
            : 'passed';
        return '`$command` $result';
      }
    }
    return null;
  }

  String? _branch;
  String? _branchDir;

  /// The project's current git branch, or null when unknown or not a repo.
  String? get branch => chat.isPreview ? 'master' : _branch;

  String? _projectDir;
  String? get projectDir => _projectDir;

  /// Each role's session per tool in this project, so follow-up prompts
  /// continue it. Keyed by role, so CLuhan never resumes Codey's session.
  final Map<(String, AgentTool), String> _sessionIds = {};

  AgentRun? _run;

  /// True while the role's done_when checks run after a DONE.
  bool _checking = false;
  bool _operating = false;
  bool _stopRequested = false;
  bool get _cancelled => _stopRequested || _disposed;
  bool get isBusy => _operating || _run != null || _checking;
  bool get isChecking => _checking;

  // Hold the slot through startup, usage refresh, checks and role handovers.
  Future<void> _operate(Future<void> Function() action) async {
    if (isBusy || _disposed) return;
    _operating = true;
    _stopRequested = false;
    notifyListeners();
    try {
      await action();
    } catch (_) {
      _stopRequested = true;
      rethrow;
    } finally {
      _operating = false;
      _afterRun();
    }
  }

  /// The check running right now, e.g. `flutter test`.
  String? runningCheck;

  int get _fileEdits =>
      AgentTool.values.fold(0, (sum, tool) => sum + chat.stats(tool).fileEdits);

  final CheckRunner _runCheck;

  /// Photos of the board card being started, or images pasted in the
  /// prompt bar: attached to the next run only.
  List<String> _photosForNextRun = const [];

  /// Queues images (e.g. pasted in the prompt bar) for the next run.
  void queueImages(List<String> images) {
    if (images.isEmpty) return;
    _photosForNextRun = [..._photosForNextRun, ...images];
  }

  /// Runs one command in a folder (checks, Spellbook spells). A passing fake
  /// in tests with fake agents.
  CheckRunner get commandRunner => _runCheck;

  /// The last quest Bernard sent, passed on when a handover happens.
  String? _lastQuest;

  String? get projectName {
    final dir = _projectDir;
    if (dir == null) return null;
    final parts = dir.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
    return parts.isEmpty ? dir : parts.last;
  }

  /// Opens a project folder with a fresh, empty quest.
  void openProject(String dir) {
    if (isBusy) return;
    _startFresh(dir);
    store?.touchProject(dir);
    chat.addSystemNote('Working in $dir');
    notifyListeners();
    unawaited(refreshClaudeUsage());
    unawaited(refreshBranch());
  }

  /// Starts a new quest in the same project: an empty chat, and the agents
  /// start new sessions instead of continuing the old ones.
  void newQuest() {
    final dir = _projectDir;
    if (isBusy || dir == null) return;
    _startFresh(dir);
    chat.addSystemNote('New quest in $dir');
    notifyListeners();
  }

  /// Reopens a saved quest: its project, its chat, and each agent's session
  /// so follow-up prompts continue where they stopped.
  void openQuest(QuestSummary quest) {
    final store = this.store;
    if (isBusy || store == null) return;
    final entries = store.load(quest.id);
    final sameProject =
        _projectDir != null && samePath(_projectDir!, quest.project);
    _startFresh(quest.project);
    _questId = quest.id;
    store.touchProject(quest.project);
    _replay(entries);
    notifyListeners();
    unawaited(refreshCodexUsage());
    if (!sameProject) {
      unawaited(refreshClaudeUsage());
      unawaited(refreshBranch());
    }
  }

  void _startFresh(String dir) {
    final current = _graph;
    if (current == null || !samePath(current.root, dir)) {
      current
        ?..removeListener(notifyListeners)
        ..dispose();
      unawaited(_mcp?.close());
      _mcp = null;
      final graph = _graph = graphFactory?.call(dir)
        ?..addListener(notifyListeners)
        ..start();
      if (graph != null) {
        final server = _mcp = QuestGraphMcpServer(graph: graph, git: _git);
        unawaited(server.start().then((_) => notifyListeners()));
      }
    }
    if (_projectDir == null || !samePath(_projectDir!, dir)) {
      _board?.removeListener(_boardChanged);
      _board = _boardStore?.load(dir)?..addListener(_boardChanged);
      _removeDoneFromCloud();
    }
    _projectDir = dir;
    if (!samePath(dir, _branchDir ?? '')) _branch = null;
    _sessionIds.clear();
    _lastQuest = null;
    _questId = null;
    chat.clear();
  }

  /// Saves one entry to the current quest's log.
  void _record(Map<String, Object?> entry) {
    final id = _questId;
    if (id != null) store?.append(id, entry);
  }

  /// A system note that's also saved with the quest.
  void _note(String text) {
    chat.addSystemNote(text);
    _record({'t': 'note', 'text': text});
  }

  /// Rebuilds the chat from a saved log, without running anything.
  void _replay(List<Map<String, Object?>> entries) {
    for (final entry in entries) {
      AgentTool? tool(String key) =>
          AgentTool.values.where((t) => t.name == entry[key]).firstOrNull;
      switch (entry['t']) {
        case 'role':
          final match = roles.where((r) => r.name == entry['name']);
          if (match.isNotEmpty) chat.setRole(match.first);
        case 'prompt':
          final agent = tool('agent');
          if (agent != null) chat.selectAgent(agent);
          final text = '${entry['text'] ?? ''}';
          chat.addPrompt(text);
          _lastQuest = text;
        case 'note':
          chat.addSystemNote('${entry['text'] ?? ''}');
        case 'graphContext':
          final agent = tool('tool');
          if (agent != null) chat.stats(agent).graphContexts += 1;
        case 'run':
          final agent = tool('tool');
          if (agent != null && entry['ponytail'] is String) {
            chat.stats(agent).ponytail = entry['ponytail'] as String;
          }
        case 'handover':
          final from = tool('from');
          final to = tool('to');
          if (from != null && to != null) {
            chat.handOver(from: from, to: to, reason: '${entry['reason']}');
          }
        case 'event':
          final agent = tool('tool');
          final event = eventFromJson(entry['e']);
          if (agent == null || event == null) continue;
          if (event is SessionStarted) {
            _sessionIds[(role.name, agent)] = event.sessionId;
          }
          chat.applyEvent(agent, event);
      }
    }
    chat.finishReplay();
  }

  /// Switches to another role, e.g. from the Developers to CLuhan.
  void selectStaff(RoleConfig next, AgentTool tool) {
    if (isBusy) return;
    _selectStaff(next, tool);
  }

  void _selectStaff(RoleConfig next, AgentTool tool) {
    if (!roles.contains(next) || !next.order.contains(tool)) return;
    if (officeSelected) {
      managerSelected = false;
      hrSelected = false;
      notifyListeners();
    }
    if (identical(next, role)) {
      chat.selectAgent(tool);
    } else {
      _selectRole(next, agent: tool);
    }
  }

  void selectRole(RoleConfig next, {AgentTool? agent}) {
    if (isBusy) return;
    _selectRole(next, agent: agent);
  }

  void _selectRole(RoleConfig next, {AgentTool? agent}) {
    if (identical(next, role)) return;
    chat.setRole(next);
    if (agent != null && next.order.contains(agent)) chat.selectAgent(agent);
    _record({'t': 'role', 'name': next.name});
    final speaker = chat.activeSpeaker;
    _note('Now talking to ${speaker.name} · ${speaker.role}');
    notifyListeners();
  }

  /// A handover needs a second tool that plays the same role.
  bool canHandOver(AgentTool from) =>
      role.order.contains(from.other) && role.order.contains(from);

  Future<void> send(String quest) => _operate(() async {
    await _send(quest);
  });

  /// Runs one message; the last run's outcome, or null when nothing ran.
  Future<_RunOutcome?> _send(String quest) async {
    if (_cancelled) return null;
    chat.addPrompt(quest);
    if (chat.isPreview) {
      chat.addSystemNote(
        "This is the preview, so the quest wasn't sent to an agent.",
      );
      return null;
    }
    final dir = _projectDir;
    if (dir == null) {
      chat.addSystemNote('Choose a project folder first.');
      return null;
    }
    _startQuestIfNeeded(dir, quest);
    _record({'t': 'prompt', 'text': quest, 'agent': chat.activeAgent.name});
    _lastQuest = quest;
    final tool = _chooseAgent(chat.activeAgent);
    if (tool == null) return null;
    final editsBefore = _fileEdits;
    final outcome = await _runWithHandovers(tool, quest);
    // A plain answer changed nothing, so there's nothing to check.
    if (_fileEdits == editsBefore) return outcome;
    return _verify(outcome);
  }

  /// After STATUS: DONE, runs the role's `done_when` commands in the project
  /// (no tokens). A failure goes back to the agent with the real output, up
  /// to the role's `max_retries`; after that the quest counts as NEEDS_FIX.
  Future<_RunOutcome?> _verify(_RunOutcome? outcome) async {
    final dir = _projectDir;
    final checks = role.checks;
    if (dir == null || checks.isEmpty || chat.isPreview) return outcome;
    for (var attempt = 0; ; attempt++) {
      if (outcome == null || !outcome.done) return outcome;
      final failed = await _runChecks(checks, dir);
      if (_cancelled) return null;
      if (failed == null) return outcome;
      final agent = role.speaker(chat.activeAgent).name;
      if (attempt >= role.maxRetries) {
        _note(
          '`${failed.command}` still fails after '
          '${role.maxRetries} ${role.maxRetries == 1 ? 'retry' : 'retries'}, '
          "so this quest isn't done. Check the output above, or send "
          '$agent another message.',
        );
        return _RunOutcome(
          hitLimit: outcome.hitLimit,
          status: RoleStatus.needsFix,
        );
      }
      _note(
        'Retry ${attempt + 1} of ${role.maxRetries}: '
        'sending the `${failed.command}` output back to $agent.',
      );
      outcome = await _runWithHandovers(chat.activeAgent, retryPrompt(failed));
    }
  }

  /// Runs [checks] in order and stops at the first failure, which it returns.
  Future<CheckResult?> _runChecks(List<String> checks, String dir) async {
    _checking = true;
    notifyListeners();
    try {
      for (final command in checks) {
        if (_cancelled) return null;
        runningCheck = command;
        notifyListeners();
        final result = await _runCheck(command, dir);
        final seconds = result.duration.inSeconds;
        if (result.passed) {
          _note('✓ `$command` passed (${seconds}s)');
          continue;
        }
        _note(
          '✗ `$command` failed (exit ${result.exitCode}, ${seconds}s)'
          '${result.output.isEmpty ? '' : '\n${_lastLines(result.output, 12)}'}',
        );
        return result;
      }
      return null;
    } finally {
      _checking = false;
      runningCheck = null;
      notifyListeners();
    }
  }

  static String _lastLines(String text, int count) {
    final lines = text.split('\n');
    return lines
        .skip(lines.length > count ? lines.length - count : 0)
        .join('\n');
  }

  /// Whether [tool] is at or above the role's handover threshold. Unknown
  /// usage counts as available.
  bool _atThreshold(AgentTool tool) {
    final percent = chat.usagePercent(tool);
    return percent != null && percent >= role.handoverAt(tool);
  }

  String _usageText(AgentTool tool) {
    final resets = chat.usageResets(tool);
    return '${role.speaker(tool).name} is at '
        '${chat.usagePercent(tool)?.round()}%'
        '${resets == null ? '' : ' (resets $resets)'}';
  }

  /// Before a run: if [wanted] is at the threshold, hand over to the other
  /// agent first. Returns null, after explaining why, when nobody can take
  /// the quest without going over the threshold.
  AgentTool? _chooseAgent(AgentTool wanted) {
    if (!autoHandover || !_atThreshold(wanted)) return wanted;
    final other = wanted.other;
    if (canHandOver(wanted) && !_atThreshold(other)) {
      _recordHandover(
        from: wanted,
        to: other,
        reason:
            '${_usageText(wanted)}, over the '
            '${role.handoverAt(wanted).round()}% limit',
      );
      return other;
    }
    _note(
      canHandOver(wanted)
          ? 'Paused: ${_usageText(wanted)} and ${_usageText(other)}, both '
                'over the handover limit. Send again after a reset.'
          : 'Paused: ${_usageText(wanted)}, over the '
                '${role.handoverAt(wanted).round()}% limit, and has no backup '
                'in the ${role.name} role. Send again after a reset.',
    );
    return null;
  }

  /// Runs [tool], then hands over automatically while the quest isn't done
  /// and the agent hit its limit or crossed the threshold during the run.
  Future<_RunOutcome?> _runWithHandovers(AgentTool tool, String prompt) async {
    var current = tool;
    var nextPrompt = prompt;
    for (var hops = 0; ; hops++) {
      final outcome = await _runTool(current, nextPrompt);
      if (_cancelled) return null;
      if (outcome == null || !autoHandover || hops >= maxAutoHandovers) {
        return outcome;
      }
      // Finished, or still under the threshold: nothing to hand over now.
      // (A finished quest needs no continuation; the next message picks the
      // agent again before it runs.)
      if (!outcome.hitLimit && (outcome.done || !_atThreshold(current))) {
        return outcome;
      }
      final next = current.other;
      if (!canHandOver(current) || _atThreshold(next)) return outcome;
      final reason = outcome.hitLimit
          ? '${role.speaker(current).name} ran out of usage'
          : '${_usageText(current)}, over the '
                '${role.handoverAt(current).round()}% limit';
      _recordHandover(from: current, to: next, reason: reason);
      final quest = _lastQuest;
      if (quest == null) return outcome;
      final handoff = await _writeHandoff(
        from: current,
        to: next,
        reason: reason,
        quest: quest,
      );
      nextPrompt = continuationPrompt(
        from: current,
        quest: quest,
        handoff: handoff,
      );
      current = next;
    }
  }

  Future<void> _refreshUsageOf(AgentTool tool) => switch (tool) {
    AgentTool.claude => refreshClaudeUsage(),
    AgentTool.codex => refreshCodexUsage(),
  };

  void _recordHandover({
    required AgentTool from,
    required AgentTool to,
    required String reason,
  }) {
    chat.handOver(from: from, to: to, reason: reason);
    _record({
      't': 'handover',
      'from': from.name,
      'to': to.name,
      'reason': reason,
    });
  }

  /// The first prompt creates the saved quest, titled after that prompt.
  void _startQuestIfNeeded(String dir, String firstPrompt) {
    final store = this.store;
    if (_questId != null || store == null) return;
    _questId = store
        .createQuest(project: dir, title: questTitle(firstPrompt))
        .id;
    _record({'t': 'role', 'name': role.name});
    notifyListeners();
  }

  /// Hands the quest to the other tool and lets it continue from HANDOFF.md.
  Future<void> handOver() => _operate(() async {
    final notice = chat.limitNotice;
    final from = notice?.agent ?? chat.activeAgent;
    final to = from.other;
    if (!canHandOver(from)) {
      chat.addSystemNote(
        '${role.speaker(from).name} has no backup in the ${role.name} role.',
      );
      return;
    }
    final reason = notice != null
        ? '${role.speaker(from).name} ran out of usage'
        : 'Handed over by you';
    _recordHandover(from: from, to: to, reason: reason);
    final quest = _lastQuest;
    if (quest != null && _projectDir != null && !chat.isPreview) {
      final handoff = await _writeHandoff(
        from: from,
        to: to,
        reason: reason,
        quest: quest,
      );
      final outcome = await _runWithHandovers(
        to,
        continuationPrompt(from: from, quest: quest, handoff: handoff),
      );
      await _verify(outcome);
    }
  });

  void stop() {
    _stopRequested = true;
    _run?.stop();
    _board?.setAutoStart(false);
  }

  /// Files Quest Graph gives an agent up front, at most.
  static const graphContextFiles = 6;

  /// Adds Quest Graph's related files to [prompt] (spec 5.5): the app asks
  /// the index itself instead of hoping the agent calls quest_context. Kept
  /// small; unchanged when Quest Graph is off for [tool] or finds nothing.
  Future<String> _withGraphContext(AgentTool tool, String prompt) async {
    final graph = _graph;
    if (graph == null || !questGraphFor(tool) || chat.isPreview) return prompt;
    final List<SearchHit> hits;
    try {
      hits = await graph.searchAny(
        _lastQuest ?? prompt,
        limit: graphContextFiles,
      );
    } on Object {
      return prompt; // the index is optional; never block a run on it
    }
    if (hits.isEmpty) return prompt;
    chat.stats(tool).graphContexts += 1;
    _record({'t': 'graphContext', 'tool': tool.name, 'files': hits.length});
    return '$prompt\n\n${graphContextSection(hits)}';
  }

  /// Puts a tester's ISSUE: lines on the board's Issues panel.
  void _reportIssues(
    AgentTool tool,
    List<({String title, String text})> issues,
  ) {
    final board = _board;
    if (board == null || issues.isEmpty) return;
    final finder = role.speaker(tool).name;
    final added = board.addIssues([
      for (final i in issues)
        (
          title: i.title,
          text: [
            if (i.text.isNotEmpty) i.text,
            'Found by $finder',
          ].join('\n\n'),
        ),
    ]);
    if (added > 0) {
      _note(
        "$finder put $added ${added == 1 ? 'issue' : 'issues'} on "
        "${manager.short}'s board",
      );
    }
  }

  /// Runs one agent process; null when it couldn't start.
  Future<_RunOutcome?> _runTool(AgentTool tool, String prompt) async {
    if (_cancelled) return null;
    final executable = switch (tool) {
      AgentTool.claude => _locator.claude(),
      AgentTool.codex => _locator.codex(),
    };
    if (executable == null) {
      _note(
        "Couldn't find ${tool.label} on this PC. "
        '${tool == AgentTool.claude ? 'Install it with npm and log in.' : 'Open the Codex app once so it records its path.'}',
      );
      return null;
    }

    final key = (role.name, tool);
    final resumeId = _sessionIds[key];
    // A card's photos go with its first run only.
    final photos = _photosForNextRun;
    _photosForNextRun = const [];
    final briefed = await _withGraphContext(tool, prompt);
    if (_cancelled) return null;
    final command = switch (tool) {
      AgentTool.claude => AgentCommand.claude(
        executable: executable,
        prompt: briefed,
        role: role,
        resumeSessionId: resumeId,
        settings: settingsFor(tool),
        access: _access,
        questGraph: questGraphFor(tool) ? _mcp?.url : null,
        images: photos,
      ),
      AgentTool.codex => AgentCommand.codex(
        executable: executable,
        prompt: briefed,
        role: role,
        resumeSessionId: resumeId,
        settings: settingsFor(tool),
        access: _access,
        questGraph: questGraphFor(tool) ? _mcp?.url : null,
        images: photos,
        ponytailInstalled: _ponytail.forTool(tool),
      ),
    };

    // Which optimizations this run had, for comparing quests later.
    final ponytailLevel = _ponytail.forTool(tool)
        ? settingsFor(tool).ponytail.name
        : 'not installed';
    chat.stats(tool).ponytail = ponytailLevel;
    _record({
      't': 'run',
      'tool': tool.name,
      'ponytail': ponytailLevel,
      'questGraph': questGraphFor(tool) && _mcp?.url != null,
    });

    final AgentRun run;
    try {
      run = await _start(tool, command, _projectDir!);
    } on ProcessException catch (error) {
      _note("Couldn't start ${tool.label}: ${error.message}");
      return null;
    }

    _run = run;
    if (_cancelled) run.stop();
    // The agent edits files now; index once afterwards instead of on
    // every save.
    _graph?.pause();
    notifyListeners();
    var hitLimit = false;
    RoleStatus? status;
    var issues = const <({String title, String text})>[];
    try {
      await for (final event in run.events) {
        if (_disposed) continue;
        if (event is SessionStarted) _sessionIds[key] = event.sessionId;
        if (event is RateLimitStatus && event.isLimited) {
          hitLimit = true;
          chat.setUsagePercent(tool, 100);
        }
        if (event is RunFinished) {
          status = event.isError ? null : parseStatusLine(event.text);
          if (!event.isError && role.issuesToBoard) {
            issues = parseIssues(event.text);
          }
        }
        chat.applyEvent(tool, event);
        _record({'t': 'event', 'tool': tool.name, 'e': eventToJson(event)});
      }
    } finally {
      _run = null;
      run.stop();
      _graph?.resume();
    }
    if (_cancelled) return null;
    _reportIssues(tool, issues);
    notifyListeners();

    // An agent may have switched or created a branch.
    unawaited(refreshBranch());
    // Awaited: the automatic handover decides on the fresh number.
    await _refreshUsageOf(tool);
    return _RunOutcome(hitLimit: hitLimit, status: status);
  }

  /// Updates the Claude pill from `claude -p "/usage"` (no tokens used).
  /// Failed checks are marked unavailable instead of retaining stale data.
  Future<void> refreshClaudeUsage() async {
    if (chat.isPreview ||
        _disposed ||
        !_refreshingUsage.add(AgentTool.claude)) {
      return;
    }
    usageStatus[AgentTool.claude] = 'Checking account usage…';
    notifyListeners();
    final executable = _locator.claude();
    AgentRun? usageRun;
    var received = false;
    try {
      if (executable == null) throw StateError('Claude CLI not found.');
      final run = await _start(
        AgentTool.claude,
        AgentCommand.claudeUsage(executable),
        _projectDir ?? Directory.systemTemp.path,
      );
      usageRun = run;
      await for (final event in run.events.timeout(
        const Duration(seconds: 30),
      )) {
        if (_disposed) break;
        if (event is RunFinished && !event.isError) {
          final session = ClaudeUsageReport.parse(event.text)?.session;
          if (session != null) {
            received = true;
            chat.setUsagePercent(
              AgentTool.claude,
              session.percentUsed,
              resets: session.resetsText,
            );
          }
        }
      }
    } on Object {
      // Report unavailable data instead of silently retaining a stale percentage.
    } finally {
      usageRun?.stop();
      _refreshingUsage.remove(AgentTool.claude);
      if (!_disposed) {
        if (!received) chat.setUsagePercent(AgentTool.claude, null);
        usageStatus[AgentTool.claude] = received
            ? 'Account session usage'
            : 'Usage check failed. Check Claude sign-in and connection, then refresh.';
        notifyListeners();
      }
    }
  }

  Future<void> refreshBranch() async {
    final dir = _projectDir;
    if (dir == null || chat.isPreview) return;
    final branch = await _readBranch(dir);
    if (dir != _projectDir) return; // another project was opened meanwhile
    _branch = branch;
    _branchDir = dir;
    notifyListeners();
  }

  /// Opens a file an agent made, with its default Windows app. Relative
  /// paths are taken from the project folder.
  Future<void> openOutput(String path) async {
    final dir = _projectDir;
    if (chat.isPreview) return;
    await _openFile(resolveOutputPath(path, projectDir: dir));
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

/// A Windows path for an output: absolute paths stay as they are, relative
/// ones are joined to the project folder; forward slashes become backslashes.
String resolveOutputPath(String path, {String? projectDir}) {
  final isAbsolute = RegExp(r'^([A-Za-z]:)?[\\/]').hasMatch(path);
  final full = isAbsolute || projectDir == null ? path : '$projectDir\\$path';
  return full.replaceAll('/', '\\');
}

/// Shows an output relative to the project folder when it's inside it,
/// e.g. `lib/main.dart` instead of the full path.
String displayOutputPath(String path, {String? projectDir}) {
  if (projectDir == null) return path;
  final full = resolveOutputPath(path, projectDir: projectDir);
  final prefix = '${projectDir.replaceAll('/', '\\')}\\';
  return full.toLowerCase().startsWith(prefix.toLowerCase())
      ? full.substring(prefix.length).replaceAll('\\', '/')
      : full;
}

/// The "related files" section Quest Graph adds to a prompt.
String graphContextSection(List<SearchHit> hits) {
  String short(String snippet) {
    final flat = snippet.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length <= 160 ? flat : '${flat.substring(0, 157)}…';
  }

  return [
    'Quest Graph (a local index of this project) found these files related '
        'to the quest. Start with them and read only what you need; use the '
        'quest_graph tools to look further:',
    for (final hit in hits) '- `${hit.path}`: ${short(hit.snippet)}',
  ].join('\n');
}

/// A quest's title: the first line of its first prompt, shortened.
String questTitle(String prompt) {
  final line = prompt
      .trim()
      .split(RegExp(r'\r?\n'))
      .first
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return line.length <= 60 ? line : '${line.substring(0, 57).trimRight()}…';
}

/// How a run ended, for the automatic handover.
class _RunOutcome {
  const _RunOutcome({required this.hitLimit, required this.status});

  /// The tool reported that its usage limit was reached.
  final bool hitLimit;

  /// The STATUS line of a run that finished without error, if any.
  final RoleStatus? status;

  /// The run finished without error and ended with `STATUS: DONE`.
  bool get done => status == RoleStatus.done;
}

/// Reads a folder's current git branch.
typedef BranchReader = Future<String?> Function(String dir);

/// Opens a file with its default app.
typedef FileOpener = Future<void> Function(String path);

Future<String?> _gitBranch(String dir) async {
  try {
    final result = await Process.run('git', [
      'rev-parse',
      '--abbrev-ref',
      'HEAD',
    ], workingDirectory: dir);
    final branch = '${result.stdout}'.trim();
    return result.exitCode == 0 && branch.isNotEmpty ? branch : null;
  } on ProcessException {
    return null;
  }
}

/// Explorer opens a file with whatever app Windows uses for it. It reports
/// exit code 1 even on success, so the result is ignored.
Future<void> _openWithWindows(String path) async {
  try {
    await Process.run('explorer.exe', [path]);
  } on ProcessException {
    // Nothing to do: the panel just doesn't open anything.
  }
}

/// What the next tool is told when it takes over a quest.
String continuationPrompt({
  required AgentTool from,
  required String quest,
  String? handoff,
}) =>
    'You are taking over this quest from ${from.label}, which stopped before '
    'finishing (it ran out of usage). Read HANDOFF.md, then run `git status` '
    'and `git diff` to see the unfinished work, and continue from there.\n\n'
    'The original quest was:\n\n$quest'
    '${handoff == null ? '' : '\n\nQuest Table wrote this handoff (also at the '
              'top of HANDOFF.md):\n\n$handoff'}';
