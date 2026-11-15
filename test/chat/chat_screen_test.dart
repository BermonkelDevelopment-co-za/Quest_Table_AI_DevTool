import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_event.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/main.dart';

void main() {
  Future<ChatController> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final chat = ChatController(isPreview: true);
    await tester.pumpWidget(QuestTableApp(chat: chat));
    await tester.pumpAndSettle();
    return chat;
  }

  /// Puts Codex in charge and out of usage, so the limit card shows.
  Future<void> limitCodex(WidgetTester tester, ChatController chat) async {
    chat
      ..selectAgent(AgentTool.codex)
      ..applyEvent(AgentTool.codex, const RateLimitStatus(status: 'rejected'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the sample quest with its handover', (tester) async {
    await pumpApp(tester);

    expect(find.text('quest_table'), findsOneWidget);
    expect(find.text('Preview · sample conversation'), findsOneWidget);

    // The sample already handed over, so no limit card is left.
    expect(find.text('Codex is out of usage'), findsNothing);

    // The chat opens at the newest message: Claude's finished run.
    expect(find.text('Done'), findsOneWidget);

    // The handover is further up.
    await tester.scrollUntilVisible(
      find.text('Quest passed from Codex to Claude'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Quest passed from Codex to Claude'), findsOneWidget);
  });

  testWidgets('a step group opens to show its steps', (tester) async {
    await pumpApp(tester);

    final group = find.text('Read 2 files, edited a file, ran a command');
    await tester.ensureVisible(group);
    expect(find.text('Read HANDOFF.md'), findsNothing);

    await tester.tap(group);
    await tester.pumpAndSettle();
    expect(find.text('Read HANDOFF.md'), findsOneWidget);
  });

  testWidgets('sending a prompt adds it and says agents are not connected', (
    tester,
  ) async {
    final chat = await pumpApp(tester);

    await tester.enterText(find.byType(TextField), 'Fix the login bug');
    await tester.pump();
    await tester.tap(find.byTooltip('Send (Enter)'));
    await tester.pumpAndSettle();

    expect(find.text('Fix the login bug'), findsOneWidget);
    expect(chat.items.last, isA<SystemNote>());
  });

  testWidgets('Wait dismisses the limit card', (tester) async {
    final chat = await pumpApp(tester);
    await limitCodex(tester, chat);
    expect(find.text('Codex is out of usage'), findsOneWidget);

    await tester.tap(find.text('Wait'));
    await tester.pumpAndSettle();
    expect(find.text('Codex is out of usage'), findsNothing);
    expect(chat.activeAgent, AgentTool.codex);
  });

  testWidgets('the limit card hands the quest to the other tool', (
    tester,
  ) async {
    final chat = await pumpApp(tester);
    await limitCodex(tester, chat);

    await tester.tap(find.text('Hand over to Claude'));
    await tester.pumpAndSettle();

    expect(find.text('Codex is out of usage'), findsNothing);
    expect(chat.activeAgent, AgentTool.claude);
    expect(chat.items.last, isA<HandoverNote>());
  });
}
