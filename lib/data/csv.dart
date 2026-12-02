// The thread as CSV (one row per span), for spreadsheets. Same columns as the PWA's export.
import 'package:intl/intl.dart';

import '../domain/models.dart';

String _cell(Object? v) {
  final s = v?.toString() ?? '';
  return RegExp(r'[",\r\n]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
}

final _local = DateFormat('yyyy-MM-dd HH:mm:ss');

String threadCsv(List<Span> spans, int now) {
  const head = [
    'id', 'start_local', 'end_local', 'start_utc', 'end_utc', 'minutes', 'title', 'sheath', 'quality', 'focus', //
    'rest', 'vow_id', 'activity_id', 'intention_id', 'target_minutes', 'notes', 'active',
  ];
  String local(int ms) => _local.format(DateTime.fromMillisecondsSinceEpoch(ms));
  String utc(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();
  final rows = spans.map((s) {
    final end = s.end ?? now;
    final minutes = ((end - s.start) / 600).round() / 100;
    return [
      s.id, local(s.start), s.end == null ? '' : local(s.end!), utc(s.start), s.end == null ? '' : utc(s.end!), //
      minutes < 0 ? 0 : minutes, s.title, s.kosha.en, s.quality.name, s.focus, s.rest ? 1 : 0, s.vowId, s.activityId,
      s.intentionId, s.target, s.notes, s.isOpen ? 1 : 0,
    ];
  });
  return '${[head, ...rows].map((r) => r.map(_cell).join(',')).join('\r\n')}\r\n';
}
