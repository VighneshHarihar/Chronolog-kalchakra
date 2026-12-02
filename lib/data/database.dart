// The thread as a SQLite database. The activities, focuses and spans tables match the PWA's schema column for column
// (VighneshHarihar/Upanishadh kalachakra/src/lib/db.ts, schema 4), so a database exported there imports here and an
// export from here opens in any SQLite tool.
//
// The iOS App Intents (ios/Runner/KalachakraIntents.swift) read and write this same file by name: keep
// [dbFileName] and the spans columns in step with that file.
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

const dbFileName = 'kalachakra.db';

/// Bumped when the schema changes; [_migrate] brings older files forward.
const schemaVersion = 1;

const _schema = <String>[
  'CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT)',
  '''
CREATE TABLE IF NOT EXISTS activities (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  kosha TEXT NOT NULL,
  sphere TEXT NOT NULL,
  quality TEXT NOT NULL,
  minutes INTEGER NOT NULL DEFAULT 0,
  rest INTEGER NOT NULL DEFAULT 0,
  sort INTEGER NOT NULL DEFAULT 0,
  archived INTEGER NOT NULL DEFAULT 0,
  focus_id TEXT
)''',
  '''
CREATE TABLE IF NOT EXISTS focuses (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  color TEXT NOT NULL,
  sort INTEGER NOT NULL DEFAULT 0,
  archived INTEGER NOT NULL DEFAULT 0
)''',
  '''
CREATE TABLE IF NOT EXISTS spans (
  id TEXT PRIMARY KEY,
  start_ms INTEGER NOT NULL,
  end_ms INTEGER,
  title TEXT NOT NULL,
  kosha TEXT NOT NULL,
  sphere TEXT NOT NULL,
  quality TEXT NOT NULL,
  activity_id TEXT, vow_id TEXT, intention_id TEXT,
  target INTEGER,
  rest INTEGER NOT NULL DEFAULT 0,
  notes TEXT,
  vidya INTEGER NOT NULL DEFAULT 0, shraddha INTEGER NOT NULL DEFAULT 0, upanishad INTEGER NOT NULL DEFAULT 0,
  focus_id TEXT, focus TEXT
)''',
  'CREATE INDEX IF NOT EXISTS spans_start ON spans(start_ms)',
  '''
CREATE VIEW IF NOT EXISTS thread AS
  SELECT id,
         strftime('%Y-%m-%dT%H:%M:%SZ', start_ms / 1000, 'unixepoch') AS start_utc,
         CASE WHEN end_ms IS NULL THEN NULL ELSE strftime('%Y-%m-%dT%H:%M:%SZ', end_ms / 1000, 'unixepoch') END AS end_utc,
         ROUND((COALESCE(end_ms, CAST(strftime('%s', 'now') AS INTEGER) * 1000) - start_ms) / 60000.0, 1) AS minutes,
         title, kosha, quality, focus, rest, vow_id, activity_id, notes
  FROM spans ORDER BY start_ms''',
];

/// Where the database lives. On iOS this is the app's Documents directory, which the Swift intents open by name.
Future<String> defaultDbPath() async => p.join(await getDatabasesPath(), dbFileName);

Future<Database> openThreadDb(String path, {DatabaseFactory? factory}) async {
  final f = factory ?? databaseFactory;
  return f.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: schemaVersion,
      onConfigure: (db) async {
        // WAL lets the UI read while a background isolate or an iOS intent writes; wait rather than fail on a lock.
        await db.rawQuery('PRAGMA journal_mode=WAL');
        await db.rawQuery('PRAGMA busy_timeout=5000');
      },
      onCreate: (db, _) => createSchema(db),
      onUpgrade: _migrate,
    ),
  );
}

Future<void> createSchema(DatabaseExecutor db) async {
  for (final s in _schema) {
    await db.execute(s);
  }
  await db.insert('meta', {'key': 'app', 'value': 'kalachakra'}, conflictAlgorithm: ConflictAlgorithm.replace);
}

Future<void> _migrate(Database db, int from, int to) async {
  // Version 1 is the first schema; future migrations go here, one `if (from < n)` block per version.
  await createSchema(db);
}
