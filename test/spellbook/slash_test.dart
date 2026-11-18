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
  test('"/word" finds spells by name or any word of it, any case', () {
    List<String> slashes(String text) => [
      for (final s in spellsFor(text)) s.slash,
    ];
    const conjure = ['castConjureFlutter'];
    const both = ['castConjureFlutter', 'castConjureReact'];
    const all = [
      ...both,
      'castAccio',
      'castStimulation_I',
      'castStimulation_II',
    ];
    expect(slashes('/accio'), ['castAccio']);
    // "/" lists everything, the jutsu commands too.
    expect(slashes('/'), [...all.take(3), 'jutsuQuestGraph', ...all.skip(3)]);
    expect(slashes('/jutsu'), ['jutsuQuestGraph']);
    expect(slashes('/cast'), all);
    expect(slashes('/stim'), ['castStimulation_I', 'castStimulation_II']);
    expect(slashes('/castStimulation_II'), ['castStimulation_II']);
    expect(slashes('/react'), ['castConjureReact']);
    expect(slashes('/castConjureFlutter'), conjure);
    expect(slashes('/castconjureF'), conjure);
    expect(slashes('/conjure'), both);
    expect(slashes('/Flutter'), conjure);
    expect(slashes('/nothing'), isEmpty);
    // Normal messages and "/word" with more text after it aren't spells.
    expect(slashes('cast conjure'), isEmpty);
    expect(slashes('/castConjureFlutter please'), isEmpty);
  });

  testWidgets(
    'typing /castConjureF shows the spell above the bar; Enter casts it',
    (tester) async {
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
      await tester.enterText(bar, '/castConjureF');
      await tester.pump();
      expect(find.text('/castConjureFlutter'), findsOneWidget);
      expect(find.text('Enter · no usage'), findsOneWidget);

      await tester.tap(bar);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Conjure Flutter app'), findsOneWidget); // the dialog
      expect(find.text('/castConjureFlutter'), findsNothing); // bar cleared
      expect(starter.started, isEmpty); // no agent, no usage
      expect(session.chat.items, isEmpty); // nothing sent to the chat
    },
  );

  testWidgets('/castAccio opens the summoning search', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = QuestSession(
      chat: ChatController(role: RoleConfig.basic, isPreview: true),
      locator: FakeLocator(),
      starter: FakeStarter((_, _) => FakeProcess()).start,
    );
    await tester.pumpWidget(QuestTableApp(session: session));
    await tester.pumpAndSettle();
    final bar = find.byType(TextField).first;
    await tester.enterText(bar, '/castAccio');
    await tester.tap(bar);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Accio'), findsOneWidget);
    // No project (and so no Quest Graph) in the preview: it says so.
    expect(find.textContaining('Open a project first'), findsOneWidget);
  });
}
