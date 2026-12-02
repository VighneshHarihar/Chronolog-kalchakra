// The repository against real SQLite (FFI): seeding, the transactional mutate, the row round trip, export and import
// (including a database laid out like the PWA's export).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kalachakra/data/thread_repository.dart';
import 'package:kalachakra/domain/canon.dart';
import 'package:kalachakra/domain/models.dart';
import 'package:kalachakra/domain/thread.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;
  late Directory dir;
  late ThreadRepository repo;
  final t0 = DateTime(2026, 12, 1, 8).millisecondsSinceEpoch;
  Snap snap(String id) => Snap.ofActivity(defaultActivities.firstWhere((a) => a.id == id), defaultFocuses);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('kalachakra_test');
    repo = await ThreadRepository.open(path: '${dir.path}/k.db', factory: factory);
  });
  tearDown(() async {
    await repo.close();
    await dir.delete(recursive: true);
  });

  test('first open seeds the default activities and focuses once', () async {
    final s = await repo.load();
    expect(s.activities.length, defaultActivities.length);
    expect(s.focuses, defaultFocuses);
    expect(s.activities.firstWhere((a) => a.id == 'k-sleep'), defaultActivities.first);
    await repo.seedDefaults();
    expect((await repo.load()).activities.length, defaultActivities.length);
  });

  test('mutate applies a pure op to what is stored and round-trips every field', () async {
    await repo.mutate((s) => switchTo(s, snap('k-sleep'), t0 - 9 * 3600000, 'a', t0));
    await repo.mutate((s) => switchTo(s, snap('k-deep'), t0, 'b', t0));
    await repo.mutate((s) => annotate(s, 'a', notes: 'deep sleep', vidya: true, upanishad: true));
    final s = (await repo.load()).spans;
    expect(s.map((x) => x.id), ['a', 'b']);
    expect(s[0].end, t0);
    expect(s[0].rest, isTrue);
    expect(s[0].notes, 'deep sleep');
    expect(s[0].vidya && s[0].upanishad && !s[0].shraddha, isTrue);
    expect(s[1].isOpen, isTrue);
    expect(s[1].focus, 'Career, Work & Money');
    expect(s[1].target, 90);
    // a failing op writes nothing
    await expectLater(repo.mutate((s) => stop(stop(s, t0 + 1000), t0 + 2000)), throwsA(isA<ThreadError>()));
    expect((await repo.load()).spans.last.isOpen, isTrue);
  });

  test('two writers on one file: each mutate sees the other’s write', () async {
    final other = await ThreadRepository.open(path: '${dir.path}/k.db', factory: factory);
    await repo.mutate((s) => switchTo(s, snap('k-eat'), t0, 'a', t0));
    await other.mutate((s) => switchTo(s, snap('k-run'), t0 + 60000, 'b', t0 + 60000));
    await repo.mutate((s) => stop(s, t0 + 120000));
    final s = (await repo.load()).spans;
    expect(s.map((x) => [x.id, x.end]).toList(), [
      ['a', t0 + 60000],
      ['b', t0 + 120000],
    ]);
    await other.close();
  });

  test('export, then import into a fresh database, gives the same thread', () async {
    await repo.mutate((s) => switchTo(s, snap('k-eat'), t0, 'a', t0));
    await repo.mutate((s) => switchTo(s, snap('k-code'), t0 + 1800000, 'b', t0 + 1800000));
    final custom = await repo.newActivity(title: 'Sitar practice', kosha: Kosha.ananda, quality: TimeQuality.shreyas, minutes: 40);
    await repo.saveFocus(const Focus(id: 'f-music', title: 'Music', color: 0xFF9C8FD6, order: 6));
    final file = await repo.exportTo('${dir.path}/export.sqlite');
    expect(file.existsSync(), isTrue);

    final fresh = await ThreadRepository.open(path: '${dir.path}/fresh.db', factory: factory);
    final n = await fresh.importFrom(file.path, factory: factory);
    expect(n, 2);
    final a = await repo.load();
    final b = await fresh.load();
    expect(b.spans, a.spans);
    expect(b.activities.firstWhere((x) => x.id == custom.id).title, 'Sitar practice');
    expect(b.focuses.firstWhere((x) => x.id == 'f-music').color, 0xFF9C8FD6);
    await fresh.close();
  });

  test('imports a database shaped like the PWA export (extra tables, schema 4)', () async {
    final path = '${dir.path}/pwa.sqlite';
    final pwa = await factory.openDatabase(path);
    await pwa.execute('CREATE TABLE vows (id TEXT PRIMARY KEY, title TEXT NOT NULL)');
    await pwa.execute(
      'CREATE TABLE activities (id TEXT PRIMARY KEY, title TEXT NOT NULL, kosha TEXT NOT NULL, sphere TEXT NOT NULL, quality TEXT NOT NULL, '
      'minutes INTEGER NOT NULL DEFAULT 0, rest INTEGER NOT NULL DEFAULT 0, sort INTEGER NOT NULL DEFAULT 0, archived INTEGER NOT NULL DEFAULT 0, focus_id TEXT)',
    );
    await pwa.execute(
      'CREATE TABLE focuses (id TEXT PRIMARY KEY, title TEXT NOT NULL, color TEXT NOT NULL, sort INTEGER NOT NULL DEFAULT 0, archived INTEGER NOT NULL DEFAULT 0)',
    );
    await pwa.execute(
      'CREATE TABLE spans (id TEXT PRIMARY KEY, start_ms INTEGER NOT NULL, end_ms INTEGER, title TEXT NOT NULL, kosha TEXT NOT NULL, sphere TEXT NOT NULL, '
      'quality TEXT NOT NULL, activity_id TEXT, vow_id TEXT, intention_id TEXT, target INTEGER, rest INTEGER NOT NULL DEFAULT 0, notes TEXT, '
      'vidya INTEGER NOT NULL DEFAULT 0, shraddha INTEGER NOT NULL DEFAULT 0, upanishad INTEGER NOT NULL DEFAULT 0, focus_id TEXT, focus TEXT)',
    );
    await pwa.insert('activities', {'id': 'k-x', 'title': 'Chant', 'kosha': 'ananda', 'sphere': 'inner', 'quality': 'shreyas', 'minutes': 20});
    await pwa.insert('focuses', {'id': 'f-relax', 'title': 'Relaxation', 'color': '#7A9E9F'});
    // two overlapping spans, as two unsynced devices might leave them: import repairs the thread
    await pwa.insert('spans', {
      'id': 's1',
      'start_ms': t0,
      'end_ms': t0 + 3600000,
      'title': 'Chant',
      'kosha': 'ananda',
      'sphere': 'inner',
      'quality': 'shreyas',
      'activity_id': 'k-x',
    });
    await pwa.insert('spans', {
      'id': 's2',
      'start_ms': t0 + 1800000,
      'end_ms': null,
      'title': 'Vow: read',
      'kosha': 'vijnana',
      'sphere': 'outer',
      'quality': 'shreyas',
      'vow_id': 'v1',
    });
    await pwa.close();

    expect(await repo.importFrom(path, factory: factory), 2);
    final s = await repo.load();
    expect(s.activities.map((a) => a.title), ['Chant']);
    expect(s.spans.first.end, t0 + 1800000);
    expect(s.spans.last.vowId, 'v1');
    expect(isValid(s.spans), isTrue);
  });

  test('importing something that is not a Kālacakra database is refused and changes nothing', () async {
    final path = '${dir.path}/other.sqlite';
    final o = await factory.openDatabase(path);
    await o.execute('CREATE TABLE t (x)');
    await o.close();
    await expectLater(repo.importFrom(path, factory: factory), throwsFormatException);
    expect((await repo.load()).activities.length, defaultActivities.length);
  });

  test('meta values set, read and clear', () async {
    await repo.setMeta('k', 'v');
    expect(await repo.meta('k'), 'v');
    await repo.setMeta('k', null);
    expect(await repo.meta('k'), isNull);
  });
}
