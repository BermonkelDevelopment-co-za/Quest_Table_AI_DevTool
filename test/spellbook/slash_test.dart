import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/main.dart';
import 'package:quest_table/roles/role_config.dart';
import 'package:quest_table/spellbook/spellbook.dart';

import '../support/fake_process.dart';

void main() {
  test('"/word" finds spells by name or by any word of it', () {
    List<String> slashes(String text) => [
      for (final s in spellsFor(text)) s.slash,
    ];
    expect(slashes('/'), ['new-flutter-app']);
    expect(slashes('/new'), ['new-flutter-app']);
    expect(slashes('/flutter'), ['new-flutter-app']);
    expect(slashes('/new-flutter-app'), ['new-flutter-app']);
    expect(slashes('/nothing'), isEmpty);
    // Normal messages and "/usage"-style text with more words aren't spells.
    expect(slashes('new flutter app'), isEmpty);
    expect(slashes('/new please'), isEmpty);
  });

  testWidgets('typing /new shows the spell above the bar; Enter casts it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final starter = FakeStarter((_, _) => FakeProcess());
    final session = QuestSession(
      chat: ChatController(role: RoleConfig.basic, isPreview: true),
      locator: FakeLocator(),
      starter: starter.start,
    );
    await tester.pumpWidget(QuestTableApp(session: session));
    await tester.pumpAndSettle();

    final bar = find.byType(TextField).first;
    await tester.enterText(bar, '/new');
    await tester.pump();
    expect(find.text('/new-flutter-app'), findsOneWidget);
    expect(find.text('Enter · no usage'), findsOneWidget);

    await tester.tap(bar);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('New Flutter app'), findsOneWidget); // the dialog
    expect(find.text('/new-flutter-app'), findsNothing); // bar cleared
    expect(starter.started, isEmpty); // no agent, no usage
    expect(session.chat.items, isEmpty); // nothing sent to the chat
  });
}
