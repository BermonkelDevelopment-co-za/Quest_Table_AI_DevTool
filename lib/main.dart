import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'agents/agent_settings.dart';
import 'board/board.dart';
import 'cloud/cloud.dart';
import 'chat/chat_controller.dart';
import 'chat/chat_screen.dart';
import 'chat/demo_conversation.dart';
import 'chat/quest_session.dart';
import 'graph/quest_graph.dart';
import 'history/quest_store.dart';
import 'history/settings_store.dart';
import 'roles/role_config.dart';
import 'theme/app_theme.dart';

/// Build with `--dart-define=QT_PREVIEW=true` to show the sample conversation
/// instead of running agents (used for the web preview).
const _preview = bool.fromEnvironment('QT_PREVIEW');

/// The roles in config/roles/, in the order the role picker shows them.
const _roleFiles = [
  'developer.yaml',
  'qa.yaml',
  'security.yaml',
  'risk.yaml',
  'legal.yaml',
];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final roles = [
    for (final file in _roleFiles) await RoleConfig.load(rootBundle, file),
  ];
  final manager = BoardManager.parse(
    await rootBundle.loadString('config/board.yaml'),
  );
  // The phone inbox (Supabase), when config/cloud.yaml has its details.
  Cloud? cloud;
  final cloudConfig = parseCloudConfig(
    await rootBundle.loadString('config/cloud.yaml'),
  );
  if (cloudConfig != null && !_preview) {
    try {
      await Supabase.initialize(
        url: cloudConfig.url,
        publishableKey: cloudConfig.key,
      );
      cloud = SupabaseCloud();
    } on Object {
      cloud = null; // offline or misconfigured: the rest of the app works
    }
  }
  final hr = BoardManager.parse(
    await rootBundle.loadString('config/hr.yaml'),
    key: 'hr',
    fallbackTitle: 'HR',
  );
  final chat = ChatController(role: roles.first, isPreview: _preview);
  if (_preview) loadDemoConversation(chat);

  runApp(
    QuestTableApp(
      session: QuestSession(
        chat: chat,
        roles: roles,
        store: _questStore(),
        boardStore: _preview
            ? _previewBoards()
            : FileBoardStore(
                Directory(
                  '${Platform.environment['LOCALAPPDATA'] ?? '.'}'
                  '\\QuestTable\\board',
                ),
              ),
        manager: manager,
        hr: hr,
        cloud: cloud,
        settingsStore: _preview
            ? MemorySettingsStore()
            : FileSettingsStore(
                File(
                  '${Platform.environment['LOCALAPPDATA'] ?? '.'}'
                  r'\QuestTable\settings.json',
                ),
              ),
        // Quest Graph: a local index per project, kept outside the project.
        graphFactory: _preview
            ? null
            : (dir) => QuestGraph(
                root: dir,
                dbPath: QuestGraph.dbPathFor(
                  dir,
                  '${Platform.environment['LOCALAPPDATA'] ?? '.'}'
                  '\\QuestTable\\graph',
                ),
              ),
        codexModels: codexModelsFromCache(_codexModelsCache()),
      )..startUsageMonitoring(),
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

/// A few sample cards for the web preview's board.
BoardStore _previewBoards() {
  final store = MemoryBoardStore();
  final board = store.load('preview');
  board
    ..add('Remember the last opened project', column: BoardColumn.ideas)
    ..add(
      'Save model and access settings across restarts',
      text: 'Store them next to the quest history.',
    )
    ..add('Fix the login redirect after sign-in');
  board
          .add(
            'Let customers export their invoices',
            text: 'Sent from the portal.',
            column: BoardColumn.ideas,
          )
          .stakeholder =
      'sam@example.com';
  board.move(
    board.add('Add a settings screen with a dark mode toggle'),
    BoardColumn.done,
  );
  board.addIssues([
    (
      title: 'Empty project name is accepted',
      text: 'test/spellbook/new_project_test.dart fails\n\nFound by Bugsy',
    ),
  ]);
  return store;
}

/// Codex's own list of models (`~/.codex/models_cache.json`), or null.
String? _codexModelsCache() {
  if (_preview) return _previewCodexModels;
  final home = Platform.environment['USERPROFILE'];
  final file = File('$home\\.codex\\models_cache.json');
  try {
    return file.existsSync() ? file.readAsStringSync() : null;
  } on FileSystemException {
    return null;
  }
}

/// A short sample for the web preview, in the cache file's format.
const _previewCodexModels = '''
{"models": [
  {"slug": "gpt-6.1-sol", "display_name": "GPT-6.1-Sol", "visibility": "list",
   "priority": 1, "description": "Latest workhorse model for coding",
   "default_reasoning_level": "low",
   "supported_reasoning_levels": [{"effort": "low"}, {"effort": "medium"},
     {"effort": "high"}, {"effort": "xhigh"}]},
  {"slug": "gpt-6-astra", "display_name": "GPT-6-Astra", "visibility": "list",
   "priority": 2, "description": "Frontier intelligence for demanding work",
   "default_reasoning_level": "low",
   "supported_reasoning_levels": [{"effort": "low"}, {"effort": "medium"},
     {"effort": "high"}]}
]}
''';

class QuestTableApp extends StatelessWidget {
  const QuestTableApp({required this.session, super.key});

  final QuestSession session;

  @override
  Widget build(BuildContext context) {
    // Rebuilds when the light/dark choice changes.
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) => MaterialApp(
        title: 'Quest Table',
        debugShowCheckedModeBanner: false,
        theme: buildQuestTheme(Brightness.light),
        darkTheme: buildQuestTheme(Brightness.dark),
        themeMode: session.themeMode,
        home: ChatScreen(session: session),
      ),
    );
  }
}
