import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kalachakra/data/thread_repository.dart';
import 'package:kalachakra/domain/canon.dart';
import 'package:kalachakra/domain/command.dart';
import 'package:kalachakra/domain/models.dart';
import 'package:kalachakra/domain/notice_plan.dart';
import 'package:kalachakra/domain/thread.dart';
import 'package:kalachakra/services/command_executor.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  group('Command encoding', () {
    const all = <Command>[
      StartActivity('k-deep'),
      StartActivity('k-deep', minutesAgo: 15),
      StartPrevious(),
      StopThread(),
      ExtendMeasure(10),
      OpenApp(),
      OpenApp(switcher: true),
    ];
    test('every command survives encode → parse', () {
      for (final c in all) {
        expect(Command.parse(c.encode()), c, reason: c.encode());
      }
    });
    test('junk is rejected', () {
      for (final s in [null, '', 'start:', 'extend:0', 'extend:x', 'bogus', 'extend:99999']) {
        expect(Command.parse(s), isNull, reason: '$s');
      }
    });
    test('deep links', () {
      expect(Command.fromUri(Uri.parse('kalachakra://start/k-run')), const StartActivity('k-run'));
      expect(Command.fromUri(Uri.parse('kalachakra://start/k-run?ago=10')), const StartActivity('k-run', minutesAgo: 10));
      expect(Command.fromUri(Uri.parse('kalachakra://stop')), const StopThread());
      expect(Command.fromUri(Uri.parse('kalachakra://previous')), const StartPrevious());
      expect(Command.fromUri(Uri.parse('kalachakra://switch')), const OpenApp(switcher: true));
      expect(Command.fromUri(Uri.parse('/start/k-eat')), const StartActivity('k-eat'));
      expect(Command.fromUri(Uri.parse('kalachakra://nope')), isNull);
    });
  });

  group('Notice plan', () {
    final t0 = DateTime(2026, 12, 1, 9).millisecondsSinceEpoch;
    Snap snap(String id) => Snap.ofActivity(defaultActivities.firstWhere((a) => a.id == id), defaultFocuses);
    List<Span> thread() {
      var s = switchTo(<Span>[], snap('k-eat'), t0 - 3600000, 'a', t0);
      s = switchTo(s, snap('k-run'), t0 - 1800000, 'b', t0);
      return switchTo(s, snap('k-deep'), t0, 'c', t0);
    }

    ThreadState st(List<Span> s) => ThreadState(activities: defaultActivities, focuses: defaultFocuses, spans: s);
    List<Notice> plan(List<Span> s, {bool android = true, String? ext, int idle = 0, int? now}) =>
        planNotices(state: st(s), measureAlerts: true, ongoing: true, idleMinutes: idle, extendMeta: ext, now: now ?? t0 + 60000, android: android);

    test('Android: ongoing "now" with two recent switches and stop; the measure alert at start + measure', () {
      final p = plan(thread());
      final now = p.firstWhere((n) => n.kind == NoticeKind.now);
      expect(now.title, 'Deep Focused Work');
      expect(now.since, t0);
      expect(now.actions.map((a) => a.command.encode()), ['start:k-run', 'start:k-eat', 'stop']);
      final m = p.firstWhere((n) => n.kind == NoticeKind.measure);
      expect(m.at, t0 + 90 * 60000);
      expect(m.actions.map((a) => a.command.encode()), ['extend:10', 'start:k-run', 'stop']);
    });

    test('iOS: no ongoing notification; generic actions, one opening the switcher in the foreground', () {
      final p = plan(thread(), android: false);
      expect(p.map((n) => n.kind), [NoticeKind.measure]);
      final acts = p.single.actions;
      expect(acts.map((a) => a.command.encode()), ['extend:10', 'previous', 'open:switch', 'stop']);
      expect(acts.where((a) => a.foreground).map((a) => a.title), ['Switch…']);
    });

    test('an extension moves the alert; an extension for another span is ignored; past alerts are not scheduled', () {
      expect(plan(thread(), ext: encodeExtend('c', t0 + 100 * 60000)).firstWhere((n) => n.kind == NoticeKind.measure).at, t0 + 100 * 60000);
      expect(plan(thread(), ext: encodeExtend('b', t0 + 100 * 60000)).firstWhere((n) => n.kind == NoticeKind.measure).at, t0 + 90 * 60000);
      expect(plan(thread(), now: t0 + 91 * 60000).where((n) => n.kind == NoticeKind.measure), isEmpty);
    });

    test('stopped: an idle reminder only when asked for, resuming what was last', () {
      final stopped = stop(thread(), t0 + 600000);
      expect(plan(stopped), isEmpty);
      final p = plan(stopped, idle: 30, now: t0 + 700000);
      expect(p.single.kind, NoticeKind.idle);
      expect(p.single.at, t0 + 600000 + 30 * 60000);
      expect(p.single.actions.first.command, const StartPrevious());
      expect(p.single.actions.first.title, 'Resume Deep Focused Work');
    });
  });

  group('CommandExecutor on real SQLite', () {
    sqfliteFfiInit();
    late Directory dir;
    late ThreadRepository repo;
    var now = DateTime(2026, 12, 1, 9).millisecondsSinceEpoch;
    late CommandExecutor ex;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('kx');
      repo = await ThreadRepository.open(path: '${dir.path}/k.db', factory: databaseFactoryFfi);
      ex = CommandExecutor(repo, clock: () => now);
    });
    tearDown(() async {
      await repo.close();
      await dir.delete(recursive: true);
    });

    test('start, previous, extend, stop, resume: the notification actions end to end', () async {
      await ex.run(const StartActivity('k-eat', minutesAgo: 20));
      now += 60000;
      await ex.run(const StartActivity('k-deep'));
      now += 60000;
      await ex.run(const StartPrevious());
      var s = (await repo.load()).spans;
      expect(s.map((x) => x.activityId), ['k-eat', 'k-deep', 'k-eat']);
      expect(isValid(s), isTrue);

      await ex.run(const ExtendMeasure(10));
      expect(await repo.meta(extendKey), encodeExtend(s.last.id, now + 600000));

      now += 60000;
      await ex.run(const StopThread());
      expect(await repo.meta(extendKey), isNull);
      expect((await repo.load()).active, isNull);
      await expectLater(ex.run(const StopThread()), throwsA(isA<ThreadError>()));
      await expectLater(ex.run(const ExtendMeasure(10)), throwsA(isA<ThreadError>()));

      now += 60000;
      await ex.run(const StartPrevious()); // resume after a stop
      s = (await repo.load()).spans;
      expect(s.last.activityId, 'k-eat');
      expect(s.last.isOpen, isTrue);
      await expectLater(ex.run(const StartActivity('nope')), throwsA(isA<ThreadError>()));
    });
  });
}
