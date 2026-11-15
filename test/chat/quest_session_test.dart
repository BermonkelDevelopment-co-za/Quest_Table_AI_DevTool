import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/roles/role_config.dart';

import '../support/fake_process.dart';

void main() {
  final role = RoleConfig.parse(
    common: File('config/roles/_common.yaml').readAsStringSync(),
    role: File('config/roles/developer.yaml').readAsStringSync(),
  );

  /// Answers like the real tools did in the captured runs:
  /// Claude says "hi", `/usage` reports 20%, Codex is out of usage.
  FakeProcess realisticTools(String executable, List<String> arguments) {
    if (arguments.contains('/usage')) {
      return FakeProcess.fixture('claude_usage_report.jsonl');
    }
    return executable == 'claude.exe'
        ? FakeProcess.fixture('claude_success.jsonl')
        : FakeProcess.fixture('codex_usage_limit.jsonl', exitCode: 1);
  }

  (QuestSession, FakeStarter) newSession({FakeLocator? locator}) {
    final starter = FakeStarter(realisticTools);
    final session = QuestSession(
      chat: ChatController(role: role.name),
      role: role,
      locator: locator ?? FakeLocator(),
      starter: starter.start,
    );
    return (session, starter);
  }

  /// Lets background work (like the usage refresh) finish.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  test('needs a project folder before sending', () async {
    final (session, starter) = newSession();
    await session.send('Fix the bug');

    expect(starter.started, isEmpty);
    expect((session.chat.items.last as SystemNote).text, contains('project'));
  });

  test('opening a project refreshes Claude usage with /usage', () async {
    final (session, starter) = newSession();
    session.openProject(r'C:\flutterapps\demo');
    await settle();

    expect(session.projectName, 'demo');
    expect(starter.started.single.arguments, contains('/usage'));
    expect(session.chat.usagePercent(AgentTool.claude), 20);
  });

  test('a Claude quest streams into the chat in the project folder', () async {
    final (session, starter) = newSession();
    session
      ..openProject(r'C:\flutterapps\demo')
      ..chat.selectAgent(AgentTool.claude);
    await session.send('Say hi');
    await settle();

    final quest = starter.started.firstWhere(
      (p) => !p.arguments.contains('/usage'),
    );
    expect(quest.executable, 'claude.exe');
    expect(quest.workingDirectory, r'C:\flutterapps\demo');
    expect(quest.arguments[1], startsWith('Say hi'));
    expect(quest.arguments[1], endsWith('STATUS: BLOCKED.'));
    expect(session.isBusy, isFalse);
    expect(session.chat.items.whereType<AgentReply>().single.text, 'hi');
    expect(session.chat.items.last, isA<RunSummary>());
  });

  test('a follow-up resumes the same Claude session', () async {
    final (session, starter) = newSession();
    session
      ..openProject(r'C:\flutterapps\demo')
      ..chat.selectAgent(AgentTool.claude);
    await session.send('Say hi');
    await session.send('Again');
    await settle();

    final quests = starter.started
        .where((p) => !p.arguments.contains('/usage'))
        .toList();
    expect(quests, hasLength(2));
    expect(quests.first.arguments, isNot(contains('--resume')));
    expect(quests.last.arguments, contains('--resume'));
  });

  test(
    'Codex out of usage shows the card; handover continues with Claude',
    () async {
      final (session, starter) = newSession();
      session.openProject(r'C:\flutterapps\demo');
      expect(session.chat.activeAgent, AgentTool.codex);

      await session.send('Add a settings screen');
      expect(session.chat.limitNotice?.agent, AgentTool.codex);
      expect(session.chat.usagePercent(AgentTool.codex), 100);

      await session.handOver();
      await settle();

      expect(session.chat.activeAgent, AgentTool.claude);
      expect(session.chat.limitNotice, isNull);
      final claudeQuest = starter.started.lastWhere(
        (p) => p.executable == 'claude.exe' && !p.arguments.contains('/usage'),
      );
      expect(
        claudeQuest.arguments[1],
        contains('taking over this quest from Codex'),
      );
      expect(claudeQuest.arguments[1], contains('Add a settings screen'));
    },
  );

  test('a missing tool is explained instead of failing silently', () async {
    final (session, starter) = newSession(
      locator: FakeLocator(hasCodex: false),
    );
    session.openProject(r'C:\flutterapps\demo');
    await settle();
    await session.send('Hello');

    expect(
      (session.chat.items.last as SystemNote).text,
      contains("Couldn't find Codex"),
    );
    expect(starter.started.where((p) => p.executable == 'codex.exe'), isEmpty);
  });
}
