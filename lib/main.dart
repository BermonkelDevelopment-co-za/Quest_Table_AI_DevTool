import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chat/chat_controller.dart';
import 'chat/chat_screen.dart';
import 'chat/demo_conversation.dart';
import 'chat/quest_session.dart';
import 'history/quest_store.dart';
import 'roles/role_config.dart';
import 'theme/app_theme.dart';

/// Build with `--dart-define=QT_PREVIEW=true` to show the sample conversation
/// instead of running agents (used for the web preview).
const _preview = bool.fromEnvironment('QT_PREVIEW');

/// The roles in config/roles/, in the order the role picker shows them.
const _roleFiles = ['developer.yaml', 'legal.yaml'];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final roles = [
    for (final file in _roleFiles) await RoleConfig.load(rootBundle, file),
  ];
  final chat = ChatController(role: roles.first, isPreview: _preview);
  if (_preview) loadDemoConversation(chat);

  runApp(
    QuestTableApp(
      session: QuestSession(chat: chat, roles: roles, store: _questStore()),
    ),
  );
}

/// Quests are saved in `%LOCALAPPDATA%\QuestTable\history`. The preview
/// keeps a few sample entries in memory instead.
QuestStore _questStore() {
  if (_preview) {
    final store = MemoryQuestStore();
    for (final project in [
      r'C:\flutterapps\racing_team_manager',
      r'C:\flutterapps\pigeon_pedigree_pro',
      r'C:\flutterapps\quest_table',
    ]) {
      store.touchProject(project);
    }
    store
      ..createQuest(
        project: r'C:\flutterapps\racing_team_manager',
        title: 'Audit the racing team codebase',
      )
      ..createQuest(
        project: r'C:\flutterapps\pigeon_pedigree_pro',
        title: 'Build the pedigree scanner',
      )
      ..createQuest(
        project: r'C:\flutterapps\quest_table',
        title: 'Add a settings screen with a dark mode toggle.',
      );
    return store;
  }
  final localAppData = Platform.environment['LOCALAPPDATA'] ?? '.';
  return FileQuestStore(Directory('$localAppData\\QuestTable\\history'));
}

class QuestTableApp extends StatelessWidget {
  const QuestTableApp({required this.session, super.key});

  final QuestSession session;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Quest Table',
      debugShowCheckedModeBanner: false,
      theme: buildQuestTheme(Brightness.light),
      darkTheme: buildQuestTheme(Brightness.dark),
      home: ChatScreen(session: session),
    );
  }
}
