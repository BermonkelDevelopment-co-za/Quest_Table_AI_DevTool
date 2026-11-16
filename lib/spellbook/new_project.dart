import 'dart:io';

import '../chat/checks.dart';

enum ProjectKind { flutter, react }

/// The "Conjure" spells: a new project made by the app itself with the
/// standard command-line tools, so no agent spends tokens on boilerplate.
/// - Flutter: `flutter create --org <org> <name>`.
/// - React: Vite's React template (`create-vite`), then `npm install`.
/// Both then `git init`.
class NewProject {
  const NewProject({
    required this.kind,
    required this.parentDir,
    required this.name,
    this.org = defaultOrg,
    this.typescript = true,
    this.gitInit = true,
  });

  static const defaultOrg = 'za.co.bermonkeldevelopment';

  /// create-vite 6: Vite 7 needs Node 20.19+, this PC has 20.18.
  /// shortcut: pinned to 6, move to @latest once Node is updated.
  static const createVite = 'create-vite@6';

  final ProjectKind kind;
  final String parentDir;
  final String name;

  /// Flutter only: reverse domain for the Android/iOS package id.
  final String org;

  /// React only: the react-ts template instead of plain JavaScript.
  final bool typescript;
  final bool gitInit;

  String get projectDir => '$parentDir${Platform.pathSeparator}$name';

  /// The commands in order: create in the parent folder, then set up the
  /// new project inside it.
  List<(String command, String dir)> get commands => [
    ...switch (kind) {
      ProjectKind.flutter => [('flutter create --org $org $name', parentDir)],
      ProjectKind.react => [
        (
          'npx --yes $createVite $name --template '
              '${typescript ? 'react-ts' : 'react'}',
          parentDir,
        ),
        ('npm install', projectDir),
      ],
    },
    if (gitInit) ('git init', projectDir),
  ];

  /// Why [name] can't be used for this kind of project, or null.
  String? nameProblem() => switch (kind) {
    ProjectKind.flutter => projectNameProblem(name),
    ProjectKind.react => npmNameProblem(name),
  };

  /// Runs the commands with [run]; stops at the first failure and returns
  /// every result so far.
  Future<List<CheckResult>> cast(
    CheckRunner run, {
    void Function(String command)? onStart,
  }) async {
    final results = <CheckResult>[];
    for (final (command, dir) in commands) {
      onStart?.call(command);
      final result = await run(command, dir);
      results.add(result);
      if (!result.passed) break;
    }
    return results;
  }
}

/// Dart's reserved words, which `flutter create` refuses as package names.
const _reserved = {
  'abstract',
  'as',
  'assert',
  'async',
  'await',
  'base',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'covariant',
  'default',
  'deferred',
  'do',
  'dynamic',
  'else',
  'enum',
  'export',
  'extends',
  'extension',
  'external',
  'factory',
  'false',
  'final',
  'finally',
  'for',
  'function',
  'get',
  'hide',
  'if',
  'implements',
  'import',
  'in',
  'interface',
  'is',
  'late',
  'library',
  'mixin',
  'new',
  'null',
  'of',
  'on',
  'operator',
  'part',
  'required',
  'rethrow',
  'return',
  'sealed',
  'set',
  'show',
  'static',
  'super',
  'switch',
  'sync',
  'this',
  'throw',
  'true',
  'try',
  'type',
  'typedef',
  'var',
  'void',
  'when',
  'while',
  'with',
  'yield',
  'flutter',
  'test',
};

/// Why [name] can't be a Flutter project name, or null when it can.
String? projectNameProblem(String name) {
  if (name.isEmpty) return 'Give the app a name';
  if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(name)) {
    return 'Use lowercase letters, digits and underscores, starting with a '
        'letter (e.g. my_app)';
  }
  if (_reserved.contains(name)) return '"$name" is a reserved word in Dart';
  return null;
}

/// Why [org] can't be used for --org, or null when it can.
String? orgProblem(String org) =>
    RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$').hasMatch(org)
    ? null
    : 'Use a reverse domain like za.co.example';

/// Why [name] can't be an npm package (and folder) name, or null.
String? npmNameProblem(String name) {
  if (name.isEmpty) return 'Give the app a name';
  if (name.length > 214) return 'Keep the name under 214 characters';
  if (!RegExp(r'^[a-z0-9][a-z0-9._-]*$').hasMatch(name)) {
    return 'Use lowercase letters, digits, dashes, dots and underscores, '
        'starting with a letter or digit (e.g. my-app)';
  }
  return null;
}
