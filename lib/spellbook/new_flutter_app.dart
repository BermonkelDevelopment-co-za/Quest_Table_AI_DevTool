import 'dart:io';

import '../chat/checks.dart';

/// The "New Flutter app" spell: `flutter create` (and `git init`) run by the
/// app itself, so no agent spends tokens on boilerplate.
class NewFlutterApp {
  const NewFlutterApp({
    required this.parentDir,
    required this.name,
    this.org = defaultOrg,
    this.gitInit = true,
  });

  static const defaultOrg = 'za.co.bermonkeldevelopment';

  final String parentDir;
  final String name;

  /// Reverse domain for the Android/iOS package id, e.g. za.co.example.
  final String org;
  final bool gitInit;

  String get projectDir => '$parentDir${Platform.pathSeparator}$name';

  /// The commands in order: create in the parent folder, then git in the app.
  List<(String command, String dir)> get commands => [
    ('flutter create --org $org $name', parentDir),
    if (gitInit) ('git init', projectDir),
  ];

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
