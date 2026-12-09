import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/handoff/git_tools.dart';
import 'package:quest_table/handoff/handoff_report.dart';

void main() {
  HandoffReport report({String? reply}) => HandoffReport(
    project: 'demo',
    questId: 'q1',
    questTitle: 'Add a settings screen',
    from: 'Codey (Codex)',
    to: 'Clyde (Claude)',
    reason: 'Codey ran out of usage',
    objective: 'Add a settings screen with a dark mode toggle.',
    time: DateTime(2026, 11, 16, 10, 5),
    lastReply: reply,
    lastStatus: 'the last run failed',
    changedFiles: const ['lib/settings.dart'],
    branch: 'main',
    gitStatus: ' M lib/settings.dart',
    diffStat: ' lib/settings.dart | 12 ++++',
    lastCheck: '`flutter test` failed',
  );

  group('HandoffReport', () {
    test('has every section the next agent needs', () {
      final text = report(reply: 'Created the screen.').toMarkdown();
      for (final part in [
        '## Quest Table handoff (automatic)',
        '- From: Codey (Codex) → To: Clyde (Claude)',
        '- Why: Codey ran out of usage',
        '- When: 2026-11-16 10:05',
        'Add a settings screen with a dark mode toggle.',
        '- Last status: the last run failed',
        '- Last check: `flutter test` failed',
        '> Created the screen.',
        '- `lib/settings.dart`',
        '- Branch: main',
        ' M lib/settings.dart',
        'lib/settings.dart | 12 ++++',
        '### Next',
      ]) {
        expect(text, contains(part));
      }
    });

    test('shortens a long reply', () {
      final text = report(reply: 'x' * 3000).toMarkdown();
      expect(text, contains('${'x' * 10}…'));
      expect(text.length, lessThan(3000));
    });
  });

  group('withHandoffSection', () {
    test('goes under the first heading and keeps the agents\' content', () {
      const existing = '# Handoff\nLast updated by: Codex\n## Working on\nX';
      final updated = withHandoffSection(existing, 'SECTION 1');
      expect(updated, startsWith('# Handoff\n'));
      expect(updated.indexOf('SECTION 1'), lessThan(updated.indexOf('X')));
      expect(updated, contains('Last updated by: Codex'));

      // The next handoff replaces the app's section only.
      final again = withHandoffSection(updated, 'SECTION 2');
      expect(again, contains('SECTION 2'));
      expect(again, isNot(contains('SECTION 1')));
      expect(again, contains('## Working on\nX'));
    });

    test('creates a file when there is none', () {
      expect(withHandoffSection(null, 'S'), startsWith('# Handoff\n'));
      expect(withHandoffSection('', 'S'), contains('S'));
    });
  });

  group('git', () {
    test('real git finds a secret hidden inside a new directory', () async {
      final dir = Directory.systemTemp.createTempSync('qt_secret_check_');
      addTearDown(() => dir.deleteSync(recursive: true));
      expect((await runGit(dir.path, ['init'])).ok, isTrue);
      File('${dir.path}/new folder/secret.pem')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('fake test data');
      final note = await commitHandoff(runGit, dir.path, 'must not commit');
      expect(note, startsWith('Not committed: new folder/secret.pem'));
      expect(
        (await runGit(dir.path, ['diff', '--cached', '--name-only'])).output,
        isEmpty,
      );
    });
    test('spots nested, staged and modified secrets without quoting paths', () {
      expect(
        changedSecrets(
          '?? .env\x00?? lib/env.dart\x00 M .env.local\x00'
          'A  keys with spaces/app.pem\x00 D removed.key\x00',
        ),
        ['.env', '.env.local', 'keys with spaces/app.pem'],
      );
    });

    /// A git that answers [status] and records every command.
    (GitRunner, List<List<String>>) fakeGit(String status, {int code = 0}) {
      final calls = <List<String>>[];
      Future<GitResult> run(String dir, List<String> args) async {
        calls.add(args);
        return switch (args.first) {
          'status' => GitResult(code, status),
          'rev-parse' => const GitResult(0, 'abc1234'),
          _ => const GitResult(0, ''),
        };
      }

      return (run, calls);
    }

    test('commits everything with the handoff message', () async {
      final (git, calls) = fakeGit(' M lib/a.dart');
      final note = await commitHandoff(git, 'dir', 'handoff: A → B');
      expect(note, 'Committed abc1234: handoff: A → B');
      expect(calls, anyElement(equals(['add', '-A'])));
      expect(
        calls.first,
        containsAll(['-z', '--untracked-files=all', '--no-renames']),
      );
      expect(calls, anyElement(equals(['commit', '-m', 'handoff: A → B'])));
    });

    test('does not commit secrets, nothing, or outside a repo', () async {
      final (secretGit, secretCalls) = fakeGit('?? .env');
      expect(
        await commitHandoff(secretGit, 'dir', 'm'),
        startsWith('Not committed: .env would be included'),
      );
      expect(secretCalls.any((c) => c.first == 'commit'), isFalse);

      final (cleanGit, _) = fakeGit('');
      expect(
        await commitHandoff(cleanGit, 'dir', 'm'),
        'Nothing new to commit.',
      );

      final (noRepo, _) = fakeGit('', code: 128);
      expect(
        await commitHandoff(noRepo, 'dir', 'm'),
        contains('not a git repository'),
      );
    });
  });
}
