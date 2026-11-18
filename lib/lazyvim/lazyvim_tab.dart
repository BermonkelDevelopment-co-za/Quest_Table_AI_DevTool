import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import '../chat/quest_session.dart';
import '../terminal/shell.dart';

/// The LazyVim tab: the installed Neovim on the open project, with the
/// VS Code-style LazyVim config from `config/lazyvim/`. That config lives in
/// its own folder (NVIM_APPNAME), so Bernard's own nvim config is untouched.
class LazyVimTab extends StatefulWidget {
  const LazyVimTab({required this.session, super.key});

  final QuestSession session;

  /// Under %LOCALAPPDATA%: config in QuestTable\lazyvim, plugins in
  /// QuestTable\lazyvim-data.
  static const appName = r'QuestTable\lazyvim';

  @override
  State<LazyVimTab> createState() => _LazyVimTabState();
}

class _LazyVimTabState extends State<LazyVimTab> {
  Terminal _terminal = Terminal(maxLines: 2000);
  ShellProcess? _nvim;
  StreamSubscription<String>? _output;
  String? _dir;
  bool _starting = false;

  QuestSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _session.addListener(_projectChanged);
  }

  @override
  void dispose() {
    _session.removeListener(_projectChanged);
    _stop();
    super.dispose();
  }

  /// Switching projects reopens Neovim on the new folder.
  void _projectChanged() {
    if (_session.projectDir == _dir) return;
    _stop();
    setState(() => _terminal = Terminal(maxLines: 2000));
  }

  void _stop() {
    _output?.cancel();
    _nvim?.kill();
    _nvim = null;
    _dir = null;
  }

  Future<void> _start() async {
    if (_starting || _nvim != null) return;
    _starting = true;
    final terminal = _terminal;
    final dir = _dir = _session.projectDir;
    try {
      await _installConfig();
      final nvim = startShell(
        workingDirectory: dir,
        rows: terminal.viewHeight,
        columns: terminal.viewWidth,
        executable: 'nvim',
        arguments: const ['.'],
        environment: const {'NVIM_APPNAME': LazyVimTab.appName},
      );
      if (nvim == null) {
        terminal.write('LazyVim works in the Windows app.\r\n');
        return;
      }
      _nvim = nvim;
      _output = nvim.output.listen(terminal.write);
      terminal.onOutput = nvim.write;
      terminal.onResize = (w, h, _, _) => nvim.resize(h, w);
      nvim.exitCode.then((code) {
        if (_nvim != nvim) return;
        _nvim = null;
        terminal.write('\r\n[Neovim closed. Click here to open it again.]\r\n');
      });
    } on Object catch (error) {
      terminal.write(
        "Couldn't start Neovim: $error\r\n"
        'Install it with: winget install Neovim.Neovim\r\n',
      );
    } finally {
      _starting = false;
    }
  }

  /// Writes the bundled config once; after that it's Bernard's to tweak.
  Future<void> _installConfig() async {
    if (kIsWeb) return;
    final root = Directory(
      '${Platform.environment['LOCALAPPDATA']}\\${LazyVimTab.appName}',
    );
    if (File('${root.path}\\init.lua').existsSync()) return;
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    const prefix = 'config/lazyvim/';
    for (final asset in manifest.listAssets()) {
      if (!asset.startsWith(prefix)) continue;
      final file = File('${root.path}\\${asset.substring(prefix.length)}');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(
        (await rootBundle.load(asset)).buffer.asUint8List(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_session.projectDir == null) {
      return const Center(child: Text('Open a project to edit it in LazyVim.'));
    }
    return GestureDetector(
      onTap: () => _start(),
      child: LayoutBuilder(
        builder: (context, _) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _nvim == null && _dir == null) _start();
          });
          return TerminalView(
            _terminal,
            key: ObjectKey(_terminal),
            autofocus: true,
            textStyle: const TerminalStyle(
              fontFamily: 'Consolas',
              fontSize: 14,
            ),
            padding: const EdgeInsets.all(6),
          );
        },
      ),
    );
  }
}
