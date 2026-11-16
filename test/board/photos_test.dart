import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/agents/agent_run.dart';
import 'package:quest_table/board/board.dart';
import 'package:quest_table/chat/chat_controller.dart';
import 'package:quest_table/chat/chat_item.dart';
import 'package:quest_table/chat/quest_session.dart';
import 'package:quest_table/history/quest_store.dart';
import 'package:quest_table/roles/role_config.dart';

import '../support/fake_process.dart';

void main() {
  late Directory temp;
  late File photo;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('qt_photos');
    photo = File('${temp.path}${Platform.pathSeparator}sketch.png')
      ..writeAsBytesSync([137, 80, 78, 71, 1, 2, 3]);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('photos are copied into the board folder and saved with the card', () {
    final store = FileBoardStore(
      Directory('${temp.path}${Platform.pathSeparator}board'),
    );
    final board = store.load(r'C:\flutterapps\demo');
    final card = board.add('Login screen');
    expect(board.addPhoto(card, photo.path), isTrue);

    final copy = card.photos.single;
    expect(copy, isNot(photo.path));
    expect(copy, endsWith('.png'));
    expect(File(copy).readAsBytesSync(), photo.readAsBytesSync());

    // Saved and loaded back.
    final again = store.load(r'C:\flutterapps\demo');
    expect(again.cards.single.photos, [copy]);

    // The task text lists them for the agent.
    expect(card.prompt, contains(copy));
    expect(card.prompt, startsWith('Login screen'));

    // Removing the photo (or the card) deletes the copy, never the original.
    board.removePhoto(card, copy);
    expect(File(copy).existsSync(), isFalse);
    board.addPhoto(card, photo.path);
    final second = card.photos.single;
    board.remove(card);
    expect(File(second).existsSync(), isFalse);
    expect(photo.existsSync(), isTrue);
  });

  test('a missing file is not attached', () {
    final board = FileBoardStore(
      Directory('${temp.path}${Platform.pathSeparator}board'),
    ).load('x');
    final card = board.add('t');
    expect(board.addPhoto(card, '${temp.path}/nope.png'), isFalse);
    expect(card.photos, isEmpty);
  });

  test('Codex gets --image; Claude gets the folder with --add-dir', () {
    final images = [r'C:\qt\photos\a.png', r'C:\qt\photos\b.jpg'];
    final codex = AgentCommand.codex(
      executable: 'codex.exe',
      prompt: 'x',
      role: RoleConfig.basic,
      images: images,
    ).arguments;
    expect(codex, containsAll([for (final i in images) '--image=$i']));
    expect(codex.last, contains('Developer'), reason: 'the prompt stays last');
    expect(codex.last, isNot(startsWith('--')));

    final claude = AgentCommand.claude(
      executable: 'claude.exe',
      prompt: 'x',
      role: RoleConfig.basic,
      images: images,
    ).arguments;
    expect(claude.where((a) => a.startsWith('--add-dir=')), [
      r'--add-dir=C:\qt\photos',
    ]);
  });

  test("a card's photos go with its first run only", () async {
    final starter = FakeStarter(
      (exe, args) => args.contains('/usage')
          ? FakeProcess.fixture('claude_usage_report.jsonl')
          : FakeProcess.fixture('claude_success.jsonl'),
    );
    final boards = MemoryBoardStore();
    final session =
        QuestSession(
            chat: ChatController(role: RoleConfig.basic),
            locator: FakeLocator(),
            starter: starter.start,
            branchReader: (dir) async => 'main',
            store: MemoryQuestStore(),
            boardStore: boards,
          )
          ..autoHandover = false
          ..openProject(r'C:\flutterapps\demo');
    final board = session.board!;
    final card = board.add('Match this design');
    board.addPhoto(card, photo.path); // memory board: keeps the path
    await session.startCard(card, AgentTool.claude);
    await session.send('next');

    final runs = [
      for (final p in starter.started)
        if (!p.arguments.contains('/usage')) p.arguments,
    ];
    expect(runs, hasLength(2));
    expect(runs.first.any((a) => a.startsWith('--add-dir=')), isTrue);
    expect(runs.last.any((a) => a.startsWith('--add-dir=')), isFalse);
  });
}
