// Reads and writes the thread. Every mutation runs inside one transaction that re-reads the spans, applies a pure
// operation from domain/thread.dart and writes back only what changed. That keeps several writers safe on one file:
// the UI isolate, a background isolate answering a notification action, and the iOS App Intents.
import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../core/ids.dart';
import '../domain/canon.dart';
import '../domain/models.dart';
import '../domain/thread.dart' as thread;
import 'database.dart';

class ThreadRepository {
  ThreadRepository(this.db);

  final Database db;

  static Future<ThreadRepository> open({String? path, DatabaseFactory? factory}) async {
    final db = await openThreadDb(path ?? await defaultDbPath(), factory: factory);
    final repo = ThreadRepository(db);
    await repo.seedDefaults();
    return repo;
  }

  Future<void> close() => db.close();

  /// First run: the default activities and focuses (stable ids shared with the PWA).
  Future<void> seedDefaults() async {
    await db.transaction((txn) async {
      final seeded = await _meta(txn, 'seeded');
      if (seeded != null) return;
      final count = Sqflite.firstIntValue(await txn.rawQuery('SELECT COUNT(*) FROM activities')) ?? 0;
      if (count == 0) {
        for (final f in defaultFocuses) {
          await txn.insert('focuses', focusRow(f), conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        for (final a in defaultActivities) {
          await txn.insert('activities', activityRow(a), conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }
      await _setMeta(txn, 'seeded', DateTime.now().toIso8601String());
    });
  }

  // ── reading ──────────────────────────────────────────────────────────────────────────────────────────

  Future<ThreadState> load() async {
    final acts = (await db.query('activities', orderBy: 'sort, title')).map(activityOf).toList();
    final focs = (await db.query('focuses', orderBy: 'sort, title')).map(focusOf).toList();
    final spans = await _spans(db);
    return ThreadState(activities: acts, focuses: focs, spans: spans);
  }

  static Future<List<Span>> _spans(DatabaseExecutor ex) async {
    final rows = await ex.query('spans', orderBy: 'start_ms, id');
    final spans = rows.map(spanOf).toList();
    // A safety net: should two writers ever have left an overlap, make the thread whole again the same way the PWA's
    // sync does.
    return thread.isValid(spans) ? spans : thread.repair(spans);
  }

  Future<String?> meta(String key) => _meta(db, key);
  Future<void> setMeta(String key, String? value) => _setMeta(db, key, value);

  static Future<String?> _meta(DatabaseExecutor ex, String key) async {
    final r = await ex.query('meta', where: 'key = ?', whereArgs: [key], limit: 1);
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  static Future<void> _setMeta(DatabaseExecutor ex, String key, String? value) async {
    if (value == null) {
      await ex.delete('meta', where: 'key = ?', whereArgs: [key]);
    } else {
      await ex.insert('meta', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  // ── writing the thread ───────────────────────────────────────────────────────────────────────────────

  /// Apply [op] to the spans as they are in the database right now, and save the result. Returns the new spans.
  /// [op] may throw a ThreadError; then nothing is written.
  Future<List<Span>> mutate(List<Span> Function(List<Span> spans) op) {
    return db.transaction((txn) async {
      final before = await _spans(txn);
      final after = op(before);
      if (identical(after, before)) return before;
      await _writeDiff(txn, before, after);
      return after;
    });
  }

  static Future<void> _writeDiff(Transaction txn, List<Span> before, List<Span> after) async {
    final old = {for (final s in before) s.id: s};
    final batch = txn.batch();
    final keep = <String>{};
    for (final s in after) {
      keep.add(s.id);
      if (old[s.id] != s) batch.insert('spans', spanRow(s), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    for (final id in old.keys) {
      if (!keep.contains(id)) batch.delete('spans', where: 'id = ?', whereArgs: [id]);
    }
    await batch.commit(noResult: true);
  }

  // ── activities and focuses ───────────────────────────────────────────────────────────────────────────

  Future<void> saveActivity(Activity a) => db.insert('activities', activityRow(a), conflictAlgorithm: ConflictAlgorithm.replace);
  Future<void> saveFocus(Focus f) => db.insert('focuses', focusRow(f), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<Activity> newActivity({
    required String title,
    required Kosha kosha,
    required TimeQuality quality,
    int minutes = 0,
    String? focusId,
    bool rest = false,
  }) async {
    final max = Sqflite.firstIntValue(await db.rawQuery('SELECT COALESCE(MAX(sort), 0) FROM activities')) ?? 0;
    final a = Activity(id: 'k-${newId()}', title: title.trim(), kosha: kosha, quality: quality, minutes: minutes, focusId: focusId, rest: rest, order: max + 1);
    await saveActivity(a);
    return a;
  }

  // ── export and import ────────────────────────────────────────────────────────────────────────────────

  /// A consistent copy of the database, as a standalone file (no WAL side files), at [toPath].
  Future<File> exportTo(String toPath) async {
    final f = File(toPath);
    if (f.existsSync()) f.deleteSync();
    try {
      await db.execute('VACUUM INTO ?', [toPath]);
    } on DatabaseException {
      // SQLite before 3.27 (Android 10 and older): fold the WAL into the main file, then copy it.
      await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
      await File(db.path).copy(toPath);
    }
    return f;
  }

  /// Replace the thread with the activities, focuses and spans of another Kālacakra database: one exported from
  /// this app or from the PWA (schema 3 or later). Returns how many spans came in.
  Future<int> importFrom(String path, {DatabaseFactory? factory}) async {
    final f = factory ?? databaseFactory;
    final other = await f.openDatabase(path, options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
    try {
      final tables = (await other.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'")).map((r) => r['name']).toSet();
      if (!tables.contains('spans') || !tables.contains('activities')) {
        throw const FormatException('This is not a Kālacakra database (it has no thread).');
      }
      final acts = (await other.query('activities')).map(activityOf).toList();
      final focs = tables.contains('focuses') ? (await other.query('focuses')).map(focusOf).toList() : <Focus>[];
      final spans = thread.repair((await other.query('spans')).map(spanOf));
      await db.transaction((txn) async {
        await txn.delete('spans');
        await txn.delete('activities');
        await txn.delete('focuses');
        final b = txn.batch();
        for (final x in focs) {
          b.insert('focuses', focusRow(x));
        }
        for (final x in acts) {
          b.insert('activities', activityRow(x));
        }
        for (final x in spans) {
          b.insert('spans', spanRow(x));
        }
        await b.commit(noResult: true);
        await _setMeta(txn, 'seeded', 'import');
      });
      return spans.length;
    } finally {
      await other.close();
    }
  }
}

// ── row mapping ────────────────────────────────────────────────────────────────────────────────────────

int _b(bool v) => v ? 1 : 0;
bool _isTrue(Object? v) => v == 1 || v == true;

Map<String, Object?> spanRow(Span s) => {
  'id': s.id,
  'start_ms': s.start,
  'end_ms': s.end,
  'title': s.title,
  'kosha': s.kosha.name,
  'sphere': s.sphere.name,
  'quality': s.quality.name,
  'activity_id': s.activityId,
  'vow_id': s.vowId,
  'intention_id': s.intentionId,
  'target': s.target,
  'rest': _b(s.rest),
  'notes': s.notes,
  'vidya': _b(s.vidya),
  'shraddha': _b(s.shraddha),
  'upanishad': _b(s.upanishad),
  'focus_id': s.focusId,
  'focus': s.focus,
};

Span spanOf(Map<String, Object?> r) => Span(
  id: r['id']! as String,
  start: (r['start_ms']! as num).toInt(),
  end: (r['end_ms'] as num?)?.toInt(),
  title: r['title']! as String,
  kosha: Kosha.parse(r['kosha'] as String?),
  sphere: Sphere.parse(r['sphere'] as String?),
  quality: TimeQuality.parse(r['quality'] as String?),
  activityId: r['activity_id'] as String?,
  vowId: r['vow_id'] as String?,
  intentionId: r['intention_id'] as String?,
  target: (r['target'] as num?)?.toInt(),
  rest: _isTrue(r['rest']),
  notes: r['notes'] as String?,
  vidya: _isTrue(r['vidya']),
  shraddha: _isTrue(r['shraddha']),
  upanishad: _isTrue(r['upanishad']),
  focusId: r['focus_id'] as String?,
  focus: r['focus'] as String?,
);

Map<String, Object?> activityRow(Activity a) => {
  'id': a.id,
  'title': a.title,
  'kosha': a.kosha.name,
  'sphere': a.sphere.name,
  'quality': a.quality.name,
  'minutes': a.minutes,
  'rest': _b(a.rest),
  'sort': a.order,
  'archived': _b(a.archived),
  'focus_id': a.focusId,
};

Activity activityOf(Map<String, Object?> r) => Activity(
  id: r['id']! as String,
  title: r['title']! as String,
  kosha: Kosha.parse(r['kosha'] as String?),
  sphere: Sphere.parse(r['sphere'] as String?),
  quality: TimeQuality.parse(r['quality'] as String?),
  minutes: (r['minutes'] as num?)?.toInt() ?? 0,
  rest: _isTrue(r['rest']),
  order: (r['sort'] as num?)?.toInt() ?? 0,
  archived: _isTrue(r['archived']),
  focusId: r['focus_id'] as String?,
);

/// Colours are stored as "#RRGGBB", as the PWA does.
Map<String, Object?> focusRow(Focus f) => {
  'id': f.id,
  'title': f.title,
  'color': '#${(f.color & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
  'sort': f.order,
  'archived': _b(f.archived),
};

Focus focusOf(Map<String, Object?> r) {
  final hex = (r['color'] as String? ?? '#8A9099').replaceFirst('#', '');
  return Focus(
    id: r['id']! as String,
    title: r['title']! as String,
    color: 0xFF000000 | (int.tryParse(hex, radix: 16) ?? 0x8A9099),
    order: (r['sort'] as num?)?.toInt() ?? 0,
    archived: _isTrue(r['archived']),
  );
}
