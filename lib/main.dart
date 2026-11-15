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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final role = await RoleConfig.load(rootBundle, 'developer.yaml');
  final chat = ChatController(role: role.name, isPreview: _preview);
  if (_preview) loadDemoConversation(chat);
  if (role.order.isNotEmpty) chat.selectAgent(role.order.first);

  runApp(
    QuestTableApp(
      session: QuestSession(chat: chat, role: role),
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
