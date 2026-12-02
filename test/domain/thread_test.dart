// The thread's invariants, ported case for case from the PWA's tests/thread.test.ts.
import 'package:flutter_test/flutter_test.dart';
import 'package:kalachakra/domain/canon.dart';
import 'package:kalachakra/domain/ledger.dart';
import 'package:kalachakra/domain/models.dart';
import 'package:kalachakra/domain/thread.dart';

const h = 3600000;
const m = 60000;
final day0 = DateTime(2026, 11, 29).millisecondsSinceEpoch;
Snap act(String id) => Snap.ofActivity(defaultActivities.firstWhere((a) => a.id == id), defaultFocuses);
int _n = 0;
String id() => 'x${++_n}';
int at(double hours) => day0 + (hours * h).round();

/// A morning: sleep from 11 pm, then breakfast at 7, deep work from 7:30, still going at [now].
List<Span> morning([int? now]) {
  final n = now ?? at(9);
  var s = <Span>[];
  s = switchTo(s, act('k-sleep'), at(-1), 'sleep', n);
  s = switchTo(s, act('k-eat'), at(7), 'eat', n);
  s = switchTo(s, act('k-deep'), at(7.5), 'deep', n);
  return s;
}

Matcher throwsThread([Pattern? message]) => throwsA(isA<ThreadError>().having((e) => e.message, 'message', message == null ? anything : contains(message)));

void main() {
  test('BU 3.7.2: switching ends the last span at the instant the next begins; one open span', () {
    final s = morning();
    assertThread(s);
    expect(s.map((x) => [x.id, x.end]).toList(), [
      ['sleep', at(7)],
      ['eat', at(7.5)],
      ['deep', null],
    ]);
    expect(s.where((x) => x.isOpen).length, 1);
    expect(identical(switchTo(s, act('k-deep'), at(8), 'again', at(9)), s), isTrue, reason: 'switching to the same thing changes nothing');
    expect(() => switchTo(s, act('k-run'), at(10), 'late', at(9)), throwsThread());
  });

  test('“it began 30 minutes ago”, even before the current span began, never leaves a gap', () {
    final now = at(9);
    final s = switchTo(morning(now), act('k-run'), at(7.25), 'run', now);
    assertThread(s);
    expect(s.map((x) => x.id), ['sleep', 'eat', 'run']);
    expect(s[1].end, at(7.25));
  });

  test('moving a boundary moves both neighbours; it cannot swallow a span or reach past now', () {
    final now = at(9);
    final s = moveBoundary(morning(now), 'eat', at(7.75), now);
    assertThread(s);
    expect(s[1].end, s[2].start);
    expect(s[2].start, at(7.75));
    expect(() => moveBoundary(morning(now), 'eat', at(6), now), throwsThread('after'));
    expect(() => moveBoundary(morning(now), 'eat', now + m, now), throwsThread('before now'));
    expect(() => moveEnd(morning(now), 'deep', now, now), throwsThread('switch'));
    expect(moveStart(morning(now), 'sleep', at(-2), now)[0].start, at(-2));
    expect(moveStart(morning(now), 'deep', at(7.4), now)[1].end, at(7.4));
  });

  test('split and paint keep every minute accounted for (TU 1.11)', () {
    final now = at(9);
    final sp = split(morning(now), 'deep', at(8), 'deep2', now, act('k-meet'));
    assertThread(sp);
    expect(sp.map((x) => x.id), ['sleep', 'eat', 'deep', 'deep2']);
    expect(sp[3].end, isNull, reason: 'the open span stays open in its second part');
    expect(sp[3].title, 'Meetings / Administrative Tasks');

    final p = paint(morning(now), act('k-call'), at(6.5), at(7.2), id, now);
    assertThread(p);
    expect(p.map((x) => x.title), ['Sleep', 'Catching up / Phone Call', 'Meal Prep / Eating', 'Deep Focused Work']);

    final inside = paint(morning(now), act('k-social'), at(8), at(8.5), id, now);
    assertThread(inside);
    expect(inside.sublist(inside.length - 3).map((x) => [x.title, x.isOpen]).toList(), [
      ['Deep Focused Work', false],
      ['Social Media / Browsing', false],
      ['Deep Focused Work', true],
    ]);
    expect(() => paint(morning(now), act('k-call'), at(8), now + h, id, now), throwsThread('not over'));

    final before = paint(morning(now), act('k-call'), at(-5), at(-3), id, now);
    assertThread(before);
    expect(gaps(before, at(-6), now), [Gap(at(-3), at(-1))]);
  });

  test('stop and start: the time between is honestly untracked (MuU 3.1.1)', () {
    final now = at(12);
    var s = stop(morning(now), at(9));
    expect(s.last.end, at(9));
    expect(() => stop(s, at(10)), throwsThread('Nothing is running'));
    s = switchTo(s, act('k-code'), at(10), 'code', now);
    assertThread(s);
    expect(gaps(s, day0, now), [Gap(at(9), at(10))]);

    final l = ledger(ThreadState(activities: defaultActivities, focuses: defaultFocuses, spans: s), day0, at(24), now);
    expect(l.untracked.round(), 60);
    expect(l.total.round(), 11 * 60, reason: '12 hours since midnight, one of them untracked');

    expect(moveStart(s, 'code', at(9.5), now).firstWhere((x) => x.id == 'deep').end, at(9));
    expect(() => moveStart(s, 'code', at(8), now), throwsThread('cannot begin before'));
    expect(stop(switchTo(s, act('k-run'), now, 'r', now), now).map((x) => x.id), s.map((x) => x.id), reason: 'a stop the instant it began: it never was');
  });

  test('focus labels: snapshotted onto the span, totalled in the ledger', () {
    final now = at(9);
    final s = morning(now);
    expect(s.last.focus, 'Career, Work & Money');
    for (final a in defaultActivities) {
      expect(a.focusId == null || defaultFocuses.any((f) => f.id == a.focusId), isTrue, reason: a.id);
    }
    final l = ledger(ThreadState(activities: defaultActivities, focuses: defaultFocuses, spans: s), day0, at(24), now);
    expect(l.focus['f-career']!.round(), 90);
    expect(l.focus['f-health']!.round(), 450, reason: 'sleep and breakfast are Health');
  });

  test('remove leaves its time untracked, or gives it to the span before; relabel keeps the times', () {
    final now = at(9);
    final r = remove(morning(now), 'eat');
    assertThread(r);
    expect(gaps(r, day0, now), [Gap(at(7), at(7.5))]);
    expect(remove(morning(now), 'eat', merge: true)[0].end, at(7.5));
    expect(remove(morning(now), 'deep', merge: true).last.end, isNull, reason: 'the previous span is now what is being done');
    expect(remove(morning(now), 'deep').last.end, at(7.5), reason: 'or the thread is simply stopped');
    final rl = relabel(morning(now), 'eat', act('k-run'));
    expect(rl[1].title, 'Running / Walking');
    expect(rl[1].start, at(7));
    expect(rl[1].activityId, 'k-run');
  });

  test('repair makes two writers’ threads one, the same way whatever the order', () {
    final now = at(9);
    final phone = switchTo(morning(now), act('k-run'), at(8), 'p', now);
    final laptop = switchTo(morning(now), act('k-code'), at(8.5), 'l', now);
    final union = {
      for (final x in [...phone, ...laptop]) x.id: x,
    }.values.toList();
    expect(isValid(union), isFalse);
    final a = repair(union);
    final b = repair(union.reversed);
    assertThread(a);
    expect(a, b);
    expect(a.map((x) => x.id), ['sleep', 'eat', 'deep', 'p', 'l']);
  });

  test('a span crosses midnight in pieces; every minute of the day belongs to exactly one span', () {
    final now = at(9);
    final s = morning(now);
    final yesterday = dayPieces(s, DateTime(2026, 11, 28).millisecondsSinceEpoch, now);
    final today = dayPieces(s, day0, now);
    expect(yesterday.length, 1);
    expect(today.first.fromBefore, isTrue);
    expect(today.fold<int>(0, (a, p) => a + p.ms), 9 * h);
  });

  test('MaiU 6.15: the ledger accounts for where the time went; sleep is measured from rest spans', () {
    final now = at(9);
    final st = ThreadState(activities: defaultActivities, focuses: defaultFocuses, spans: morning(now));
    final l = ledger(st, day0, at(24), now);
    expect(l.total.round(), 9 * 60, reason: 'a day so far: never past now');
    expect(l.quality[TimeQuality.sustain]!.round(), 450);
    expect(l.quality[TimeQuality.shreyas]!.round(), 90);
    expect(l.dhira, 1);
    expect(l.rows.first.title, 'Sleep');
    expect(l.rows.firstWhere((r) => r.key == 'k:k-deep').target, 90);
    expect(sleepMinutes(st.spans, day0, now).round(), 8 * 60);
  });

  test('recent snaps: newest first, distinct, without what is running', () {
    final s = morning();
    expect(recentSnaps(s).map((x) => x.activityId), ['k-deep', 'k-eat', 'k-sleep']);
    expect(recentSnaps(s, except: s.last, limit: 1).map((x) => x.activityId), ['k-eat']);
  });

  test('annotate sets and clears notes and multipliers', () {
    var s = annotate(morning(), 'eat', notes: '  porridge ', vidya: true);
    expect(s[1].notes, 'porridge');
    expect(s[1].vidya, isTrue);
    s = annotate(s, 'eat', notes: '');
    expect(s[1].notes, isNull);
    expect(s[1].vidya, isTrue);
  });

  test('period ranges are whole local days, weeks from Monday, months and years', () {
    final wed = DateTime(2026, 12, 2, 15).millisecondsSinceEpoch;
    final (lo, hi) = periodRange(Period.week, wed);
    expect(DateTime.fromMillisecondsSinceEpoch(lo), DateTime(2026, 11, 30));
    expect(DateTime.fromMillisecondsSinceEpoch(hi), DateTime(2026, 12, 7));
    final (mlo, _) = periodRange(Period.month, wed, -1);
    expect(DateTime.fromMillisecondsSinceEpoch(mlo), DateTime(2026, 11));
  });
}
