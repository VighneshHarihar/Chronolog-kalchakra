// What the notifications should be, as plain data: a pure function of the thread, the settings and the clock. The
// platform service (services/notifications.dart) only renders this plan, so the rules are unit-tested here.
import 'command.dart';
import 'models.dart';
import 'thread.dart';

enum NoticeKind {
  /// Android: the ongoing "Now" notification with a live chronometer.
  now(1000),

  /// The running activity has reached its measure.
  measure(1001),

  /// The thread has been stopped for a while.
  idle(1002);

  const NoticeKind(this.id);
  final int id;
}

class NoticeAction {
  const NoticeAction(this.command, this.title, {this.destructive = false});
  final Command command;
  final String title;
  final bool destructive;
  bool get foreground => command.needsUi;
}

class Notice {
  const Notice({required this.kind, required this.title, required this.body, required this.actions, this.at, this.since, this.payload = 'open:now'});
  final NoticeKind kind;
  final String title;
  final String body;

  /// When to deliver it (ms); null = show now.
  final int? at;

  /// Chronometer base (ms) for the ongoing notification.
  final int? since;
  final List<NoticeAction> actions;

  /// The command a plain tap runs.
  final String payload;
}

/// Where a pushed-back measure alert is remembered (meta key) and how it is written: `spanId:ms`.
const extendKey = 'measure.extend';
String encodeExtend(String spanId, int at) => '$spanId:$at';
int? extendedAt(String? meta, Span active) {
  if (meta == null) return null;
  final i = meta.lastIndexOf(':');
  if (i < 0 || meta.substring(0, i) != active.id) return null;
  return int.tryParse(meta.substring(i + 1));
}

/// When the measure alert for [active] fires, or null when it has none.
int? measureAt(Span active, String? extendMeta) {
  final t = active.target;
  if (t == null || t <= 0) return null;
  return extendedAt(extendMeta, active) ?? active.start + t * 60000;
}

String fmtMinutes(num minutes) {
  final m = minutes.round();
  if (m < 60) return '$m min';
  final h = m ~/ 60;
  final r = m % 60;
  return r == 0 ? '$h h' : '$h h $r min';
}

String _short(String title) => title.length <= 22 ? title : '${title.substring(0, 21)}…';

/// The plan. [android] selects per-notification action titles (Android) or the fixed, generic ones iOS categories
/// require. Notification titles say what is running; actions say what tapping does.
List<Notice> planNotices({
  required ThreadState state,
  required bool measureAlerts,
  required bool ongoing,
  required int idleMinutes,
  required String? extendMeta,
  required int now,
  required bool android,
}) {
  final out = <Notice>[];
  final active = state.active;
  final spans = state.spans;
  if (active != null) {
    final recent = recentSnaps(spans, except: active, limit: 2).where((s) => s.activityId != null).toList();
    final at = measureAt(active, extendMeta);
    if (android && ongoing) {
      out.add(
        Notice(
          kind: NoticeKind.now,
          title: active.title,
          body: [active.kosha.en, if (active.focus != null) active.focus!, if (at != null) 'measure ${fmtMinutes(active.target!)}'].join(' · '),
          since: active.start,
          payload: 'open:switch',
          actions: [
            for (final r in recent) NoticeAction(StartActivity(r.activityId!), '→ ${_short(r.title)}'),
            const NoticeAction(StopThread(), 'Stop', destructive: true),
          ],
        ),
      );
    }
    if (measureAlerts && at != null && at > now) {
      final extended = extendedAt(extendMeta, active) != null;
      out.add(
        Notice(
          kind: NoticeKind.measure,
          title: extended ? '${active.title}: still going' : '${active.title}: measure reached',
          body: extended
              ? 'Past its ${fmtMinutes(active.target!)} measure. Keep going, switch, or stop.'
              : '${fmtMinutes(active.target!)} on the thread. Keep going, switch, or stop.',
          at: at,
          payload: 'open:switch',
          actions: [
            const NoticeAction(ExtendMeasure(10), '+10 min'),
            if (android && recent.isNotEmpty)
              NoticeAction(StartActivity(recent.first.activityId!), '→ ${_short(recent.first.title)}')
            else if (!android)
              const NoticeAction(StartPrevious(), 'Back to previous'),
            if (!android) const NoticeAction(OpenApp(switcher: true), 'Switch…'),
            const NoticeAction(StopThread(), 'Stop', destructive: true),
          ],
        ),
      );
    }
  } else if (idleMinutes > 0 && spans.isNotEmpty) {
    final last = spans.last;
    final at = last.end! + idleMinutes * 60000;
    if (at > now) {
      final title = _short(last.title);
      out.add(
        Notice(
          kind: NoticeKind.idle,
          title: 'The thread is stopped',
          body: 'Nothing has been on it for ${fmtMinutes(idleMinutes)}. What are you doing now?',
          at: at,
          payload: 'open:switch',
          actions: [NoticeAction(const StartPrevious(), android ? 'Resume $title' : 'Resume previous'), const NoticeAction(OpenApp(switcher: true), 'Switch…')],
        ),
      );
    }
  }
  return out;
}
