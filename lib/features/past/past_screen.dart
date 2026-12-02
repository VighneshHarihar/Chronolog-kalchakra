// Where the time went (MaiU 6.15): day, week, month, year. Tracked and untracked, the three qualities, each sheath,
// each focus, sleep, and every activity against its measure.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/ledger.dart';
import '../../domain/models.dart';
import '../../state/providers.dart';
import '../common/widgets.dart';

class PastScreen extends ConsumerStatefulWidget {
  const PastScreen({super.key});
  @override
  ConsumerState<PastScreen> createState() => _PastScreenState();
}

class _PastScreenState extends ConsumerState<PastScreen> {
  Period _p = Period.week;
  int _offset = 0;

  String _label(int lo, int hi) {
    final a = DateTime.fromMillisecondsSinceEpoch(lo);
    final b = DateTime.fromMillisecondsSinceEpoch(hi - 1);
    return switch (_p) {
      Period.day => dayLabel(lo),
      Period.week => '${DateFormat.MMMd().format(a)} – ${DateFormat.MMMd().format(b)}',
      Period.month => DateFormat.yMMMM().format(a),
      Period.year => '${a.year}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(threadProvider).value ?? ThreadState.empty;
    final now = DateTime.now().millisecondsSinceEpoch;
    final (lo, hi) = periodRange(_p, now, _offset);
    final l = ledger(s, lo, hi, now);
    final k = context.k;
    return Scaffold(
      appBar: AppBar(title: const Text('Where the time went')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          SegmentedButton<Period>(
            segments: const [
              ButtonSegment(value: Period.day, label: Text('Day')),
              ButtonSegment(value: Period.week, label: Text('Week')),
              ButtonSegment(value: Period.month, label: Text('Month')),
              ButtonSegment(value: Period.year, label: Text('Year')),
            ],
            selected: {_p},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() {
              _p = v.first;
              _offset = 0;
            }),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(tooltip: 'Earlier', onPressed: () => setState(() => _offset--), icon: const Icon(Icons.chevron_left)),
              Expanded(
                child: Text(_label(lo, hi), textAlign: TextAlign.center, style: context.tt.titleMedium),
              ),
              IconButton(tooltip: 'Later', onPressed: _offset < 0 ? () => setState(() => _offset++) : null, icon: const Icon(Icons.chevron_right)),
            ],
          ),
          if (l.total < 1)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text('Nothing on the thread in this period.', textAlign: TextAlign.center, style: context.tt.bodyLarge),
            )
          else ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 22,
                      runSpacing: 10,
                      children: [
                        _Big('On the thread', dur(l.total)),
                        if (l.untracked >= 1) _Big('Untracked', dur(l.untracked)),
                        if (l.dhira != null) _Big('Dhīra', '${(l.dhira! * 100).round()}%', hint: 'good ÷ (good + pleasant)'),
                        if (l.sleepMean != null) _Big('Sleep / night', dur(l.sleepMean!), hint: '${l.sleepNights} night${l.sleepNights == 1 ? '' : 's'}'),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _Stacked(parts: [for (final q in TimeQuality.values) (q.en, l.quality[q]!, k.quality(q))], total: l.total),
                  ],
                ),
              ),
            ),
            const SectionTitle('By sheath'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    for (final ko in Kosha.values)
                      if (l.sheathTotal(ko) > 0)
                        _BarRow(
                          lead: KoshaDot(ko),
                          title: '${ko.en} · ${ko.iast}',
                          value: l.sheathTotal(ko),
                          max: Kosha.values.map(l.sheathTotal).reduce((a, b) => a > b ? a : b),
                          color: k.kosha[ko]!,
                          trailing: dur(l.sheathTotal(ko)),
                        ),
                  ],
                ),
              ),
            ),
            if (l.focus.keys.any((f) => f.isNotEmpty)) ...[
              const SectionTitle('By focus'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      for (final e in (l.focus.entries.toList()..sort((a, b) => b.value.compareTo(a.value))))
                        _BarRow(
                          lead: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(color: Color(s.focus(e.key)?.color ?? 0xFF8A9099), borderRadius: BorderRadius.circular(2)),
                          ),
                          title: s.focus(e.key)?.title ?? (e.key.isEmpty ? 'No focus' : 'Removed focus'),
                          value: e.value,
                          max: l.focus.values.reduce((a, b) => a > b ? a : b),
                          color: Color(s.focus(e.key)?.color ?? 0xFF8A9099),
                          trailing: dur(e.value),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            const SectionTitle('Activities'),
            Card(
              child: Column(
                children: [
                  for (final r in l.rows)
                    ListTile(
                      leading: KoshaDot(r.kosha, size: 12),
                      title: Text(r.title),
                      subtitle: Text(
                        [
                          r.quality.en,
                          '${r.spans} span${r.spans == 1 ? '' : 's'}',
                          if (r.target > 0 && r.spans > 0) 'avg ${dur(r.minutes / r.spans)} vs ${dur(r.target)}',
                        ].join(' · '),
                      ),
                      trailing: Text(dur(r.minutes), style: context.tt.titleSmall),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Big extends StatelessWidget {
  const _Big(this.label, this.value, {this.hint});
  final String label;
  final String value;
  final String? hint;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
      Text(value, style: context.tt.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
      if (hint != null) Text(hint!, style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
    ],
  );
}

class _Stacked extends StatelessWidget {
  const _Stacked({required this.parts, required this.total});
  final List<(String, double, Color)> parts;
  final double total;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          height: 14,
          child: Row(
            children: [
              for (final (_, v, c) in parts)
                if (v > 0)
                  Expanded(
                    flex: (v * 10).round().clamp(1, 1 << 30),
                    child: Container(color: c),
                  ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 14,
        runSpacing: 4,
        children: [
          for (final (n, v, c) in parts)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
                ),
                const SizedBox(width: 6),
                Text('$n ${dur(v)} (${total > 0 ? (v / total * 100).round() : 0}%)', style: context.tt.bodySmall),
              ],
            ),
        ],
      ),
    ],
  );
}

class _BarRow extends StatelessWidget {
  const _BarRow({required this.lead, required this.title, required this.value, required this.max, required this.color, required this.trailing});
  final Widget lead;
  final String title;
  final double value;
  final double max;
  final Color color;
  final String trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            lead,
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: context.tt.bodyMedium)),
            Text(trailing, style: context.tt.labelLarge),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(value: max > 0 ? value / max : 0, minHeight: 6, color: color, backgroundColor: color.withValues(alpha: 0.12)),
        ),
      ],
    ),
  );
}
