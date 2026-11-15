import 'package:flutter/material.dart';

import 'chat/chat_controller.dart';
import 'chat/chat_screen.dart';
import 'chat/demo_conversation.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(QuestTableApp(chat: ChatController(isPreview: true)));
}

class QuestTableApp extends StatefulWidget {
  const QuestTableApp({required this.chat, super.key});

  final ChatController chat;

  @override
  State<QuestTableApp> createState() => _QuestTableAppState();
}

class _QuestTableAppState extends State<QuestTableApp> {
  @override
  void initState() {
    super.initState();
    // Until the agents are connected, show a sample quest.
    if (widget.chat.isPreview && widget.chat.items.isEmpty) {
      loadDemoConversation(widget.chat);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Quest Table',
      debugShowCheckedModeBanner: false,
      theme: buildQuestTheme(Brightness.light),
      darkTheme: buildQuestTheme(Brightness.dark),
      home: ChatScreen(controller: widget.chat, projectName: 'quest_table'),
    );
  }
}
