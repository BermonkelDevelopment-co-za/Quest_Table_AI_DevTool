import 'package:sqlite3/sqlite3.dart';

Database openDatabase(String path) => sqlite3.open(path);
