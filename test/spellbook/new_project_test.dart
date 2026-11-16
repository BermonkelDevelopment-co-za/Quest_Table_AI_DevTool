import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/chat/checks.dart';
import 'package:quest_table/spellbook/new_project.dart';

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
    expect(orgProblem(NewProject.defaultOrg), isNull);
    expect(orgProblem('com.example'), isNull);
    expect(orgProblem('example'), isNotNull);
    expect(orgProblem('com.Example'), isNotNull);
    expect(orgProblem('com.ex ample'), isNotNull);
  });

  test('create in the parent folder, then git init in the new app', () {
    final spell = NewProject(
      kind: ProjectKind.flutter,

      parentDir: r'C:\flutterapps',
      name: 'my_app',
      org: 'com.example',
    );
    expect(spell.commands, [
      ('flutter create --org com.example my_app', r'C:\flutterapps'),
      ('git init', spell.projectDir),
    ]);
    expect(
      NewProject(
        kind: ProjectKind.flutter,
        parentDir: 'x',
        name: 'a',
        gitInit: false,
      ).commands,
      hasLength(1),
    );
  });

  test('stops at the first failing command', () async {
    final ran = <String>[];
    final results =
        await NewProject(
          kind: ProjectKind.flutter,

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

  test('React: create-vite with the template, npm install, git init', () {
    final spell = NewProject(
      kind: ProjectKind.react,
      parentDir: r'C:\flutterapps',
      name: 'my-site',
    );
    expect(spell.commands, [
      (
        'npx --yes ${NewProject.createVite} my-site --template react-ts',
        r'C:\flutterapps',
      ),
      ('npm install', spell.projectDir),
      ('git init', spell.projectDir),
    ]);
    expect(
      NewProject(
        kind: ProjectKind.react,
        parentDir: 'x',
        name: 'a',
        typescript: false,
      ).commands.first.$1,
      endsWith('--template react'),
    );
  });

  test('npm names: lowercase, dashes allowed, no spaces', () {
    expect(npmNameProblem('my-site'), isNull);
    expect(npmNameProblem('site.v2'), isNull);
    expect(npmNameProblem('My-Site'), isNotNull);
    expect(npmNameProblem('my site'), isNotNull);
    expect(npmNameProblem('_hidden'), isNotNull);
    expect(npmNameProblem(''), isNotNull);
  });
}
