import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/board/board.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/cloud/cloud.dart';
import 'package:quest_table/cloud/phone_inbox.dart';
import 'package:quest_table/roles/role_config.dart';
import 'package:quest_table/theme/app_theme.dart';

import '../support/fake_process.dart';

/// The cloud in memory: one account, a code of 123456.
class FakeCloud extends Cloud {
  FakeCloud(this.cards);

  final List<CloudCard> cards;
  final claimed = <String, (String, String)>{};
  String? _email;
  String? sentTo;

  @override
  bool get signedIn => _email != null;
  @override
  String? get email => _email;

  @override
  Future<void> sendCode(String email) async => sentTo = email;

  @override
  Future<void> verifyCode(String email, String code) async {
    if (code != '123456') throw Exception('Invalid code');
    _email = email;
    notifyListeners();
  }

  @override
  Future<void> signOut() async => _email = null;

  @override
  Future<List<CloudCard>> inbox() async => [
    for (final c in cards)
      if (!claimed.containsKey(c.id)) c,
  ];

  @override
  Future<void> claim(
    CloudCard card, {
    required String project,
    required String column,
  }) async => claimed[card.id] = (project, column);

  @override
  Future<void> delete(CloudCard card) async {
    deleted.add((card.id, card.photos));
    cards.removeWhere((c) => c.id == card.id);
  }

  final deleted = <(String, List<String>)>[];

  @override
  Future<Uint8List> downloadPhoto(String path) async =>
      Uint8List.fromList([137, 80, 78, 71]);
}

QuestSession _session(Cloud cloud) => QuestSession(
  chat: ChatController(role: RoleConfig.basic),
  locator: FakeLocator(),
  starter: FakeStarter((_, _) => FakeProcess()).start,
  boardStore: MemoryBoardStore(),
  cloud: cloud,
)..openProject(r'C:\flutterapps\merlin_merge_portal');

void main() {
  test('cloud details come from config/cloud.yaml', () {
    final config = parseCloudConfig(
      File('config/cloud.yaml').readAsStringSync(),
    );
    expect(config?.url, startsWith('https://'));
    expect(config?.key, startsWith('sb_publishable_'));
    expect(parseCloudConfig('nothing: here'), isNull);
  });

  test('a phone card moves onto the board with its photo', () async {
    final cloud = FakeCloud([
      const CloudCard(
        id: 'c1',
        title: 'Dark mode for the portal',
        text: 'Like Quest Table',
        photos: ['u1/c1/sketch.png'],
      ),
    ]);
    final session = _session(cloud);
    expect(await session.takeFromInbox(cloud.cards.first), isTrue);

    final card = session.board!.cards.single;
    expect(card.title, 'Dark mode for the portal');
    expect(card.text, 'Like Quest Table');
    expect(card.column, BoardColumn.ideas);
    expect(card.photos, hasLength(1));
    expect(cloud.claimed['c1'], ('merlin_merge_portal', 'ideas'));
    expect(await cloud.inbox(), isEmpty);
  });

  test("a stakeholder's card is marked as theirs; your own is not", () async {
    final cloud = FakeCloud([
      const CloudCard(id: 'c1', title: 'Mine', from: 'me@example.com'),
      const CloudCard(id: 'c2', title: 'Theirs', from: 'sam@example.com'),
    ]);
    await cloud.verifyCode('me@example.com', '123456');
    final session = _session(cloud);
    await session.takeFromInbox(cloud.cards[0]);
    await session.takeFromInbox(cloud.cards[1]);

    final cards = session.board!.cards;
    expect(cards[0].stakeholder, isNull);
    expect(cards[1].stakeholder, 'sam@example.com');
    // Kept when the board is saved and loaded again.
    expect(
      TaskCard.fromJson(cards[1].toJson())!.stakeholder,
      'sam@example.com',
    );
  });

  test('a phone card done here is removed from the cloud', () async {
    final cloud = FakeCloud([
      const CloudCard(id: 'c1', title: 'Ship it', photos: ['u1/c1/a.png']),
    ]);
    await cloud.verifyCode('me@example.com', '123456');
    final session = _session(cloud);
    await session.takeFromInbox(cloud.cards.first);
    final card = session.board!.cards.single;
    expect(cloud.deleted, isEmpty);

    session.board!.move(card, BoardColumn.done);
    await Future<void>.delayed(Duration.zero);
    expect(cloud.deleted.single.$1, 'c1');
    expect(cloud.deleted.single.$2, ['u1/c1/a.png']);
    expect(cloud.cards, isEmpty);
    expect(card.cloudId, isNull);
    // Saved with the card, so it survives a restart until it's deleted.
    expect(
      TaskCard.fromJson({'id': '1', 'title': 't', 'cloudId': 'x'})?.cloudId,
      'x',
    );
  });

  testWidgets('sign in with the code, then take a card', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cloud = FakeCloud([
      const CloudCard(id: 'c1', title: 'Idea from the bus'),
      const CloudCard(
        id: 'c2',
        title: 'Client wish',
        from: 'pieter@example.com',
      ),
      const CloudCard(id: 'c3', title: 'Mine', from: 'me@example.com'),
    ]);
    final session = _session(cloud);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildQuestTheme(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showPhoneInbox(context, session),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'me@example.com');
    await tester.tap(find.text('Email me a code'));
    await tester.pumpAndSettle();
    expect(cloud.sentTo, 'me@example.com');

    // A wrong code shows the error and stays signed out.
    await tester.enterText(find.byType(TextField).last, '000000');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Invalid code'), findsOneWidget);
    expect(cloud.signedIn, isFalse);

    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Idea from the bus'), findsOneWidget);
    // A stakeholder's idea says who added it; your own don't.
    expect(find.text('from pieter@example.com'), findsOneWidget);
    expect(find.text('from me@example.com'), findsNothing);

    await tester.tap(find.text('To To do').first);
    await tester.pumpAndSettle();
    expect(session.board!.cards.single.column, BoardColumn.todo);
    expect(find.text('Idea from the bus'), findsNothing);
  });
}
