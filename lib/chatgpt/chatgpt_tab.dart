import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_windows/webview_windows.dart';

import '../theme/app_theme.dart';

/// chatgpt.com in a built-in browser (Windows WebView2), on Bernard's own
/// ChatGPT plan. It doesn't touch Codex usage, and the app can't read or
/// send its messages: it's just the website.
class ChatGptTab extends StatefulWidget {
  const ChatGptTab({super.key});

  static const homeUrl = 'https://chatgpt.com/';

  static bool _environmentReady = false;

  /// WebView2's environment can only be set up once per app run; the
  /// ChatGPT and VS Code tabs share it (and its saved logins).
  static Future<void> ensureEnvironment() async {
    if (_environmentReady) return;
    try {
      final localAppData = Platform.environment['LOCALAPPDATA'];
      await WebviewController.initializeEnvironment(
        userDataPath: localAppData == null
            ? null
            : '$localAppData\\QuestTable\\WebView2',
      );
    } on PlatformException {
      // Already set up earlier in this run.
    }
    _environmentReady = true;
  }

  @override
  State<ChatGptTab> createState() => _ChatGptTabState();
}

class _ChatGptTabState extends State<ChatGptTab> {
  WebviewController? _controller;
  String? _error;

  bool get _supported => !kIsWeb && Platform.isWindows;

  @override
  void initState() {
    super.initState();
    if (_supported) _start();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _error = null);
    try {
      await ChatGptTab.ensureEnvironment();

      final controller = WebviewController();
      await controller.initialize();
      // Google and Apple sign-in open popups; keep them in this tab.
      await controller.setPopupWindowPolicy(
        WebviewPopupWindowPolicy.sameWindow,
      );
      await controller.loadUrl(ChatGptTab.homeUrl);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final quest = context.quest;
    final muted = TextStyle(color: quest.muted, fontSize: 14);

    if (!_supported) {
      return Center(
        child: Text('The ChatGPT tab works in the Windows app.', style: muted),
      );
    }
    if (_error case final error?) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text("Couldn't open ChatGPT.", style: muted),
            const SizedBox(height: 4),
            Text(error, style: muted.copyWith(fontSize: 12)),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _start, child: const Text('Try again')),
          ],
        ),
      );
    }
    final controller = _controller;
    if (controller == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: quest.border)),
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Back',
                iconSize: 18,
                onPressed: controller.goBack,
                icon: const Icon(Icons.arrow_back),
              ),
              IconButton(
                tooltip: 'Reload',
                iconSize: 18,
                onPressed: controller.reload,
                icon: const Icon(Icons.refresh),
              ),
              IconButton(
                tooltip: 'New chat',
                iconSize: 18,
                onPressed: () => controller.loadUrl(ChatGptTab.homeUrl),
                icon: const Icon(Icons.home_outlined),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Your ChatGPT plan · separate from Codex usage',
                  style: muted.copyWith(fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: Webview(controller)),
      ],
    );
  }
}
