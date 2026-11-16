import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_event.dart';
import 'package:quest_table/agents/status_line.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/main.dart';
import 'package:quest_table/roles/role_config.dart';

import '../support/fake_process.dart';

const _reply =
    'Two ways to store tasks.\n\n'
    'QUESTION: Which storage should the app use for now?\n'
    'OPTION: sqflite (recommended)\n'
    'OPTION: shared_preferences\n'
    'STATUS: BLOCKED';

RunFinished _finished(String text) =>
    RunFinished(isError: false, text: text, usage: const TokenUsage());

void main() {
  test('reads the question and its options', () {
    final q = AgentQuestion.parse(_reply)!;
    expect(q.text, 'Which storage should the app use for now?');
    expect(q.options, ['sqflite (recommended)', 'shared_preferences']);
    expect(AgentQuestion.parse('No question.\nSTATUS: DONE'), isNull);
    // The chat shows the explanation only.
    expect(withoutStatusLine(_reply), 'Two ways to store tasks.');
    expect(parseStatusLine(_reply), RoleStatus.blocked);
  });

  test('the controller keeps it until the next message', () {
    final chat = ChatController(role: RoleConfig.basic)
      ..applyEvent(AgentTool.claude, _finished(_reply));
    expect(chat.question?.options, hasLength(2));
    chat.addPrompt('sqflite');
    expect(chat.question, isNull);

    chat.applyEvent(AgentTool.claude, _finished(_reply));
    chat.dismissQuestion();
    expect(chat.question, isNull);
    chat.applyEvent(AgentTool.claude, _finished('Done.\nSTATUS: DONE'));
    expect(chat.question, isNull);
  });

  testWidgets('clicking an answer sends it to the agent', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final chat = ChatController(role: RoleConfig.basic, isPreview: true)
      ..addPrompt('Make the task app')
      ..applyEvent(AgentTool.claude, _finished(_reply));
    final session = QuestSession(
      chat: chat,
      locator: FakeLocator(),
      starter: FakeStarter((_, _) => FakeProcess()).start,
    );
    await tester.pumpWidget(QuestTableApp(session: session));
    await tester.pumpAndSettle();

    expect(find.textContaining('Which storage'), findsOneWidget);
    // The recommended answer is the filled button, without the marker.
    expect(find.widgetWithText(FilledButton, 'sqflite'), findsOneWidget);
    expect(
      find.widgetWithText(OutlinedButton, 'shared_preferences'),
      findsOneWidget,
    );
    expect(find.textContaining('QUESTION:'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'sqflite'));
    await tester.pumpAndSettle();
    final prompts = [
      for (final item in chat.items)
        if (item is UserPrompt) item.text,
    ];
    expect(prompts.last, 'sqflite');
    expect(find.textContaining('Which storage'), findsNothing);
  });
}
