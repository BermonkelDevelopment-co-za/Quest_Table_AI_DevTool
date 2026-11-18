import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/history/settings_store.dart';
import 'package:quest_table/main.dart';
import 'package:quest_table/roles/role_config.dart';
import 'package:quest_table/vscode/vscode_server.dart';

import '../support/fake_process.dart';

void main() {
  test('local only, with a secret token, on the project folder', () {
    final args = VsCodeServer.arguments(r'C:\flutterapps\demo', 'secret');
    expect(args.first, 'serve-web');
    expect(args, containsAllInOrder(['--host', '127.0.0.1']));
    expect(args, containsAllInOrder(['--connection-token', 'secret']));
    expect(
      args,
      containsAllInOrder(['--default-folder', r'C:\flutterapps\demo']),
    );
    expect(args, isNot(contains('--without-connection-token')));
  });

  test('reads the address it prints when ready', () {
    expect(
      VsCodeServer.readyUrl(
        'Web UI available at http://127.0.0.1:52341?tkn=abc',
      ),
      Uri.parse('http://127.0.0.1:52341?tkn=abc'),
    );
    expect(VsCodeServer.readyUrl('Downloading server 40%'), isNull);
    // The licence/privacy banner printed before it also has a URL in it;
    // that one must be ignored, or the tab loads that page instead.
    expect(
      VsCodeServer.readyUrl(
        '* the Visual Studio Code Server License Terms '
        '(https://aka.ms/vscode-server-license) and',
      ),
      isNull,
    );
    expect(
      VsCodeServer.readyUrl(
        '* the Microsoft privacy statement '
        '(https://privacy.microsoft.com/en-us/privacystatement).',
      ),
      isNull,
    );
  });

  testWidgets('the VS Code tab asks to accept the licence first', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = MemorySettingsStore();
    final session = QuestSession(
      chat: ChatController(role: RoleConfig.basic, isPreview: true),
      locator: FakeLocator(),
      starter: FakeStarter((_, _) => FakeProcess()).start,
      settingsStore: store,
    );
    await tester.pumpWidget(QuestTableApp(session: session));
    await tester.pumpAndSettle();

    await tester.tap(find.text('VS Code'));
    await tester.pumpAndSettle();
    // Not Windows in tests? The tab says so; on Windows it shows the licence.
    expect(
      find.text('Accept and start').evaluate().isNotEmpty ||
          find.textContaining('works in the Windows app').evaluate().isNotEmpty,
      isTrue,
    );
    expect(session.vscodeAccepted, isFalse);

    // Accepting is remembered.
    session.setVscodeAccepted(true);
    expect(store.saved['vscodeAccepted'], isTrue);
  });
}
