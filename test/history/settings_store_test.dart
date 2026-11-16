import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_settings.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/history/settings_store.dart';
import 'package:quest_table/roles/role_config.dart';

import '../support/fake_process.dart';

QuestSession _session(SettingsStore store) => QuestSession(
  chat: ChatController(role: RoleConfig.basic),
  locator: FakeLocator(),
  starter: FakeStarter((_, _) => FakeProcess()).start,
  settingsStore: store,
);

void main() {
  test('choices survive a restart', () {
    final store = MemorySettingsStore();
    final first = _session(store);
    final opus = claudeModels.firstWhere((m) => m.id == 'claude-opus-5-5');
    first
      ..setModel(AgentTool.claude, opus)
      ..setEffort(AgentTool.claude, 'high')
      ..setPonytail(AgentTool.codex, PonytailLevel.lite)
      ..setQuestGraph(AgentTool.codex, false)
      ..setAutoHandover(false)
      ..setAccess(AccessLevel.readOnly)
      ..setThemeMode(ThemeMode.dark);

    final again = _session(store);
    expect(again.settingsFor(AgentTool.claude).model?.id, 'claude-opus-5-5');
    expect(again.settingsFor(AgentTool.claude).effort, 'high');
    expect(again.settingsFor(AgentTool.codex).ponytail, PonytailLevel.lite);
    expect(again.settingsFor(AgentTool.claude).ponytail, PonytailLevel.full);
    expect(again.questGraphFor(AgentTool.codex), isFalse);
    expect(again.questGraphFor(AgentTool.claude), isTrue);
    expect(again.autoHandover, isFalse);
    expect(again.access, AccessLevel.readOnly);
    expect(again.themeMode, ThemeMode.dark);
  });

  test('Full access is never restored', () {
    final store = MemorySettingsStore();
    _session(store).setAccess(AccessLevel.fullAccess);
    expect(store.saved['access'], 'fullAccess');
    expect(_session(store).access, AccessLevel.approveForMe);
  });

  test('unknown models and broken files fall back to defaults', () {
    final store = MemorySettingsStore({
      'tools': {
        'claude': {'model': 'gone-model', 'effort': 'high', 'ponytail': 'x'},
      },
      'access': 'nonsense',
    });
    final session = _session(store);
    expect(session.settingsFor(AgentTool.claude).model, isNull);
    expect(session.settingsFor(AgentTool.claude).effort, isNull);
    expect(session.settingsFor(AgentTool.claude).ponytail, PonytailLevel.full);
    expect(session.access, AccessLevel.approveForMe);

    final dir = Directory.systemTemp.createTempSync('qt_settings');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/settings.json')
      ..writeAsStringSync('{broken');
    expect(FileSettingsStore(file).load(), isEmpty);
    FileSettingsStore(file).save({'autoHandover': false});
    expect(FileSettingsStore(file).load(), {'autoHandover': false});
  });
}
