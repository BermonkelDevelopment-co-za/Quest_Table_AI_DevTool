import 'package:flutter/material.dart';
import 'package:quest_table/chat/chat_screen.dart';
import 'package:quest_table/agents/agent_settings.dart';
import 'package:quest_table/board/board.dart';
import 'package:quest_table/history/quest_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_event.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/demo_conversation.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/chat/widgets/insights_panel.dart';
import 'package:quest_table/chat/widgets/quest_sidebar.dart';
import 'package:quest_table/chat/widgets/walking_wizard.dart';
import 'package:quest_table/main.dart';
import 'package:quest_table/roles/role_config.dart';

import '../support/fake_process.dart';

void main() {
  const role = RoleConfig(
    name: 'Developer',
    order: [AgentTool.codex, AgentTool.claude],
    sharedInstructions: '',
    responsibilities: '',
    tuning: {},
  );

  const legal = RoleConfig(
    name: 'Legal Advisor',
    order: [AgentTool.claude],
    sharedInstructions: '',
    responsibilities: '',
    tuning: {},
    personas: {AgentTool.claude: Persona(name: 'CLuhan')},
  );

  /// The preview app with the sample conversation.
  Future<ChatController> pumpApp(
    WidgetTester tester, {
    bool preview = true,
  }) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final chat = ChatController(role: role, isPreview: preview);
    if (preview) loadDemoConversation(chat);
    final session = QuestSession(
      chat: chat,
      roles: const [role, legal],
      locator: FakeLocator(),
      starter: FakeStarter((_, _) => FakeProcess()).start,
    );
    await tester.pumpWidget(QuestTableApp(session: session));
    await tester.pumpAndSettle();
    return chat;
  }

  testWidgets('without a project the composer asks for one', (tester) async {
    await pumpApp(tester, preview: false);

    expect(find.text('Choose a project'), findsOneWidget);
    expect(
      find.text('Choose a project folder at the top first…'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pump();
    final send = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.arrow_upward),
    );
    expect(send.onPressed, isNull);
  });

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
    // The chat has started: the little wizard is on the prompt bar now.
    expect(find.bySemanticsLabel('Little wizard'), findsOneWidget);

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

  testWidgets(
    'the wizard steps off the bar while the climb sits on it, and comes '
    'back once it closes',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final chat = ChatController(role: role, isPreview: true);
      loadDemoConversation(chat);
      final session = QuestSession(
        chat: chat,
        roles: const [role, legal],
        locator: FakeLocator(),
        starter: FakeStarter((_, _) => FakeProcess()).start,
      );
      await tester.pumpWidget(QuestTableApp(session: session));
      await tester.pumpAndSettle();
      expect(find.byType(WalkingWizard), findsOneWidget);

      session.setClimberOn(true);
      await tester.pumpAndSettle();
      expect(find.byType(WalkingWizard), findsNothing);
      expect(find.byTooltip('Stop playing'), findsOneWidget);

      session.setClimberOn(false);
      await tester.pumpAndSettle();
      expect(find.byType(WalkingWizard), findsOneWidget);
    },
  );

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

  testWidgets('the staff picker selects the role and provider together', (
    tester,
  ) async {
    final chat = await pumpApp(tester);

    await tester.tap(find.byTooltip('Choose staff'));
    await tester.pumpAndSettle();
    expect(find.text('Codex | Developer | Codex'), findsWidgets);
    expect(find.text('Claude | Developer | Claude'), findsWidgets);
    await tester.tap(find.text('CLuhan | Legal Advisor | Claude').last);
    await tester.pumpAndSettle();

    expect(chat.role.name, 'Legal Advisor');
    expect(chat.activeAgent, AgentTool.claude);
    expect(find.text('Give CLuhan a quest…'), findsOneWidget);
    expect(find.text('Now talking to CLuhan · Legal Advisor'), findsOneWidget);
    await tester.tap(find.byTooltip('Choose staff'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Claude | Developer | Claude'));
    await tester.pumpAndSettle();
    expect(chat.role.name, 'Developer');
    expect(chat.activeAgent, AgentTool.claude);
    expect(find.text('Now talking to Claude · Developer'), findsOneWidget);
    expect(find.byTooltip('Model and effort for Claude'), findsOneWidget);
    await tester.tap(find.byTooltip('Choose staff'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Codex | Developer | Codex'));
    await tester.pumpAndSettle();
    expect(chat.activeAgent, AgentTool.codex);
    expect(find.byTooltip('Model and effort for Codex'), findsOneWidget);
  });

  testWidgets('while an agent runs, Merlin and Bertha stay pickable but the '
      'agents themselves stay locked with a loading message', (tester) async {
    tester.view.physicalSize = const Size(1400, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final running = FakeProcess(runUntilKilled: true);
    final session = QuestSession(
      chat: ChatController(role: role),
      roles: const [role, legal],
      locator: FakeLocator(),
      // The usage check (openProject fires one) gets a quick fixture;
      // only the actual quest run hangs until killed.
      starter: FakeStarter(
        (_, args) => args.contains('/usage') ? FakeProcess() : running,
      ).start,
      boardStore: MemoryBoardStore(),
      manager: const BoardManager(name: 'Merlin Merge', short: 'Merlin'),
      hr: const BoardManager(title: 'HR', name: 'Bertha'),
    )..openProject(r'C:\flutterapps\demo');
    addTearDown(() => running.kill());
    await tester.pumpWidget(QuestTableApp(session: session));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'Do something');
    await tester.pump();
    await tester.tap(find.byTooltip('Send (Enter)'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(session.isBusy, isTrue);
    // No back button until Merlin or Bertha is actually picked.
    expect(find.byTooltip('Back to Codex · Developer'), findsNothing);

    // The selector itself opens while an agent is busy. A locked entry's
    // spinner animates forever, so a plain pump replaces pumpAndSettle
    // for the rest of the busy section.
    await tester.tap(find.byTooltip('Choose staff'));
    await tester.pump();

    // The agent entries are locked and show a loading message instead
    // of their usual label (the closed chip above the menu still shows
    // the active one, so the check is scoped to the menu items).
    expect(
      find.descendant(
        of: find.byType(MenuItemButton),
        matching: find.text('Codex | Developer | Codex'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(MenuItemButton),
        matching: find.text('Claude | Developer | Claude'),
      ),
      findsNothing,
    );
    // One spinner per locked agent entry (Codex-Dev, Claude-Dev, CLuhan).
    expect(
      find.descendant(
        of: find.byType(MenuItemButton),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNWidgets(3),
    );

    // Merlin isn't an agent: still pickable mid-run.
    await tester.tap(
      find.text('Merlin Merge | Branch Master | Quest Table').last,
    );
    await tester.pump();
    expect(session.managerSelected, isTrue);

    // Neither is Bertha.
    await tester.tap(find.byTooltip('Choose staff'));
    await tester.pump();
    await tester.tap(find.text('Bertha | HR | Quest Table').last);
    await tester.pump();
    expect(session.hrSelected, isTrue);
    expect(session.managerSelected, isFalse);
    expect(session.isBusy, isTrue); // the run itself was untouched

    // A button next to the staff chip jumps back to the busy agent's
    // entry (Codex, the default for a fresh Developer role), even mid-run.
    expect(find.byTooltip('Back to Codex · Developer'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to Codex · Developer'));
    await tester.pump();
    expect(session.hrSelected, isFalse);
    expect(session.managerSelected, isFalse);
    expect(session.isBusy, isTrue);
  });

  testWidgets('the ChatGPT tab opens next to the quests and back', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.byType(TextField), findsOneWidget);

    await tester.tap(find.text('ChatGPT'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // There's no real WebView2 in tests, so the tab is loading or shows its
    // error; either way the quest composer is hidden.
    expect(find.byType(TextField), findsNothing);
    expect(
      find.byType(CircularProgressIndicator).evaluate().isNotEmpty ||
          find.text("Couldn't open ChatGPT.").evaluate().isNotEmpty,
      isTrue,
    );

    await tester.tap(find.text('Quests'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('the insights panel slides open and closed', (tester) async {
    await pumpApp(tester);
    expect(find.text('Environment'), findsNothing);

    await tester.tap(find.byTooltip('Show insights'));
    await tester.pumpAndSettle();
    expect(find.text('Environment'), findsOneWidget);
    expect(find.text('master'), findsOneWidget);
    expect(find.byTooltip('Refresh account usage'), findsOneWidget);
    expect(find.text('Ponytail'), findsOneWidget);

    // Automatic handover is on by default and can be switched off.
    final handoverSwitch = find.descendant(
      of: find.ancestor(
        of: find.text('Automatic handover'),
        matching: find.byType(Row),
      ),
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(handoverSwitch).value, isTrue);
    await tester.tap(handoverSwitch);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(handoverSwitch).value, isFalse);

    // The panel only builds what's visible: scroll down to both agents.
    final panelList = find
        .descendant(
          of: find.byType(InsightsPanel),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Waiting for context data from this quest'),
      200,
      scrollable: panelList,
    );
    await tester.scrollUntilVisible(
      find.text('31.3k of 1M'), // Clyde's context from the sample run
      200,
      scrollable: panelList,
    );
    expect(find.text('lib/settings/settings_screen.dart'), findsWidgets);

    await tester.tap(find.byTooltip('Hide insights'));
    await tester.pumpAndSettle();
    expect(find.text('Environment'), findsNothing);
  });

  testWidgets('the quest sidebar slides open with projects and quests', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final store = MemoryQuestStore()
      ..touchProject(r'C:\flutterapps\pigeon_pedigree_pro')
      ..touchProject(r'C:\flutterapps\quest_table');
    store.createQuest(
      project: r'C:\flutterapps\pigeon_pedigree_pro',
      title: 'Build the pedigree scanner',
    );
    final session = QuestSession(
      chat: ChatController(role: role),
      roles: const [role, legal],
      locator: FakeLocator(),
      starter: FakeStarter((_, _) => FakeProcess()).start,
      branchReader: (dir) async => 'main',
      store: store,
    );
    await tester.pumpWidget(QuestTableApp(session: session));
    await tester.pumpAndSettle();
    expect(find.text('New quest'), findsNothing);

    await tester.tap(find.byTooltip('Show quests'));
    await tester.pumpAndSettle();
    expect(find.text('New quest'), findsOneWidget);
    expect(find.text('Open project…'), findsOneWidget);
    Finder inSidebar(String text) => find.descendant(
      of: find.byType(QuestSidebar),
      matching: find.text(text),
    );
    expect(inSidebar('pigeon_pedigree_pro'), findsOneWidget);
    expect(inSidebar('quest_table'), findsOneWidget);
    // Under its project and in Recents in the sidebar, plus the start
    // card's own recent-quests list underneath (no project chosen yet).
    expect(find.text('Build the pedigree scanner'), findsNWidgets(3));
    expect(find.text('Recents'), findsOneWidget);

    // Clicking a project opens it.
    await tester.tap(inSidebar('quest_table'));
    await tester.pumpAndSettle();
    expect(session.projectDir, r'C:\flutterapps\quest_table');

    await tester.tap(find.byTooltip('Hide quests'));
    await tester.pumpAndSettle();
    expect(find.text('New quest'), findsNothing);
  });

  testWidgets('the model menu picks a model and an effort', (tester) async {
    final chat = await pumpApp(tester);
    final session =
        (tester.widget(find.byType(ChatScreen)) as ChatScreen).session;
    chat.selectAgent(AgentTool.claude);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Model and effort for Claude'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Opus 5.5'));
    await tester.pumpAndSettle();
    expect(session.settingsFor(AgentTool.claude).model?.id, 'claude-opus-5-5');

    await tester.tap(find.byTooltip('Model and effort for Claude'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Effort'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('High'));
    await tester.pumpAndSettle();
    expect(session.settingsFor(AgentTool.claude).effort, 'high');
    // The chip now reads "Opus 5.5 High".
    expect(find.text('Opus 5.5'), findsOneWidget);
    expect(find.text('High'), findsOneWidget);
  });

  testWidgets('full access asks for confirmation first', (tester) async {
    await pumpApp(tester);
    final session =
        (tester.widget(find.byType(ChatScreen)) as ChatScreen).session;

    Future<void> chooseFullAccess() async {
      await tester.tap(find.byTooltip('How actions are approved'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full access'));
      await tester.pumpAndSettle();
    }

    await chooseFullAccess();
    expect(find.text('Give the agents full access?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(session.access, AccessLevel.approveForMe);

    await chooseFullAccess();
    await tester.tap(find.text('Allow full access'));
    await tester.pumpAndSettle();
    expect(session.access, AccessLevel.fullAccess);
  });
}
