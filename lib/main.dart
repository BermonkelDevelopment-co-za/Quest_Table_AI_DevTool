import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chat/chat_controller.dart';
import 'chat/chat_screen.dart';
import 'chat/demo_conversation.dart';
import 'chat/quest_session.dart';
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
      session: QuestSession(chat: chat, roles: roles),
    ),
  );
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
