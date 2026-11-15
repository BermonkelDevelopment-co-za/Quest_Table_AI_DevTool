import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import '../theme/app_theme.dart';
import 'shell.dart';

/// One terminal tab: what's on screen and the shell behind it.
class _TerminalTab {
  _TerminalTab(this.number);

  final int number;
  final terminal = Terminal(maxLines: 10000);
  final controller = TerminalController();
  ShellProcess? shell;
  StreamSubscription<String>? output;
  bool started = false;
  bool exited = false;

  String get title => 'Terminal $number';

  void dispose() {
    output?.cancel();
    if (!exited) shell?.kill();
    controller.dispose();
  }
}

/// Terminals at the bottom of the quest view, like VS Code: tabs of real
/// PowerShell sessions in the project folder. Slides up and down; tabs keep
/// running while the panel is hidden.
class TerminalPanel extends StatefulWidget {
  const TerminalPanel({
    required this.open,
    required this.workingDirectory,
    required this.onClose,
    this.shellStarter = startShell,
    super.key,
  });

  final bool open;

  /// New tabs start here (the open project), or in the home folder.
  final String? workingDirectory;
  final VoidCallback onClose;
  final ShellStarter shellStarter;

  @override
  State<TerminalPanel> createState() => _TerminalPanelState();
}

class _TerminalPanelState extends State<TerminalPanel> {
  static const _minHeight = 140.0;
  static const _maxHeight = 640.0;

  final List<_TerminalTab> _tabs = [];
  int _active = 0;
  int _nextNumber = 1;
  double _height = 300;

  @override
  void didUpdateWidget(TerminalPanel old) {
    super.didUpdateWidget(old);
    // The first tab opens the first time the panel does.
    if (widget.open && _tabs.isEmpty) _addTab();
  }

  @override
  void initState() {
    super.initState();
    if (widget.open) _addTab();
  }

  @override
  void dispose() {
    for (final tab in _tabs) {
      tab.dispose();
    }
    super.dispose();
  }

  void _addTab() {
    setState(() {
      _tabs.add(_TerminalTab(_nextNumber++));
      _active = _tabs.length - 1;
    });
  }

  void _closeTab(int index) {
    final tab = _tabs.removeAt(index);
    tab.dispose();
    setState(() {
      if (_tabs.isEmpty) {
        _active = 0;
        widget.onClose();
      } else {
        _active = _active.clamp(0, _tabs.length - 1);
      }
    });
  }

  /// Starts the shell once the view knows its size in rows and columns.
  void _startShell(_TerminalTab tab) {
    if (tab.started) return;
    tab.started = true;
    final terminal = tab.terminal;
    final ShellProcess? shell;
    try {
      shell = widget.shellStarter(
        workingDirectory: widget.workingDirectory,
        rows: terminal.viewHeight,
        columns: terminal.viewWidth,
      );
    } on Object catch (error) {
      terminal.write("Couldn't start PowerShell: $error\r\n");
      tab.exited = true;
      return;
    }
    if (shell == null) {
      terminal.write('The terminal works in the Windows app.\r\n');
      tab.exited = true;
      return;
    }
    tab.shell = shell;
    tab.output = shell.output.listen(terminal.write);
    shell.exitCode.then((code) {
      tab.exited = true;
      terminal.write('\r\n[PowerShell exited with code $code]\r\n');
      if (mounted) setState(() {});
    });
    terminal.onOutput = shell.write;
    terminal.onResize = (width, height, _, _) => shell!.resize(height, width);
  }

  /// Right-click copies the selection, or pastes when nothing is selected.
  Future<void> _copyOrPaste(_TerminalTab tab) async {
    final selection = tab.controller.selection;
    if (selection != null) {
      final text = tab.terminal.buffer.getText(selection);
      tab.controller.clearSelection();
      await Clipboard.setData(ClipboardData(text: text));
      return;
    }
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text != null) tab.terminal.paste(text);
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      height: widget.open ? _height : 0,
      decoration: BoxDecoration(
        color: quest.surface,
        border: Border(top: BorderSide(color: quest.border)),
      ),
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: _height,
          maxHeight: _height,
          child: Column(
            children: [
              _resizeHandle(quest),
              _tabBar(quest),
              Expanded(child: _activeView(context)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _resizeHandle(QuestColors quest) => MouseRegion(
    cursor: SystemMouseCursors.resizeRow,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (details) => setState(
        () => _height = (_height - details.delta.dy).clamp(
          _minHeight,
          _maxHeight,
        ),
      ),
      child: SizedBox(
        height: 6,
        child: Center(
          child: Container(
            width: 36,
            height: 3,
            decoration: BoxDecoration(
              color: quest.border,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _tabBar(QuestColors quest) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 0, 6, 4),
    child: Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (index, tab) in _tabs.indexed)
                  _TabChip(
                    title: tab.title,
                    selected: index == _active,
                    exited: tab.exited,
                    onTap: () => setState(() => _active = index),
                    onClose: () => _closeTab(index),
                  ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: 'New terminal',
          visualDensity: VisualDensity.compact,
          onPressed: _addTab,
          icon: const Icon(Icons.add, size: 20),
        ),
        IconButton(
          tooltip: 'Hide terminal',
          visualDensity: VisualDensity.compact,
          onPressed: widget.onClose,
          icon: const Icon(Icons.keyboard_arrow_down, size: 20),
        ),
      ],
    ),
  );

  Widget _activeView(BuildContext context) {
    if (_tabs.isEmpty) return const SizedBox();
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Every tab stays built so its shell keeps its size and scrollback;
    // only the active one is shown.
    return IndexedStack(
      index: _active,
      children: [
        for (final tab in _tabs)
          LayoutBuilder(
            builder: (context, _) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _startShell(tab);
              });
              return TerminalView(
                tab.terminal,
                key: ObjectKey(tab),
                controller: tab.controller,
                autofocus: widget.open,
                theme: dark ? _darkTheme : _lightTheme,
                textStyle: const TerminalStyle(
                  fontFamily: 'Consolas',
                  fontSize: 13.5,
                ),
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                onSecondaryTapDown: (_, _) => _copyOrPaste(tab),
              );
            },
          ),
      ],
    );
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
    required this.title,
    required this.selected,
    required this.exited,
    required this.onTap,
    required this.onClose,
  });

  final String title;
  final bool selected;
  final bool exited;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Material(
        color: selected ? quest.userBubble : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 5, 4, 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.terminal,
                  size: 15,
                  color: exited ? quest.removed : quest.muted,
                ),
                const SizedBox(width: 6),
                Text(title, style: const TextStyle(fontSize: 13)),
                const SizedBox(width: 2),
                IconButton(
                  tooltip: 'Close $title',
                  visualDensity: VisualDensity.compact,
                  iconSize: 15,
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.all(4),
                  onPressed: onClose,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A light terminal like Claude's, readable on the app's white surface.
const _lightTheme = TerminalTheme(
  cursor: Color(0xFF2B2B2B),
  selection: Color(0x556B4FBB),
  foreground: Color(0xFF1F1F1F),
  background: Color(0xFFFFFFFF),
  black: Color(0xFF1F1F1F),
  red: Color(0xFFC0392B),
  green: Color(0xFF2E8B57),
  yellow: Color(0xFF9A6700),
  blue: Color(0xFF2F6FD1),
  magenta: Color(0xFF8E44AD),
  cyan: Color(0xFF13808C),
  white: Color(0xFF8C8C8C),
  brightBlack: Color(0xFF6E6E6E),
  brightRed: Color(0xFFE04B3A),
  brightGreen: Color(0xFF2FA866),
  brightYellow: Color(0xFFB7791F),
  brightBlue: Color(0xFF3B82F6),
  brightMagenta: Color(0xFF6B4FBB),
  brightCyan: Color(0xFF1597A6),
  brightWhite: Color(0xFF3A3A3A),
  searchHitBackground: Color(0xFFFFE58F),
  searchHitBackgroundCurrent: Color(0xFFFFC53D),
  searchHitForeground: Color(0xFF000000),
);

const _darkTheme = TerminalTheme(
  cursor: Color(0xFFE6E6E6),
  selection: Color(0x66A48BEA),
  foreground: Color(0xFFDCDCDC),
  background: Color(0xFF252422),
  black: Color(0xFF1C1B1A),
  red: Color(0xFFE57368),
  green: Color(0xFF5FC48A),
  yellow: Color(0xFFE0A84A),
  blue: Color(0xFF6CA7F0),
  magenta: Color(0xFFC59BE8),
  cyan: Color(0xFF5BC0C8),
  white: Color(0xFFDCDCDC),
  brightBlack: Color(0xFF8A8580),
  brightRed: Color(0xFFF28B82),
  brightGreen: Color(0xFF81D9A5),
  brightYellow: Color(0xFFF2C46B),
  brightBlue: Color(0xFF8AB8F5),
  brightMagenta: Color(0xFFA48BEA),
  brightCyan: Color(0xFF7FD3DA),
  brightWhite: Color(0xFFFFFFFF),
  searchHitBackground: Color(0xFFFFE58F),
  searchHitBackgroundCurrent: Color(0xFFFFC53D),
  searchHitForeground: Color(0xFF000000),
);
