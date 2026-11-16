import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/chat/checks.dart';
import 'package:quest_table/spellbook/new_flutter_app.dart';

void main() {
  test('project names follow Dart package rules', () {
    expect(projectNameProblem('my_app'), isNull);
    expect(projectNameProblem('app2'), isNull);
    expect(projectNameProblem(''), isNotNull);
    expect(projectNameProblem('MyApp'), isNotNull);
    expect(projectNameProblem('my-app'), isNotNull);
    expect(projectNameProblem('2app'), isNotNull);
    expect(projectNameProblem('my app'), isNotNull);
    expect(projectNameProblem('class'), contains('reserved'));
  });

  test('the organisation is a reverse domain', () {
    expect(orgProblem(NewFlutterApp.defaultOrg), isNull);
    expect(orgProblem('com.example'), isNull);
    expect(orgProblem('example'), isNotNull);
    expect(orgProblem('com.Example'), isNotNull);
    expect(orgProblem('com.ex ample'), isNotNull);
  });

  test('create in the parent folder, then git init in the new app', () {
    final spell = NewFlutterApp(
      parentDir: r'C:\flutterapps',
      name: 'my_app',
      org: 'com.example',
    );
    expect(spell.commands, [
      ('flutter create --org com.example my_app', r'C:\flutterapps'),
      ('git init', spell.projectDir),
    ]);
    expect(
      NewFlutterApp(parentDir: 'x', name: 'a', gitInit: false).commands,
      hasLength(1),
    );
  });

  test('stops at the first failing command', () async {
    final ran = <String>[];
    final results =
        await NewFlutterApp(
          parentDir: Directory.systemTemp.path,
          name: 'a',
        ).cast((command, dir) async {
          ran.add(command);
          return CheckResult(
            command: command,
            exitCode: 1,
            output: 'nope',
            duration: Duration.zero,
          );
        });
    expect(ran, hasLength(1));
    expect(results.single.passed, isFalse);
  });
}
