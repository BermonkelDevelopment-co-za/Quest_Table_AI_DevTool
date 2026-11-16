import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_run.dart';
import 'package:quest_table/agents/agent_settings.dart';
import 'package:quest_table/agents/claude/claude_stream_parser.dart';
import 'package:quest_table/agents/codex/codex_stream_parser.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/plan.dart';
import 'package:quest_table/chat/widgets/plan_card.dart';
import 'package:quest_table/roles/role_config.dart';
import 'package:quest_table/theme/app_theme.dart';

void main() {
  test('a real Claude run builds the step list, not chat steps', () {
    final chat = ChatController(role: RoleConfig.basic)..addPrompt('x');
    final parser = ClaudeStreamParser();
    final statuses = <String>[];
    for (final line in File(
      'test/fixtures/claude_tasks.jsonl',
    ).readAsLinesSync()) {
      for (final event in parser.parseLine(line)) {
        chat.applyEvent(AgentTool.claude, event);
        if (!chat.plan.isEmpty) {
          statuses.add(chat.plan.steps.map((s) => s.status.name).join(','));
        }
      }
    }
    expect([for (final s in chat.plan.steps) s.text], ['Write A', 'Write B']);
    expect(chat.plan.completed, 2);
    // It ticked off along the way: A in progress before it was done.
    expect(statuses, contains('inProgress,pending'));
    // ToolSearch, TaskCreate and TaskUpdate never show up as chat steps.
    expect(chat.items.whereType<StepGroup>(), isEmpty);
    expect(chat.stats(AgentTool.claude).toolCalls, 0);

    // A new message starts a fresh list.
    chat.addPrompt('next');
    expect(chat.plan.isEmpty, isTrue);
  });

  test("Codex's todo_list: the first open item is the current step", () {
    final chat = ChatController(role: RoleConfig.basic);
    final parser = CodexStreamParser();
    void feed(String line) {
      for (final event in parser.parseLine(line)) {
        chat.applyEvent(AgentTool.codex, event);
      }
    }

    feed(
      '{"type":"item.started","item":{"id":"item_0","type":"todo_list",'
      '"items":[{"text":"Read the code","completed":false},'
      '{"text":"Fix the bug","completed":false}]}}',
    );
    expect(
      [for (final s in chat.plan.steps) s.status],
      [StepStatus.inProgress, StepStatus.pending],
    );

    feed(
      '{"type":"item.updated","item":{"id":"item_0","type":"todo_list",'
      '"items":[{"text":"Read the code","completed":true},'
      '{"text":"Fix the bug","completed":false}]}}',
    );
    expect(
      [for (final s in chat.plan.steps) s.status],
      [StepStatus.completed, StepStatus.inProgress],
    );
    expect(chat.items.whereType<StepGroup>(), isEmpty);
  });

  test('Claude may use its task tools at every level but Full access', () {
    for (final access in [AccessLevel.readOnly, AccessLevel.approveForMe]) {
      final args = AgentCommand.claude(
        executable: 'claude.exe',
        prompt: 'x',
        role: RoleConfig.basic,
        access: access,
      ).arguments;
      final allowed = args[args.indexOf('--allowedTools') + 1].split(',');
      expect(allowed, containsAll(AgentCommand.planTools), reason: access.name);
    }
  });

  testWidgets('the card ticks off done steps', (tester) async {
    final plan = AgentPlan()
      ..steps.addAll([
        PlanStep(id: '1', text: 'Write A', status: StepStatus.completed),
        PlanStep(id: '2', text: 'Write B', status: StepStatus.inProgress),
        PlanStep(id: '3', text: 'Write C'),
      ]);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildQuestTheme(Brightness.light),
        home: Scaffold(body: PlanCard(plan: plan)),
      ),
    );
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
    final done = tester.widget<Text>(find.text('Write A'));
    expect(done.style, isNull); // styled by AnimatedDefaultTextStyle
    final style = DefaultTextStyle.of(
      tester.element(find.text('Write A')),
    ).style;
    expect(style.decoration, TextDecoration.lineThrough);
  });
}
