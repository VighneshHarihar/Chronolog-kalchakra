// Now (prāṇa, the hub): what is on the thread, live, with its measure; one tap to switch, stop or resume; today's
// thread as a strip.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/command.dart';
import '../../domain/ledger.dart';
import '../../domain/models.dart';
import '../../domain/thread.dart';
import '../../state/providers.dart';
import '../common/widgets.dart';
import '../switcher/switcher_sheet.dart';

class NowScreen extends ConsumerWidget {
  const NowScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(threadProvider).value ?? ThreadState.empty;
    final active = s.active;
    final recent = recentSnaps(
      s.spans,
      except: active,
      limit: 8,
    ).map((x) => s.activity(x.activityId)).whereType<Activity>().where((a) => !a.archived).take(6).toList();
    final fill = _spread(s.liveActivities.where((a) => !recent.contains(a) && a.id != active?.activityId), 6 - recent.length);

    Future<void> run(Command c) async {
      final err = await ref.read(threadProvider.notifier).run(c);
      if (err != null && context.mounted) toast(context, err);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kālacakra'),
        actions: [IconButton(tooltip: 'Switch', onPressed: () => showSwitcher(context), icon: const Icon(Icons.swap_horiz))],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (active != null)
            _Running(span: active, state: s, onStop: () => run(const StopThread()))
          else
            _Stopped(state: s, onResume: () => run(const StartPrevious())),
          const SectionTitle('Quick switch'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final a in [...recent, ...fill])
                ActionChip(
                  key: ValueKey('quick-${a.id}'),
                  avatar: KoshaDot(a.kosha),
                  label: Text(a.title, overflow: TextOverflow.ellipsis),
                  onPressed: () => run(StartActivity(a.id)),
                ),
              ActionChip(avatar: const Icon(Icons.more_horiz, size: 18), label: const Text('All activities…'), onPressed: () => showSwitcher(context)),
            ],
          ),
          const SectionTitle('Today'),
          Ticking(
            period: const Duration(seconds: 30),
            builder: (context, now) => _DayStrip(state: s, now: now),
          ),
        ],
      ),
    );
  }
}

/// Until there is history, suggest a few activities from every sheath (round robin), not six from the first one.
List<Activity> _spread(Iterable<Activity> pool, int n) {
  if (n <= 0) return const [];
  final by = {for (final k in Kosha.values) k: pool.where((a) => a.kosha == k).toList()};
  final out = <Activity>[];
  for (var round = 0; out.length < n && by.values.any((l) => l.length > round); round++) {
    for (final k in Kosha.values) {
      if (out.length < n && by[k]!.length > round) out.add(by[k]![round]);
    }
  }
  return out;
}

class _Running extends StatelessWidget {
  const _Running({required this.span, required this.state, required this.onStop});
  final Span span;
  final ThreadState state;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final focus = state.focus(span.focusId);
    final color = context.k.kosha[span.kosha]!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Ticking(
          builder: (context, now) {
            final el = span.elapsed(now);
            final target = span.target;
            final frac = target != null && target > 0 ? el.inSeconds / (target * 60) : null;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: context.cs.primary, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 8),
                    Text('NOW · since ${hm(span.start)}', style: context.tt.labelMedium?.copyWith(letterSpacing: 1.1, color: context.cs.primary)),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            span.title,
                            key: const ValueKey('now-title'),
                            style: context.tt.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 6),
                          SnapMeta(kosha: span.kosha, quality: span.quality, focus: span.focus, focusColor: focus?.color),
                          const SizedBox(height: 14),
                          Text(
                            clock(el),
                            style: context.tt.displaySmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()], fontWeight: FontWeight.w300),
                          ),
                        ],
                      ),
                    ),
                    if (frac != null)
                      SizedBox(
                        width: 84,
                        height: 84,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            SizedBox.expand(
                              child: CircularProgressIndicator(
                                value: frac.clamp(0, 1).toDouble(),
                                strokeWidth: 7,
                                strokeCap: StrokeCap.round,
                                color: frac >= 1 ? context.k.pleasant : color,
                                backgroundColor: color.withValues(alpha: 0.15),
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('${(frac * 100).clamp(0, 999).round()}%', style: context.tt.titleMedium),
                                Text('of ${dur(target!)}', style: context.tt.labelSmall),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                if (target != null && target > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    frac! >= 1 ? 'Measure reached at ${hm(span.start + target * 60000)}' : 'Measure complete at ${hm(span.start + target * 60000)}',
                    style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant),
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('switch-button'),
                        onPressed: () => showSwitcher(context),
                        icon: const Icon(Icons.swap_horiz),
                        label: const Text('Switch'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(key: const ValueKey('stop-button'), onPressed: onStop, icon: const Icon(Icons.stop), label: const Text('Stop')),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Stopped extends StatelessWidget {
  const _Stopped({required this.state, required this.onResume});
  final ThreadState state;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final last = state.spans.isEmpty ? null : state.spans.last;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('THE THREAD IS STOPPED', style: context.tt.labelMedium?.copyWith(letterSpacing: 1.1, color: context.cs.onSurfaceVariant)),
            const SizedBox(height: 10),
            if (last == null)
              Text('Nothing on the thread yet. Begin with what you are doing right now; every switch after that is one tap.', style: context.tt.bodyLarge)
            else
              Ticking(
                period: const Duration(seconds: 15),
                builder: (context, now) => Text(
                  'Untracked since ${hm(last.end!)} (${dur((now - last.end!) / 60000)}). The watching bird keeps this time; it counts neither for nor against you.',
                  style: context.tt.bodyLarge,
                ),
              ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('start-button'),
                    onPressed: () => showSwitcher(context),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Start'),
                  ),
                ),
                if (last != null) ...[
                  const SizedBox(width: 10),
                  Flexible(
                    child: OutlinedButton.icon(
                      onPressed: onResume,
                      icon: const Icon(Icons.replay),
                      label: Text('Resume ${last.title}', overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Today as a strip: every piece of the thread coloured by sheath, untracked time hatched-light.
class _DayStrip extends StatelessWidget {
  const _DayStrip({required this.state, required this.now});
  final ThreadState state;
  final int now;

  @override
  Widget build(BuildContext context) {
    final lo = dayStart(now);
    final hi = nextDayStart(now);
    final ps = dayPieces(state.spans, lo, now);
    final l = ledger(state, lo, hi, now);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, c) {
                final w = c.maxWidth;
                double x(int ms) => (ms - lo) / (hi - lo) * w;
                return SizedBox(
                  height: 28,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: context.k.untracked, borderRadius: BorderRadius.circular(6)),
                        ),
                      ),
                      for (final p in ps)
                        Positioned(
                          left: x(p.from),
                          width: (x(p.to) - x(p.from)).clamp(1.5, w),
                          top: 0,
                          bottom: 0,
                          child: Container(color: context.k.kosha[p.span.kosha]!.withValues(alpha: p.span.quality == TimeQuality.preyas ? 0.55 : 0.9)),
                        ),
                      Positioned(
                        left: x(now).clamp(0, w - 2),
                        width: 2,
                        top: -2,
                        bottom: -2,
                        child: Container(color: context.cs.onSurface),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final t in ['0', '6', '12', '18', '24']) Text(t, style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [
                _Stat('Tracked', dur(l.total)),
                _Stat('Good', dur(l.quality[TimeQuality.shreyas]!), color: context.k.good),
                _Stat('Pleasant', dur(l.quality[TimeQuality.preyas]!), color: context.k.pleasant),
                if (l.untracked >= 1) _Stat('Untracked', dur(l.untracked)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, {this.color});
  final String label;
  final String value;
  final Color? color;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
      Text(
        value,
        style: context.tt.titleMedium?.copyWith(color: color, fontWeight: FontWeight.w600),
      ),
    ],
  );
}
