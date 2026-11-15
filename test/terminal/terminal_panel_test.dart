import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_screen.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/terminal/shell.dart';
import 'package:quest_table/theme/app_theme.dart';

import '../support/fake_process.dart';

/// A shell that records what's typed and can be told to exit.
class FakeShell implements ShellProcess {
  FakeShell(this.workingDirectory);

  final String? workingDirectory;
  final _output = StreamController<String>();
  final _exit = Completer<int>();
  final typed = <String>[];
  bool killed = false;

  @override
  Stream<String> get output => _output.stream;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  void write(String data) => typed.add(data);

  @override
  void resize(int rows, int columns) {}

  @override
  void kill() {
    killed = true;
    if (!_exit.isCompleted) _exit.complete(-1);
  }
}

void main() {
  late List<FakeShell> shells;

  Future<QuestSession> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    shells = [];

    final session = QuestSession(
      chat: ChatController(),
      locator: FakeLocator(),
      starter: FakeStarter((_, _) => FakeProcess()).start,
      branchReader: (dir) async => 'main',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildQuestTheme(Brightness.light),
        home: ChatScreen(
          session: session,
          shellStarter:
              ({required workingDirectory, required rows, required columns}) {
                final shell = FakeShell(workingDirectory);
                shells.add(shell);
                return shell;
              },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('opens with one PowerShell tab in the project folder', (
    tester,
  ) async {
    final session = await pumpScreen(tester);
    session.openProject(r'C:\flutterapps\demo');
    await tester.pumpAndSettle();
    expect(shells, isEmpty); // nothing starts until the panel opens

    await tester.tap(find.byTooltip('Show terminal (Ctrl+`)'));
    await tester.pumpAndSettle();

    expect(find.text('Terminal 1'), findsOneWidget);
    expect(shells.single.workingDirectory, r'C:\flutterapps\demo');
  });

  testWidgets('new tabs, closing tabs, and hiding keeps them running', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('Show terminal (Ctrl+`)'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('New terminal'));
    await tester.pumpAndSettle();
    expect(find.text('Terminal 2'), findsOneWidget);
    expect(shells, hasLength(2));

    // Hiding the panel doesn't stop the shells.
    await tester.tap(find.byTooltip('Hide terminal (Ctrl+`)'));
    await tester.pumpAndSettle();
    expect(shells.any((s) => s.killed), isFalse);

    await tester.tap(find.byTooltip('Show terminal (Ctrl+`)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close Terminal 1'));
    await tester.pumpAndSettle();
    expect(shells.first.killed, isTrue);
    expect(find.text('Terminal 1'), findsNothing);
    expect(find.text('Terminal 2'), findsOneWidget);

    // Closing the last tab hides the panel.
    await tester.tap(find.byTooltip('Close Terminal 2'));
    await tester.pumpAndSettle();
    expect(shells.last.killed, isTrue);
    expect(find.byTooltip('Show terminal (Ctrl+`)'), findsOneWidget);
  });

  testWidgets('Ctrl+` toggles the terminal', (tester) async {
    await pumpScreen(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.backquote);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('Terminal 1'), findsOneWidget);
    expect(find.byTooltip('Hide terminal (Ctrl+`)'), findsOneWidget);
  });
}
