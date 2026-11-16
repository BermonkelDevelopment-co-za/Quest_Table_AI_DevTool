import 'package:sqlite3/common.dart';

/// Quest Graph needs native SQLite; the web preview never opens a project.
CommonDatabase openDatabase(String path) =>
    throw UnsupportedError('Quest Graph is not available on the web');
