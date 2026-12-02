// The thread (sūtra, BU 3.7.2): time, one span after another. Spans never overlap and at most one is open (the
// last: what is being done now). Switching ends the last span at the very instant the next begins. Stopping leaves
// the time until the next start untracked (MuU 3.1.1).
//
// Every operation is pure: it takes the spans and returns new spans, and throws ThreadError rather than ever returning
// an overlap. A line-for-line port of the PWA's src/lib/thread.ts, verified by the same test cases.
import 'models.dart';

class ThreadError implements Exception {
  const ThreadError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Same thing being done: the same vow, activity, or (ad hoc) the same title.
bool sameThing(Span sp, Snap snap) {
  if (snap.vowId != null) return sp.vowId == snap.vowId;
  if (snap.activityId != null) return sp.activityId == snap.activityId && sp.vowId == null;
  return sp.vowId == null && sp.activityId == null && sp.title == snap.title && sp.intentionId == snap.intentionId;
}

List<Span> _sorted(Iterable<Span> spans) => [...spans]
  ..sort((a, b) {
    final c = a.start.compareTo(b.start);
    return c != 0 ? c : a.id.compareTo(b.id);
  });

int _at(List<Span> spans, String id) {
  final i = spans.indexWhere((s) => s.id == id);
  if (i < 0) throw const ThreadError('That span is no longer on the thread.');
  return i;
}

Span? _get(List<Span> spans, int i) => i >= 0 && i < spans.length ? spans[i] : null;

/// Two spans share a boundary (one was switched to the other).
bool touching(Span? a, Span? b) => a != null && b != null && a.end != null && a.end == b.start;

/// Throws unless the spans form a valid thread: ordered, no overlaps, every closed span has length, only the last open.
void assertThread(List<Span> spans) {
  for (var i = 0; i < spans.length; i++) {
    final s = spans[i];
    if (s.end != null && !(s.end! > s.start)) throw ThreadError('“${s.title}” would have no length.');
    if (i < spans.length - 1) {
      if (s.end == null) throw const ThreadError('Only the last span can still be open.');
      if (s.end! > spans[i + 1].start) throw const ThreadError('That would make two spans overlap.');
    }
  }
}

bool isValid(List<Span> spans) {
  try {
    assertThread(spans);
    return true;
  } on ThreadError {
    return false;
  }
}

List<Span> _done(Iterable<Span> spans) {
  final out = _sorted(spans);
  assertThread(out);
  return List.unmodifiable(out);
}

/// Begin [snap] at [start] and keep it open: the core ritual, one tap. Whatever was being done ends at that instant.
/// If [start] is earlier than the current span began ("it began 30 minutes ago"), the thread from [start] onwards is
/// repainted. If the thread was stopped, it simply begins again. Switching to what is already being done changes
/// nothing (the same list is returned).
List<Span> switchTo(List<Span> spans, Snap snap, int start, String id, int now) {
  if (start > now) throw const ThreadError('The thread cannot begin in the future.');
  final last = spans.isEmpty ? null : spans.last;
  if (last != null && last.isOpen && sameThing(last, snap) && start >= last.start) return spans;
  final keep = <Span>[];
  for (final s in spans) {
    if (s.start >= start) continue;
    keep.add(s.end == null || s.end! > start ? s.copyWith(end: start) : s);
  }
  return _done([...keep, Span.of(id, start, null, snap)]);
}

/// Stop: what is being done ends now, and nothing begins.
List<Span> stop(List<Span> spans, int when) {
  final last = spans.isEmpty ? null : spans.last;
  if (last == null || !last.isOpen) throw const ThreadError('Nothing is running.');
  if (when <= last.start) return _done(spans.sublist(0, spans.length - 1)); // stopped the instant it began: it never was
  return _done([...spans.sublist(0, spans.length - 1), last.copyWith(end: when)]);
}

/// Paint a closed block [from, to) onto the thread ("from 2 to 3:15 I was in a meeting"): into untracked time, or
/// over spans, which are trimmed, split or removed around it. Nothing else moves.
List<Span> paint(List<Span> spans, Snap snap, int from, int to, String Function() idGen, int now) {
  if (!(to > from)) throw const ThreadError('The block needs an end after its start.');
  if (to > now) throw const ThreadError('A block that is not over yet: begin it on the thread instead.');
  final out = <Span>[];
  for (final s in spans) {
    final end = s.end ?? double.maxFinite.toInt();
    if (end <= from || s.start >= to) {
      out.add(s);
      continue;
    }
    final left = s.start < from;
    if (left) out.add(s.copyWith(end: from));
    if (end > to) out.add(s.copyWith(id: left ? idGen() : s.id, start: to));
  }
  out.add(Span.of(idGen(), from, to, snap));
  return _done(out);
}

/// Move the shared boundary between a span and the next one it touches: both move together.
List<Span> moveBoundary(List<Span> spans, String leftId, int to, int now) {
  final i = _at(spans, leftId);
  final left = spans[i];
  final right = _get(spans, i + 1);
  if (!touching(left, right)) throw const ThreadError('These spans do not share a boundary.');
  if (!(to > left.start)) throw ThreadError('The boundary must stay after “${left.title}” begins.');
  if (!(to < (right!.end ?? now))) {
    throw ThreadError(right.end == null ? 'The boundary must stay before now.' : 'The boundary must stay before “${right.title}” ends.');
  }
  final out = [...spans];
  out[i] = left.copyWith(end: to);
  out[i + 1] = right.copyWith(start: to);
  return _done(out);
}

/// Move a span's start. When it touches the previous span their shared boundary moves; after a gap it moves alone.
List<Span> moveStart(List<Span> spans, String id, int to, int now) {
  final i = _at(spans, id);
  final s = spans[i];
  final prev = _get(spans, i - 1);
  if (touching(prev, s)) return moveBoundary(spans, prev!.id, to, now);
  if (prev != null && to < prev.end!) throw ThreadError('It cannot begin before “${prev.title}” ends.');
  if (!(to < (s.end ?? now))) throw const ThreadError('A span must begin before it ends.');
  final out = [...spans];
  out[i] = s.copyWith(start: to);
  return _done(out);
}

/// Move a span's end: a touching next span moves with it; before a gap it moves alone.
List<Span> moveEnd(List<Span> spans, String id, int to, int now) {
  final i = _at(spans, id);
  final s = spans[i];
  if (s.end == null) throw const ThreadError('This is what you are doing now: stop or switch to end it.');
  final next = _get(spans, i + 1);
  if (touching(s, next)) return moveBoundary(spans, id, to, now);
  if (!(to > s.start)) throw const ThreadError('A span must end after it begins.');
  if (to > (next != null ? next.start : now)) {
    throw ThreadError(next != null ? 'It cannot end after “${next.title}” begins.' : 'It cannot end in the future.');
  }
  final out = [...spans];
  out[i] = s.copyWith(end: to);
  return _done(out);
}

/// Split a span at an instant; the second part keeps the snapshot or takes [snap]. An open span stays open.
List<Span> split(List<Span> spans, String id, int when, String newId, int now, [Snap? snap]) {
  final i = _at(spans, id);
  final s = spans[i];
  if (!(when > s.start && when < (s.end ?? now))) throw const ThreadError('Split inside the span, between its start and its end.');
  final second = s.copyWith(id: newId, start: when);
  final right = snap != null ? second.withSnap(snap, keepNotes: false) : second;
  final out = [...spans]..replaceRange(i, i + 1, [s.copyWith(end: when), right]);
  return _done(out);
}

/// Change what a span was (relabel), keeping its times.
List<Span> relabel(List<Span> spans, String id, Snap snap) {
  final i = _at(spans, id);
  final out = [...spans];
  out[i] = spans[i].withSnap(snap);
  return List.unmodifiable(out);
}

/// Notes and the three multipliers of ChU 1.1.10.
List<Span> annotate(List<Span> spans, String id, {String? notes, bool? vidya, bool? shraddha, bool? upanishad}) {
  final i = _at(spans, id);
  final out = [...spans];
  final n = notes?.trim();
  out[i] = spans[i].copyWith(notes: notes == null ? spans[i].notes : (n!.isEmpty ? null : n), vidya: vidya, shraddha: shraddha, upanishad: upanishad);
  return List.unmodifiable(out);
}

/// Remove a span. By default its time becomes untracked. With [merge], the previous span it touches grows over that
/// time instead (and if the removed one was open, the previous one is now what is being done).
List<Span> remove(List<Span> spans, String id, {bool merge = false}) {
  final i = _at(spans, id);
  final s = spans[i];
  final out = [...spans];
  if (merge) {
    if (!touching(_get(spans, i - 1), s)) throw const ThreadError('There is no span just before it to take its time.');
    out[i - 1] = out[i - 1].copyWith(end: s.end);
  }
  out.removeAt(i);
  return _done(out);
}

/// Make any set of spans a valid thread again, deterministically (after two writers or two devices): order by start,
/// end any span that runs into the next where the next begins, close every open span that is not the last, and drop
/// spans left with no length. Gaps are kept as they are.
List<Span> repair(Iterable<Span> spans) {
  final s = _sorted(spans);
  final out = <Span>[];
  for (var i = 0; i < s.length; i++) {
    final next = _get(s, i + 1);
    final own = s[i].end;
    final end = next != null && (own == null || own > next.start) ? next.start : own;
    if (end != null && end <= s[i].start) continue;
    out.add(end == own ? s[i] : s[i].copyWith(end: end));
  }
  return List.unmodifiable(out);
}

/// An untracked stretch between spans.
class Gap {
  const Gap(this.from, this.to);
  final int from;
  final int to;
  @override
  bool operator ==(Object other) => other is Gap && other.from == from && other.to == to;
  @override
  int get hashCode => Object.hash(from, to);
  @override
  String toString() => 'Gap($from, $to)';
}

/// Untracked stretches inside [lo, hi): when the thread was stopped.
List<Gap> gaps(List<Span> spans, int lo, int hi) {
  final out = <Gap>[];
  for (var i = 0; i < spans.length - 1; i++) {
    final a = spans[i].end!;
    final b = spans[i + 1].start;
    final from = a > lo ? a : lo;
    final to = b < hi ? b : hi;
    if (b > a && to > from) out.add(Gap(from, to));
  }
  if (spans.isNotEmpty && spans.last.end != null) {
    final e = spans.last.end!;
    final from = e > lo ? e : lo;
    if (hi > from) out.add(Gap(from, hi));
  }
  return out;
}

/// The most recently used distinct things, newest first (for the switcher, notifications and shortcuts).
List<Snap> recentSnaps(List<Span> spans, {int limit = 6, Span? except}) {
  final out = <Snap>[];
  for (var i = spans.length - 1; i >= 0 && out.length < limit; i--) {
    final s = spans[i];
    if (except != null && sameThing(except, s.snap)) continue;
    if (out.any((x) => sameThing(s, x))) continue;
    out.add(s.snap);
  }
  return out;
}
