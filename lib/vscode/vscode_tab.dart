import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_windows/webview_windows.dart';

import '../chat/quest_session.dart';
import '../chatgpt/chatgpt_tab.dart';
import '../theme/app_theme.dart';
import 'vscode_server.dart';

/// The VS Code tab: your real VS Code (extensions and all) on the open
/// project, served locally by `code serve-web` and shown in WebView2.
class VsCodeTab extends StatefulWidget {
  const VsCodeTab({required this.session, super.key});

  final QuestSession session;

  static const licenseUrl = 'https://code.visualstudio.com/license/server';

  @override
  State<VsCodeTab> createState() => _VsCodeTabState();
}

class _VsCodeTabState extends State<VsCodeTab> {
  VsCodeServer? _server;
  WebviewController? _controller;
  String? _error;
  bool _starting = false;

  bool get _supported => !kIsWeb && Platform.isWindows;
  QuestSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _session.addListener(_projectChanged);
    if (_supported && _session.vscodeAccepted) _start();
  }

  @override
  void dispose() {
    _session.removeListener(_projectChanged);
    _controller?.dispose();
    _server?.stop();
    super.dispose();
  }

  /// Switching projects reopens VS Code on the new folder.
  void _projectChanged() {
    final dir = _session.projectDir;
    final server = _server;
    if (dir != null && server != null && server.folder != dir && !_starting) {
      _start();
    }
  }

  Future<void> _start() async {
    final dir = _session.projectDir;
    if (dir == null) return;
    final cli = VsCodeServer.findCli();
    if (cli == null) {
      setState(
        () => _error = "VS Code isn't installed (code-tunnel.exe not found).",
      );
      return;
    }
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      final server = _server ??= VsCodeServer(cli);
      final url = await server.start(
        dir,
        onLog: () {
          if (mounted) setState(() {});
        },
      );
      await ChatGptTab.ensureEnvironment();
      final controller = _controller ?? WebviewController();
      if (_controller == null) await controller.initialize();
      await controller.loadUrl('$url');
      if (!mounted) return;
      setState(() => _controller = controller);
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
    if (mounted) setState(() => _starting = false);
  }

  void _accept() {
    _session.setVscodeAccepted(true);
    _start();
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final muted = TextStyle(color: quest.muted, fontSize: 14);
    if (!_supported) {
      return Center(
        child: Text('The VS Code tab works in the Windows app.', style: muted),
      );
    }
    if (!_session.vscodeAccepted) return _licence(quest, muted);
    if (_session.projectDir == null) {
      return Center(
        child: Text('Open a project to edit it in VS Code here.', style: muted),
      );
    }
    if (_error case final error?) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text("Couldn't start VS Code.", style: muted),
              const SizedBox(height: 6),
              SelectableText(error, style: monoStyle(context, size: 12)),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _start, child: const Text('Try again')),
            ],
          ),
        ),
      );
    }
    final controller = _controller;
    if (controller == null || _starting) {
      final log = _server?.log ?? const <String>[];
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(
              'Starting VS Code on ${_session.projectName}… '
              '(the first time it downloads its web server)',
              style: muted,
            ),
            if (log.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                log.last,
                style: monoStyle(context, size: 11.5),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      );
    }
    return Webview(controller);
  }

  Widget _licence(QuestColors quest, TextStyle muted) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'VS Code in Quest Table',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              Text(
                'This runs your installed VS Code as a local web page '
                '(code serve-web), only reachable from this PC with a secret '
                'token. The first start downloads the VS Code web server '
                'from Microsoft (around 100 MB).',
                style: muted,
              ),
              const SizedBox(height: 10),
              Text(
                'Starting it means you accept the Visual Studio Code Server '
                'licence:',
                style: muted,
              ),
              SelectableText(
                VsCodeTab.licenseUrl,
                style: TextStyle(color: quest.accent),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: _accept,
                  child: const Text('Accept and start'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
