import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/common.dart';

import 'sqlite_open_stub.dart' if (dart.library.ffi) 'sqlite_open_io.dart';

/// What one indexing pass did.
class IndexReport {
  const IndexReport({
    required this.files,
    required this.added,
    required this.updated,
    required this.removed,
    required this.skipped,
    required this.milliseconds,
  });

  /// Files in the index afterwards.
  final int files;
  final int added;
  final int updated;
  final int removed;

  /// Too big, binary or unreadable.
  final int skipped;
  final int milliseconds;

  bool get changedAnything => added + updated + removed > 0;
}

/// One search result.
class SearchHit {
  const SearchHit({required this.path, required this.snippet});

  /// Relative to the project, with forward slashes.
  final String path;

  /// The matching text, with matches marked by « ».
  final String snippet;
}

/// Quest Graph's local index of one project: a SQLite file with a table of
/// files and an FTS5 full-text index of their paths and contents. Works
/// synchronously; [QuestGraph] runs it in a background isolate.
class GraphIndex {
  GraphIndex._(this._db);

  /// Opens (or creates) the index database at [dbPath].
  factory GraphIndex.open(String dbPath) {
    File(dbPath).parent.createSync(recursive: true);
    final db = openDatabase(dbPath);
    // Searches and updates run in separate isolates with their own
    // connections: wait for a lock instead of failing with "database is
    // locked". Set first, so even the next statement waits.
    db.execute('PRAGMA busy_timeout = 5000');
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('''
      CREATE TABLE IF NOT EXISTS files (
        path TEXT PRIMARY KEY,
        size INTEGER NOT NULL,
        mtime INTEGER NOT NULL
      );
      CREATE VIRTUAL TABLE IF NOT EXISTS file_text USING fts5(
        path, content, tokenize = "unicode61 tokenchars '_'"
      );
    ''');
    return GraphIndex._(db);
  }

  final CommonDatabase _db;

  /// Folders never indexed: version control, build output, dependencies.
  static const ignoredDirs = {
    '.git', '.dart_tool', 'build', 'node_modules', '.idea', '.vscode', //
    '.gradle', '.pub-cache', '.venv', 'venv', '__pycache__', 'Pods',
    'ephemeral', '.symlinks', 'DerivedData', '.next', 'dist', 'coverage',
  };

  /// Files never indexed by extension (binary or generated).
  static const ignoredExtensions = {
    'png', 'jpg', 'jpeg', 'gif', 'webp', 'ico', 'bmp', 'svgz', 'pdf', //
    'zip', 'gz', 'tar', '7z', 'rar', 'jar', 'aar', 'apk', 'aab', 'ipa',
    'exe', 'dll', 'so', 'dylib', 'lib', 'obj', 'o', 'a', 'class', 'pyc',
    'ttf', 'otf', 'woff', 'woff2', 'mp3', 'mp4', 'wav', 'ogg', 'mov',
    'sqlite', 'db', 'lock',
  };

  static const maxFileBytes = 512 * 1024;

  /// Brings the index up to date with [root]: reads new and changed files
  /// (by size and modified time), and drops deleted ones.
  IndexReport update(String root) {
    final clock = Stopwatch()..start();
    final known = {
      for (final row in _db.select('SELECT path, size, mtime FROM files'))
        row['path'] as String: (row['size'] as int, row['mtime'] as int),
    };
    final seen = <String>{};
    var added = 0, updated = 0, skipped = 0;

    final upsertFile = _db.prepare(
      'INSERT INTO files(path, size, mtime) VALUES (?, ?, ?) '
      'ON CONFLICT(path) DO UPDATE SET size = excluded.size, '
      'mtime = excluded.mtime',
    );
    final deleteText = _db.prepare('DELETE FROM file_text WHERE path = ?');
    final insertText = _db.prepare(
      'INSERT INTO file_text(path, content) VALUES (?, ?)',
    );

    _db.execute('BEGIN');
    try {
      for (final file in _files(Directory(root))) {
        final path = _relative(root, file.path);
        final stat = file.statSync();
        if (stat.size > maxFileBytes) {
          skipped++;
          continue;
        }
        final mtime = stat.modified.millisecondsSinceEpoch;
        seen.add(path);
        final before = known[path];
        if (before != null && before.$1 == stat.size && before.$2 == mtime) {
          continue; // unchanged
        }
        final content = _readText(file);
        if (content == null) {
          seen.remove(path);
          skipped++;
          continue;
        }
        upsertFile.execute([path, stat.size, mtime]);
        deleteText.execute([path]);
        insertText.execute([path, content]);
        before == null ? added++ : updated++;
      }

      final gone = known.keys.where((p) => !seen.contains(p)).toList();
      final deleteFile = _db.prepare('DELETE FROM files WHERE path = ?');
      for (final path in gone) {
        deleteFile.execute([path]);
        deleteText.execute([path]);
      }
      deleteFile.close();
      _db.execute('COMMIT');

      return IndexReport(
        files: seen.length,
        added: added,
        updated: updated,
        removed: gone.length,
        skipped: skipped,
        milliseconds: clock.elapsedMilliseconds,
      );
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    } finally {
      upsertFile.close();
      deleteText.close();
      insertText.close();
    }
  }

  /// Finds files whose path or content match every word of [query]
  /// (prefix matches, so "auth" finds "AuthService"), best first.
  List<SearchHit> search(String query, {int limit = 10}) =>
      _search(ftsQuery(query), limit);

  /// Like [search], but a file only needs to match some of the words:
  /// for an agent's task description ("fix the login redirect after auth").
  /// Files matching more words rank higher.
  List<SearchHit> searchAny(String task, {int limit = 10}) =>
      _search(ftsAnyQuery(task), limit);

  List<SearchHit> _search(String? match, int limit) {
    if (match == null) return const [];
    final rows = _db.select(
      "SELECT path, snippet(file_text, 1, '«', '»', '…', 12) AS snip "
      'FROM file_text WHERE file_text MATCH ? ORDER BY bm25(file_text, 5.0, 1.0) '
      'LIMIT ?',
      [match, limit],
    );
    return [
      for (final row in rows)
        SearchHit(path: row['path'] as String, snippet: row['snip'] as String),
    ];
  }

  int get fileCount =>
      _db.select('SELECT COUNT(*) AS n FROM files').first['n'] as int;

  void close() => _db.close();

  /// Every file under [dir], skipping ignored folders and file types.
  static Iterable<File> _files(Directory dir) sync* {
    final List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return; // unreadable folder
    }
    for (final entry in entries) {
      final name = entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (entry is Directory) {
        if (!ignoredDirs.contains(name)) yield* _files(entry);
      } else if (entry is File) {
        final dot = name.lastIndexOf('.');
        final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
        if (!ignoredExtensions.contains(ext)) yield entry;
      }
    }
  }

  /// Text content, or null for binary or unreadable files.
  static String? _readText(File file) {
    try {
      final bytes = file.readAsBytesSync();
      final head = bytes.length > 4096 ? bytes.sublist(0, 4096) : bytes;
      if (head.contains(0)) return null; // binary
      return utf8.decode(bytes, allowMalformed: true);
    } on FileSystemException {
      return null;
    }
  }

  static String _relative(String root, String path) {
    var relative = path.substring(root.length);
    relative = relative.replaceAll('\\', '/');
    return relative.startsWith('/') ? relative.substring(1) : relative;
  }
}

/// Turns what Bernard types into a safe FTS5 query: every word must match,
/// as a prefix. Quotes and FTS5 operators are neutralised. Null when there's
/// nothing to search for.
String? ftsQuery(String input) {
  final words = RegExp(
    r'[\p{L}\p{N}_]+',
    unicode: true,
  ).allMatches(input).map((m) => m.group(0)!).toList();
  if (words.isEmpty) return null;
  return words.map((w) => '"$w"*').join(' ');
}

/// Common English words that would match almost every file.
const _stopWords = {
  'a', 'an', 'and', 'are', 'as', 'at', 'be', 'by', 'can', 'do', 'does', //
  'for', 'from', 'how', 'i', 'in', 'is', 'it', 'its', 'make', 'me', 'my',
  'not', 'of', 'on', 'or', 'please', 'so', 'that', 'the', 'this', 'to',
  'up', 'we', 'when', 'where', 'which', 'with', 'you', 'add', 'fix', 'use',
  'should', 'after', 'before', 'into', 'new', 'all', 'some', 'there',
};

/// An FTS5 query where any meaningful word (3+ letters, not a stop word)
/// may match. Null when nothing is left to search for.
String? ftsAnyQuery(String task) {
  final words = {
    for (final m in RegExp(r'[\p{L}\p{N}_]+', unicode: true).allMatches(task))
      if (m.group(0)!.length >= 3 &&
          !_stopWords.contains(m.group(0)!.toLowerCase()))
        m.group(0)!.toLowerCase(),
  };
  if (words.isEmpty) return null;
  return words.map((w) => '"$w"*').join(' OR ');
}
