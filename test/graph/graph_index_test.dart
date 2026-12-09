import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quest_table/graph/graph_index.dart';

void main() {
  late Directory project;
  late Directory store;
  late GraphIndex index;

  void write(String path, String content) {
    final file = File('${project.path}/$path');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
  }

  setUp(() {
    project = Directory.systemTemp.createTempSync('qt_graph_project_');
    store = Directory.systemTemp.createTempSync('qt_graph_store_');
    index = GraphIndex.open('${store.path}/index.sqlite');
    write('lib/auth/auth_service.dart', 'class AuthService { login() {} }');
    write('lib/login_screen.dart', 'class LoginScreen { handleLogin() {} }');
    write('README.md', 'A demo project about pigeons.');
    write('.git/config', 'login secret');
    write('build/app.dart', 'class LoginScreen {}');
    write('node_modules/x/index.js', 'login');
    write('assets/logo.png', 'login');
    File('${project.path}/lib/data.bin').writeAsBytesSync([0, 1, 2, 108]);
    write('big.txt', 'login ${'x' * (GraphIndex.maxFileBytes + 10)}');
  });

  tearDown(() {
    index.close();
    project.deleteSync(recursive: true);
    store.deleteSync(recursive: true);
  });

  test('indexes source files and skips ignored, binary and big ones', () {
    final report = index.update(project.path);
    expect(report.added, 3);
    expect(report.files, 3);
    expect(report.skipped, 2); // data.bin (binary) and big.txt (too big)
    expect(index.fileCount, 3);
  });

  test('never indexes secret files (.env, keys, certificates)', () {
    index.update(project.path);
    write('.env', 'API_KEY=login');
    write('.env.local', 'login');
    write('android/key.properties', 'storePassword=login');
    write('certs/server.pem', 'login');
    write('.ssh/id_rsa', 'login');
    write('.ssh/id_ed25519', 'login');
    expect(index.update(project.path).added, 0);
    expect(index.fileCount, 3);
    expect(GraphIndex.isSecretFile('lib/env.dart'), isFalse);
    expect(GraphIndex.isSecretFile('.environment'), isFalse);
  });

  test('finds content and file names, as prefixes, best first', () {
    index.update(project.path);

    final hits = index.search('login');
    expect(hits.map((h) => h.path), contains('lib/login_screen.dart'));
    expect(hits.map((h) => h.path), contains('lib/auth/auth_service.dart'));
    expect(hits.first.path, 'lib/login_screen.dart'); // name match ranks first
    expect(hits.any((h) => h.snippet.contains('«')), isTrue);

    expect(index.search('AuthServ').single.path, 'lib/auth/auth_service.dart');
    expect(index.search('pigeons demo').single.path, 'README.md');
    expect(index.search('nothing_like_this'), isEmpty);
  });

  test('only re-reads changed files and drops deleted ones', () {
    index.update(project.path);
    final unchanged = index.update(project.path);
    expect(unchanged.changedAnything, isFalse);

    write('lib/login_screen.dart', 'class LoginScreen { biometrics() {} }');
    File('${project.path}/README.md').deleteSync();
    write('lib/new_file.dart', 'class Settings {}');
    final next = index.update(project.path);
    expect((next.added, next.updated, next.removed), (1, 1, 1));

    expect(index.search('biometrics').single.path, 'lib/login_screen.dart');
    expect(index.search('handleLogin'), isEmpty);
    expect(index.search('pigeons'), isEmpty);
  });

  test('the index survives reopening', () {
    index
      ..update(project.path)
      ..close();
    index = GraphIndex.open('${store.path}/index.sqlite');
    expect(index.update(project.path).changedAnything, isFalse);
    expect(index.search('Settings OR'), isEmpty);
    expect(index.search('LoginScreen'), isNotEmpty);
  });

  test('search input is made safe for FTS5', () {
    expect(ftsQuery('login screen'), '"login"* "screen"*');
    expect(ftsQuery('a"b OR c*'), '"a"* "b"* "OR"* "c"*');
    expect(ftsQuery('  -- "" '), isNull);
    expect(index.search('"; DROP TABLE files; --'), isEmpty);
  });

  test('the import graph resolves relative and self-package imports, '
      'and drops other packages', () {
    write('pubspec.yaml', 'name: demo_app\nversion: 1.0.0\n');
    write(
      'lib/login_screen.dart',
      "import 'auth/auth_service.dart';\n"
          "import 'package:demo_app/utils.dart';\n"
          "import 'package:flutter/material.dart';\n"
          "import 'dart:io';\n"
          'class LoginScreen {}',
    );
    write('lib/utils.dart', 'String helper() => "x";');
    index.update(project.path);

    final graph = index.importGraph();
    expect(
      graph.nodes,
      containsAll([
        'lib/auth/auth_service.dart',
        'lib/login_screen.dart',
        'lib/utils.dart',
      ]),
    );
    final edges = graph.edges.map((e) => (e.from, e.to)).toList();
    expect(
      edges,
      containsAll([
        ('lib/login_screen.dart', 'lib/auth/auth_service.dart'),
        ('lib/login_screen.dart', 'lib/utils.dart'),
      ]),
    );
    expect(edges.any((e) => e.$2.contains('flutter')), isFalse);
    expect(edges.any((e) => e.$2.contains('dart:io')), isFalse);
  });
}
