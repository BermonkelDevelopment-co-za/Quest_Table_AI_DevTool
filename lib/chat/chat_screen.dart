import 'dart:math';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../agents/status_line.dart';
import '../board/board.dart';
import '../board/board_panel.dart';
import '../chatgpt/chatgpt_tab.dart';
import '../game/climber_panel.dart';
import '../game/runner_strip.dart';
import '../graph/quest_graph_panel.dart';
import '../hr/hr_panel.dart';
import '../jutsu/jutsu_panel.dart';
import '../terminal/shell.dart';
import '../terminal/terminal_panel.dart';
import '../spellbook/spellbook.dart';
import '../theme/app_theme.dart';
import '../theme/galaxy_backdrop.dart';
import 'chat_controller.dart';
import 'chat_item.dart';
import 'quest_session.dart';
import 'widgets/chat_entries.dart';
import 'widgets/composer.dart';
import 'widgets/insights_panel.dart';
import 'widgets/plan_card.dart';
import 'widgets/question_card.dart';
import 'widgets/quest_sidebar.dart';
import 'widgets/start_card.dart';
import 'widgets/walking_wizard.dart';
import 'widgets/limit_card.dart';
import 'widgets/message_markdown.dart';
import 'widgets/step_group_tile.dart';

/// The main screen: a header with the Quests / ChatGPT switch, then either
/// the quest chat (conversation, limit card, prompt box) or the ChatGPT tab.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    required this.session,
    this.shellStarter = startShell,
    super.key,
  });

  final QuestSession session;

  /// Starts the terminal's shells; replaced by a fake in tests.
  final ShellStarter shellStarter;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  static const _columnWidth = 780.0;

  _Tab _tab = _Tab.quests;

  /// The ChatGPT tab is only built once opened, so it uses no data before.
  bool _chatGptOpened = false;

  bool _insightsOpen = false;
  bool _terminalOpen = false;

  void _toggleTerminal() {
    if (_tab != _Tab.quests) return;
    setState(() => _terminalOpen = !_terminalOpen);
  }

  bool _sidebarOpen = false;

  QuestSession get _session => widget.session;
  ChatController get _chat => widget.session.chat;

  @override
  void initState() {
    super.initState();
    _chat.addListener(_onChange);
    _session.addListener(_onChange);
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _chat.removeListener(_onChange);
    _session.removeListener(_onChange);
    super.dispose();
  }

  /// Ctrl+` toggles the terminal, like VS Code. Handled for the whole window,
  /// so it works whatever has focus (or when nothing does).
  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backquote &&
        HardwareKeyboard.instance.isControlPressed &&
        _tab == _Tab.quests) {
      _toggleTerminal();
      return true;
    }
    return false;
  }

  void _onChange() => setState(() {});

  void _selectTab(_Tab tab) => setState(() {
    _tab = tab;
    if (tab == _Tab.chatGpt) _chatGptOpened = true;
  });

  Future<void> _pickProject() async {
    if (_session.isBusy || _chat.isPreview) return;
    final dir = await getDirectoryPath(
      confirmButtonText: 'Open project',
      initialDirectory: _session.projectDir,
    );
    if (dir != null) _session.openProject(dir);
  }

  @override
  Widget build(BuildContext context) {
    final notice = _chat.limitNotice;
    final hasProject = _session.projectDir != null || _chat.isPreview;
    return Scaffold(
      body: _Backdrop(
        child: Material(
          type: MaterialType.transparency,
          child: SafeArea(
            child: Column(
              children: [
                _Header(
                  projectName: _chat.isPreview
                      ? 'quest_table'
                      : _session.projectName ?? 'Choose a project',
                  chat: _chat,
                  onPickProject: _pickProject,
                  tab: _tab,
                  onTabChanged: _selectTab,
                  sidebarOpen: _sidebarOpen,
                  onToggleSidebar: () =>
                      setState(() => _sidebarOpen = !_sidebarOpen),
                  insightsOpen: _insightsOpen,
                  onToggleInsights: () =>
                      setState(() => _insightsOpen = !_insightsOpen),
                  terminalOpen: _terminalOpen,
                  onToggleTerminal: _toggleTerminal,
                  session: _session,
                ),
                Expanded(
                  // A stack keeps the ChatGPT page alive while you're in Quests,
                  // so switching back doesn't reload it.
                  child: IndexedStack(
                    index: _tab.index,
                    children: [
                      Row(
                        children: [
                          QuestSidebar(
                            session: _session,
                            open: _sidebarOpen,
                            onOpenProject: _pickProject,
                          ),
                          Expanded(
                            child: Column(
                              children: [
                                Expanded(
                                  child: _questView(
                                    context,
                                    notice,
                                    hasProject,
                                  ),
                                ),
                                TerminalPanel(
                                  open: _terminalOpen,
                                  workingDirectory: _session.projectDir,
                                  onClose: () =>
                                      setState(() => _terminalOpen = false),
                                  shellStarter: widget.shellStarter,
                                ),
                              ],
                            ),
                          ),
                          InsightsPanel(session: _session, open: _insightsOpen),
                        ],
                      ),
                      _chatGptOpened ? const ChatGptTab() : const SizedBox(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _questView(
    BuildContext context,
    LimitNotice? notice,
    bool hasProject,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          Expanded(
            // Nothing asked yet (no project, or a new quest): the start card.
            // Otherwise the chat, reversed so it opens at the newest message
            // and stays there as new messages arrive.
            child: _windowCentered(
              _showStartCard && !_session.jutsuOpen
                  ? StartCard(session: _session, onChooseFolder: _pickProject)
                  : ListView(
                      reverse: true,
                      padding: EdgeInsets.only(
                        top: 24,
                        bottom: _session.jutsuOpen ? 0 : 24,
                      ),
                      children: [
                        // The jutsu scroll sits at the bottom of the chat, on
                        // the bar, and scrolls up with it when it's tall.
                        if (_session.jutsuOpen)
                          _centered(JutsuPanel(session: _session, open: true)),
                        for (final entry in _entries(context).reversed)
                          _centered(
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              child: entry,
                            ),
                          ),
                      ],
                    ),
            ),
          ),
          // Slides up from behind the bar while the Branch Master is picked;
          // the chat keeps at least ~200 px above it.
          BoardPanel(
            session: _session,
            open: _session.managerSelected,
            maxHeight: constraints.maxHeight - 360,
            onOpenProject: _chat.isPreview ? null : _pickProject,
          ),
          HrPanel(
            session: _session,
            open: _session.hrSelected,
            maxHeight: constraints.maxHeight - 360,
          ),
          // Same width and centring as the prompt bar, so it sits flush
          // on top of it.
          _windowCentered(
            _centered(
              ClimberPanel(
                session: _session,
                open: _session.climberOn,
                maxHeight: constraints.maxHeight - 220,
              ),
            ),
          ),
          _windowCentered(
            _centered(
              Column(
                children: [
                  QuestGraphPanel(
                    session: _session,
                    open: _session.graphOpen,
                    maxHeight: constraints.maxHeight - 260,
                  ),
                ],
              ),
            ),
          ),
          _windowCentered(
            _centered(
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  children: [
                    // The agent's step list while it works; slides away
                    // when the run ends.
                    AnimatedSize(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOutCubic,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        child: _session.isBusy && !_chat.plan.isEmpty
                            ? Padding(
                                key: const ValueKey('plan'),
                                padding: const EdgeInsets.only(bottom: 10),
                                child: PlanCard(plan: _chat.plan),
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                    ),
                    // A decision the agent is waiting for, as buttons.
                    if (_chat.question case final q? when !_session.isBusy) ...[
                      QuestionCard(
                        question: q,
                        speaker: _chat.activeSpeaker,
                        onAnswer: _session.send,
                        onDismiss: _chat.dismissQuestion,
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (BoardNote.visibleFor(_session) &&
                        !_otherWindowOnBar) ...[
                      BoardNote(session: _session),
                      const SizedBox(height: 10),
                    ],
                    if (notice != null && !_session.isBusy) ...[
                      LimitCard(
                        notice: notice,
                        from: _chat.role.speaker(notice.agent),
                        to: _session.canHandOver(notice.agent)
                            ? _chat.role.speaker(notice.agent.other)
                            : null,
                        onHandOver: _session.handOver,
                        onDismiss: _chat.dismissLimitNotice,
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (_session.miniGameNotice case final text?) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: context.quest.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: context.quest.violet.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                text,
                                style: const TextStyle(fontSize: 13.5),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Dismiss',
                              visualDensity: VisualDensity.compact,
                              iconSize: 16,
                              onPressed: _session.dismissMiniGameNotice,
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    // Once the chat has started, the little wizard leaves the
                    // start card and strolls along the top of the prompt bar.
                    // He steps off while another window sits on the bar
                    // instead (the board, jutsu scroll, HR or the climb),
                    // and comes back once it closes.
                    if (_session.gameOn)
                      _windowCenteredGame()
                    else if (!_showStartCard && !_otherWindowOnBar)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Transform.translate(
                          offset: const Offset(0, 5), // feet on the bar's edge
                          child: const WalkingWizard(height: 40, jumpIn: true),
                        ),
                      ),
                    Composer(
                      session: _session,
                      enabled: hasProject,
                      hintText: hasProject
                          ? null
                          : 'Choose a project folder at the top first…',
                      onSend: _session.send,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Builds the chat entries, adding an agent label whenever a different tool
  /// starts talking.
  List<Widget> _entries(BuildContext context) {
    final entries = <Widget>[];
    Speaker? lastSpeaker;

    void labelFor(Speaker speaker) {
      if (speaker.name != lastSpeaker?.name ||
          speaker.role != lastSpeaker?.role) {
        entries.add(AgentLabel(speaker));
        lastSpeaker = speaker;
      }
    }

    for (final item in _chat.items) {
      switch (item) {
        case UserPrompt():
          entries.add(
            UserPromptBubble(
              item,
              onSaveToBoard: _session.board == null
                  ? null
                  : () =>
                        _session.addCard(item.text, column: BoardColumn.ideas),
            ),
          );
          lastSpeaker = null;
        case AgentReply():
          labelFor(item.speaker);
          final text = withoutStatusLine(item.text);
          if (text.isNotEmpty) entries.add(MessageMarkdown(text));
        case StepGroup():
          labelFor(item.speaker);
          entries.add(StepGroupTile(item));
        case RunSummary():
          entries.add(RunSummaryLine(item));
        case HandoverNote():
          entries.add(HandoverDivider(item));
          lastSpeaker = null;
        case SystemNote():
          entries.add(SystemNoteLine(item));
      }
    }
    if (_session.isBusy && _chat.items.isNotEmpty) {
      entries.add(
        _WorkingLine(
          text: _session.runningCheck != null
              ? 'Running `${_session.runningCheck}`…'
              : '${_chat.activeSpeaker.name} is working…',
        ),
      );
    }
    return entries;
  }

  /// Keeps the chat and the prompt bar centred in the window instead of in
  /// the space left between the side panels, so they don't jump sideways
  /// when a panel opens. Never shifts it so far that it would slide under a panel.
  Widget _windowCentered(Widget child) {
    final left = _sidebarOpen ? QuestSidebar.width : 0.0;
    final right = _insightsOpen ? InsightsPanel.width : 0.0;
    // Where the area will be once the panels finish sliding.
    final targetArea = MediaQuery.sizeOf(context).width - left - right;
    final barWidth = min(_columnWidth, targetArea);
    final room = max(0.0, (targetArea - barWidth) / 2);
    final shift = ((right - left) / 2).clamp(-room, room);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: shift),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, dx, child) =>
          Transform.translate(offset: Offset(dx, 0), child: child),
      child: child,
    );
  }

  /// Stimulation I, standing on the prompt bar like the wizard does.
  Widget _windowCenteredGame() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Transform.translate(
      offset: const Offset(0, 5),
      child: RunnerStrip(session: _session),
    ),
  );

  /// Nothing asked yet (no project, or a new quest).
  bool get _showStartCard =>
      !_chat.items.any((item) => item is UserPrompt) && !_session.isBusy;

  /// The board, jutsu scroll, HR or the climb is sitting on the bar, so the
  /// wizard steps aside instead of overlapping it.
  bool get _otherWindowOnBar =>
      _session.climberOn ||
      _session.jutsuOpen ||
      _session.graphOpen ||
      _session.managerSelected ||
      _session.hrSelected;

  /// A full-width column of at most [_columnWidth], centred in the window.
  /// The full width makes short entries (like a step row) start at the left
  /// edge of the column instead of being centred on their own.
  Widget _centered(Widget child) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _columnWidth),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: child,
      ),
    ),
  );
}

/// "Codey is working…" while a run is in progress, or the check running.
class _WorkingLine extends StatelessWidget {
  const _WorkingLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Row(
      children: [
        SizedBox(
          width: 13,
          height: 13,
          child: CircularProgressIndicator(
            strokeWidth: 1.8,
            color: quest.accent,
          ),
        ),
        const SizedBox(width: 10),
        Text(text, style: TextStyle(fontSize: 13.5, color: quest.muted)),
      ],
    );
  }
}

enum _Tab { quests, chatGpt }

class _Header extends StatelessWidget {
  const _Header({
    required this.projectName,
    required this.chat,
    required this.onPickProject,
    required this.sidebarOpen,
    required this.onToggleSidebar,
    required this.tab,
    required this.onTabChanged,
    required this.insightsOpen,
    required this.onToggleInsights,
    required this.terminalOpen,
    required this.onToggleTerminal,
    required this.session,
  });

  final String projectName;
  final ChatController chat;
  final VoidCallback onPickProject;
  final bool sidebarOpen;
  final VoidCallback onToggleSidebar;
  final _Tab tab;
  final ValueChanged<_Tab> onTabChanged;
  final bool insightsOpen;
  final VoidCallback onToggleInsights;
  final bool terminalOpen;
  final VoidCallback onToggleTerminal;
  final QuestSession session;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: quest.border)),
      ),
      // Each side gets an equal share and shrinks to fit, so the tab switch
      // stays centred and nothing overflows in a narrow window.
      child: Row(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  _ArtButton(
                    'projects',
                    tooltip: sidebarOpen ? 'Hide quests' : 'Show quests',
                    open: sidebarOpen,
                    onPressed: tab == _Tab.quests ? onToggleSidebar : null,
                  ),
                  const SizedBox(width: 4),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: onPickProject,
                    child: Tooltip(
                      message: 'Open a project folder',
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.folder_outlined,
                              size: 18,
                              color: quest.accent,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              projectName,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Icon(
                              Icons.expand_more,
                              size: 18,
                              color: quest.muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (chat.isPreview) ...[
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: quest.border),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Preview · sample conversation',
                        style: TextStyle(fontSize: 12, color: quest.muted),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          _ThemeButton(session: session),
          const SizedBox(width: 4),
          SegmentedButton<_Tab>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(fontSize: 13),
            ),
            segments: const [
              ButtonSegment(
                value: _Tab.quests,
                icon: Image(
                  image: AssetImage('assets/topbar/quests.png'),
                  width: 26,
                  height: 26,
                ),
                label: Text('Quests'),
              ),
              ButtonSegment(
                value: _Tab.chatGpt,
                icon: Image(
                  image: AssetImage('assets/topbar/chatgpt.png'),
                  width: 26,
                  height: 26,
                ),
                label: Text('ChatGPT'),
              ),
            ],
            selected: {tab},
            onSelectionChanged: (selection) => onTabChanged(selection.single),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                children: [
                  for (final tool in AgentTool.values) ...[
                    const SizedBox(width: 8),
                    _UsagePill(tool: tool, percent: chat.usagePercent(tool)),
                  ],
                  const SizedBox(width: 6),
                  SpellbookButton(
                    session: session,
                    enabled: tab == _Tab.quests,
                  ),
                  _ArtButton(
                    'terminal',
                    tooltip: terminalOpen
                        ? 'Hide terminal (Ctrl+`)'
                        : 'Show terminal (Ctrl+`)',
                    open: terminalOpen,
                    onPressed: tab == _Tab.quests ? onToggleTerminal : null,
                  ),
                  _ArtButton(
                    'insights',
                    tooltip: insightsOpen ? 'Hide insights' : 'Show insights',
                    open: insightsOpen,
                    onPressed: tab == _Tab.quests ? onToggleInsights : null,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Codex ▰▰▰▱ 72%" in the header.
class _UsagePill extends StatelessWidget {
  const _UsagePill({required this.tool, required this.percent});

  final AgentTool tool;
  final double? percent;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final value = percent;
    final color = value == null
        ? quest.muted
        : value >= 90
        ? quest.removed
        : value >= 70
        ? quest.warning
        : quest.accent;

    return Tooltip(
      message: value == null
          ? '${tool.label} usage unavailable — refresh in Insights'
          : '${tool.label}: ${value.round()}% of the reported limit used',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          border: Border.all(color: quest.border),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tool.label,
              style: TextStyle(fontSize: 12.5, color: quest.muted),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 44,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: (value ?? 0) / 100,
                  minHeight: 5,
                  color: color,
                  backgroundColor: quest.border,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              value == null ? '–' : '${value.round()}%',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Switches between light and dark. Starts by following Windows; the choice
/// is saved with the other settings.
class _ThemeButton extends StatelessWidget {
  const _ThemeButton({required this.session});

  final QuestSession session;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return _ArtButton(
      dark ? 'light' : 'dark',
      tooltip: dark ? 'Light mode' : 'Dark mode',
      size: 32,
      onPressed: () =>
          session.setThemeMode(dark ? ThemeMode.light : ThemeMode.dark),
    );
  }
}

/// A header button drawn with the top-bar art (assets/topbar/): `<name>.png`,
/// `<name>_hover.png` on hover and, when [open] is set, `<name>_open.png`.
class _ArtButton extends StatefulWidget {
  const _ArtButton(
    this.name, {
    required this.tooltip,
    required this.onPressed,
    this.open,
    this.size = 28,
  });

  /// The square icons look bigger than the round theme one at the same size.
  final double size;
  final String name;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Null when the art has no open state.
  final bool? open;

  @override
  State<_ArtButton> createState() => _ArtButtonState();
}

class _ArtButtonState extends State<_ArtButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final state = widget.open == true
        ? '_open'
        : _hover && enabled
        ? '_hover'
        : '';
    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            onTap: widget.onPressed,
            child: Opacity(
              opacity: enabled ? 1 : 0.4,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Image.asset(
                  'assets/topbar/${widget.name}$state.png',
                  width: widget.size,
                  height: widget.size,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Galaxy in dark mode; the soft gradient in light mode.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? GalaxyBackdrop(child: child)
      : DecoratedBox(
          decoration: BoxDecoration(gradient: context.quest.backdrop),
          child: child,
        );
}
