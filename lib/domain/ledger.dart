// Where the time went (MaiU 6.15): totals over a window, split at local midnight, never past now.
// Port of the ledger in the PWA's src/lib/engine.ts.
import 'models.dart';

/// Local midnight at the start of the day containing [ms] (DST-safe: built from calendar fields).
int dayStart(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;
}

int nextDayStart(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return DateTime(d.year, d.month, d.day + 1).millisecondsSinceEpoch;
}

/// "YYYY-MM-DD" of the local day containing [ms].
String dayKey(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  String p(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${p(d.month)}-${p(d.day)}';
}

/// A span's piece inside one local day: [from, to).
class Piece {
  const Piece(this.span, this.day, this.from, this.to, {required this.fromBefore, required this.intoAfter});
  final Span span;
  final String day;
  final int from;
  final int to;

  /// The span began on an earlier day / runs on into a later one.
  final bool fromBefore;
  final bool intoAfter;
  int get ms => to - from;
}

/// Every piece of the thread inside [lo, hi), split at local midnight. An open span runs to [now].
List<Piece> pieces(List<Span> spans, int lo, int hi, int now) {
  final out = <Piece>[];
  for (final sp in spans) {
    final end = sp.endOr(now);
    final a = sp.start > lo ? sp.start : lo;
    final b = end < hi ? end : hi;
    if (b < a || (b == a && (sp.end != null || a != sp.start))) continue;
    for (var ds = dayStart(a); ; ds = nextDayStart(ds)) {
      if (ds >= b) break;
      final de = nextDayStart(ds);
      final from = a > ds ? a : ds;
      final to = b < de ? b : de;
      if (to > from || (to == from && sp.isOpen && from == sp.start)) {
        out.add(Piece(sp, dayKey(ds), from, to, fromBefore: sp.start < ds, intoAfter: end > de));
      }
    }
  }
  return out;
}

List<Piece> dayPieces(List<Span> spans, int dayStartMs, int now) => pieces(spans, dayStartMs, nextDayStart(dayStartMs), now);

/// Minutes of rest in the night that ends on the morning of the day starting at [dayStartMs]: rest spans between 6 pm
/// the evening before and 2 pm (ChU 6.8.1).
double sleepMinutes(List<Span> spans, int dayStartMs, int now) {
  final lo = dayStartMs - 6 * 3600000;
  final hi = dayStartMs + 14 * 3600000;
  var m = 0.0;
  for (final p in pieces(spans.where((x) => x.rest).toList(), lo, hi, now)) {
    m += p.ms / 60000;
  }
  return m;
}

class LedgerRow {
  LedgerRow({required this.key, required this.title, required this.kosha, required this.quality, required this.target, this.focusId});
  final String key;
  final String title;
  final Kosha kosha;
  final TimeQuality quality;
  final int target;
  final String? focusId;
  double minutes = 0;
  int spans = 0;
}

class Ledger {
  Ledger({
    required this.lo,
    required this.hi,
    required this.days,
    required this.total,
    required this.quality,
    required this.sheath,
    required this.rows,
    required this.focus,
    required this.untracked,
    required this.sleepMean,
    required this.sleepNights,
  });

  final int lo;
  final int hi;

  /// Days in the window that the thread touched.
  final int days;
  final double total;
  final Map<TimeQuality, double> quality;
  final Map<Kosha, Map<TimeQuality, double>> sheath;
  final List<LedgerRow> rows;

  /// Minutes per focus id ('' = no focus).
  final Map<String, double> focus;

  /// Minutes after the thread began and before now that no span holds (the thread was stopped).
  final double untracked;
  final double? sleepMean;
  final int sleepNights;

  double sheathTotal(Kosha k) => sheath[k]!.values.fold(0, (a, b) => a + b);

  /// Share of the good over the good and the pleasant, by time.
  double? get dhira {
    final sp = quality[TimeQuality.shreyas]! + quality[TimeQuality.preyas]!;
    return sp > 0 ? quality[TimeQuality.shreyas]! / sp : null;
  }
}

Ledger ledger(ThreadState s, int lo, int hi, int now) {
  final quality = {for (final q in TimeQuality.values) q: 0.0};
  final sheath = {
    for (final k in Kosha.values) k: {for (final q in TimeQuality.values) q: 0.0},
  };
  final rows = <String, LedgerRow>{};
  final days = <String>{};
  final focus = <String, double>{};
  var total = 0.0;
  final spans = s.spans;
  for (final p in pieces(spans, lo, hi < now ? hi : now, now)) {
    final m = p.ms / 60000;
    final sp = p.span;
    total += m;
    quality[sp.quality] = quality[sp.quality]! + m;
    sheath[sp.kosha]![sp.quality] = sheath[sp.kosha]![sp.quality]! + m;
    focus[sp.focusId ?? ''] = (focus[sp.focusId ?? ''] ?? 0) + m;
    days.add(p.day);
    final key = sp.vowId != null
        ? 'v:${sp.vowId}'
        : sp.activityId != null
        ? 'k:${sp.activityId}'
        : 't:${sp.title}';
    final a = s.activity(sp.activityId);
    final row = rows.putIfAbsent(
      key,
      () => LedgerRow(key: key, title: a?.title ?? sp.title, kosha: sp.kosha, quality: sp.quality, target: a?.minutes ?? sp.target ?? 0, focusId: sp.focusId),
    );
    row.minutes += m;
    row.spans++;
  }
  var nights = 0;
  var slept = 0.0;
  final last = spans.isEmpty ? null : spans.last;
  final stillAsleep = last != null && last.isOpen && last.rest;
  for (final day in days) {
    final ds = _parseDayStart(day);
    if (stillAsleep && now < ds + 14 * 3600000) continue; // a night counts once it is over
    final m = sleepMinutes(spans, ds, now);
    if (m > 0) {
      nights++;
      slept += m;
    }
  }
  final first = spans.isEmpty ? null : spans.first.start;
  final from = first == null ? null : (lo > first ? lo : first);
  final to = hi < now ? hi : now;
  final untracked = from != null && to > from ? ((to - from) / 60000 - total).clamp(0, double.infinity).toDouble() : 0.0;
  final sorted = rows.values.toList()
    ..sort((a, b) {
      final c = b.minutes.compareTo(a.minutes);
      return c != 0 ? c : a.title.compareTo(b.title);
    });
  return Ledger(
    lo: lo,
    hi: hi,
    days: days.length,
    total: total,
    quality: quality,
    sheath: sheath,
    rows: sorted,
    focus: focus,
    untracked: untracked,
    sleepMean: nights > 0 ? slept / nights : null,
    sleepNights: nights,
  );
}

int _parseDayStart(String day) {
  final p = day.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]).millisecondsSinceEpoch;
}

/// The window a ledger covers.
enum Period { day, week, month, year }

/// [lo, hi) of the period containing [ms], offset by [offset] periods (−1 = the one before).
(int, int) periodRange(Period p, int ms, [int offset = 0]) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  switch (p) {
    case Period.day:
      return (DateTime(d.year, d.month, d.day + offset).millisecondsSinceEpoch, DateTime(d.year, d.month, d.day + offset + 1).millisecondsSinceEpoch);
    case Period.week:
      final monday = d.day - (d.weekday - 1) + 7 * offset;
      return (DateTime(d.year, d.month, monday).millisecondsSinceEpoch, DateTime(d.year, d.month, monday + 7).millisecondsSinceEpoch);
    case Period.month:
      return (DateTime(d.year, d.month + offset).millisecondsSinceEpoch, DateTime(d.year, d.month + offset + 1).millisecondsSinceEpoch);
    case Period.year:
      return (DateTime(d.year + offset).millisecondsSinceEpoch, DateTime(d.year + offset + 1).millisecondsSinceEpoch);
  }
}
