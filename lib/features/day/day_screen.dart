// A day of the thread, as a timeline. Untracked stretches show as dashed rows you can fill in. Tap a span to mend it:
// move its start or end (touching neighbours move together), split it, relabel it, annotate it, or remove it.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/ids.dart';
import '../../core/theme.dart';
import '../../domain/ledger.dart';
import '../../domain/models.dart';
import '../../domain/thread.dart' as th;
import '../../state/providers.dart';
import '../common/widgets.dart';
import '../switcher/switcher_sheet.dart';

class DayScreen extends ConsumerStatefulWidget {
  const DayScreen({super.key});
  @override
  ConsumerState<DayScreen> createState() => _DayScreenState();
}

class _DayScreenState extends ConsumerState<DayScreen> {
  int _offset = 0;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(threadProvider).value ?? ThreadState.empty;
    return Ticking(
      period: const Duration(seconds: 30),
      builder: (context, now) {
        final (lo, hi) = periodRange(Period.day, now, _offset);
        final ps = dayPieces(s.spans, lo, now);
        final gaps = th.gaps(s.spans, lo, hi < now ? hi : now).where((g) => g.to - g.from >= 60000).toList();
        // Before the thread's first span, there is nothing to fill: only gaps after it began.
        final firstStart = s.spans.isEmpty ? null : s.spans.first.start;
        final shownGaps = firstStart == null ? <th.Gap>[] : gaps.where((g) => g.from >= firstStart).toList();
        final rows = <(int, Widget)>[for (final p in ps) (p.from, _SpanRow(piece: p, state: s, now: now)), for (final g in shownGaps) (g.from, _GapRow(gap: g))]
          ..sort((a, b) => b.$1.compareTo(a.$1));
        final l = ledger(s, lo, hi, now);
        return Scaffold(
          appBar: AppBar(
            title: Text(dayLabel(lo)),
            actions: [
              IconButton(tooltip: 'Previous day', onPressed: () => setState(() => _offset--), icon: const Icon(Icons.chevron_left)),
              IconButton(tooltip: 'Next day', onPressed: _offset < 0 ? () => setState(() => _offset++) : null, icon: const Icon(Icons.chevron_right)),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _addBlock(context, lo, now),
            icon: const Icon(Icons.edit_calendar),
            label: const Text('Add a block'),
          ),
          body: rows.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text('Nothing on the thread this day.', style: context.tt.bodyLarge, textAlign: TextAlign.center),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        '${dur(l.total)} on the thread · ${dur(l.quality[TimeQuality.shreyas]!)} good · ${dur(l.quality[TimeQuality.preyas]!)} pleasant'
                        '${l.untracked >= 1 ? ' · ${dur(l.untracked)} untracked' : ''}',
                        style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant),
                      ),
                    ),
                    for (final r in rows) r.$2,
                  ],
                ),
        );
      },
    );
  }

  /// "I forgot: from 2 to 3:15 I was in a meeting": paint a closed block onto the day.
  Future<void> _addBlock(BuildContext context, int dayLo, int now) async {
    final base = _offset == 0 ? now - 3600000 : dayLo + 12 * 3600000;
    final a = await showSwitcher(context, pick: true, title: 'What was it?');
    if (a == null || !context.mounted) return;
    final from = await pickTime(context, base, help: 'It began at');
    if (from == null || !context.mounted) return;
    final to = await pickTime(context, from + 30 * 60000, help: 'It ended at');
    if (to == null || !context.mounted) return;
    final focuses = ref.read(threadProvider).value?.focuses ?? const [];
    final err = await ref
        .read(threadProvider.notifier)
        .edit((s) => th.paint(s, Snap.ofActivity(a, focuses), from, to, newId, DateTime.now().millisecondsSinceEpoch));
    if (err != null && context.mounted) toast(context, err);
  }
}

class _SpanRow extends StatelessWidget {
  const _SpanRow({required this.piece, required this.state, required this.now});
  final Piece piece;
  final ThreadState state;
  final int now;

  @override
  Widget build(BuildContext context) {
    final sp = piece.span;
    final color = context.k.kosha[sp.kosha]!;
    final mins = piece.ms / 60000;
    final f = state.focus(sp.focusId);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showModalBottomSheet<void>(
            useRootNavigator: true,
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            builder: (_) => SpanEditor(spanId: sp.id),
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 5, color: color.withValues(alpha: sp.quality == TimeQuality.preyas ? 0.55 : 1)),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              '${piece.fromBefore ? '… ' : ''}${hm(piece.from)} – ${sp.isOpen ? 'now' : hm(piece.to)}${piece.intoAfter ? ' …' : ''}',
                              style: context.tt.labelMedium?.copyWith(color: context.cs.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()]),
                            ),
                            const Spacer(),
                            Text(dur(mins), style: context.tt.labelLarge),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(sp.title, style: context.tt.titleMedium),
                        const SizedBox(height: 4),
                        SnapMeta(
                          kosha: sp.kosha,
                          quality: sp.quality,
                          focus: sp.focus,
                          focusColor: f?.color,
                          extra: sp.target != null && sp.target! > 0 ? '${(mins / sp.target! * 100).round()}% of ${dur(sp.target!)}' : null,
                        ),
                        if (sp.notes != null) ...[
                          const SizedBox(height: 4),
                          Text(sp.notes!, style: context.tt.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GapRow extends ConsumerWidget {
  const _GapRow({required this.gap});
  final th.Gap gap;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          side: BorderSide(color: context.cs.outlineVariant, style: BorderStyle.solid),
          alignment: Alignment.centerLeft,
        ),
        onPressed: () async {
          final a = await showSwitcher(context, pick: true, title: 'Fill in ${hm(gap.from)} – ${hm(gap.to)}');
          if (a == null || !context.mounted) return;
          final focuses = ref.read(threadProvider).value?.focuses ?? const [];
          final err = await ref
              .read(threadProvider.notifier)
              .edit((s) => th.paint(s, Snap.ofActivity(a, focuses), gap.from, gap.to, newId, DateTime.now().millisecondsSinceEpoch));
          if (err != null && context.mounted) toast(context, err);
        },
        child: Row(
          children: [
            Text('${hm(gap.from)} – ${hm(gap.to)}', style: context.tt.labelMedium?.copyWith(color: context.cs.onSurfaceVariant)),
            const SizedBox(width: 10),
            Expanded(
              child: Text('Untracked · ${dur((gap.to - gap.from) / 60000)}', style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
            ),
            const Text('Fill in'),
          ],
        ),
      ),
    );
  }
}

/// Mend one span (TU 1.11: speak the truth, also about yesterday).
class SpanEditor extends ConsumerStatefulWidget {
  const SpanEditor({super.key, required this.spanId});
  final String spanId;
  @override
  ConsumerState<SpanEditor> createState() => _SpanEditorState();
}

class _SpanEditorState extends ConsumerState<SpanEditor> {
  late final TextEditingController _notes;

  @override
  void initState() {
    super.initState();
    final sp = _find(ref.read(threadProvider).value);
    _notes = TextEditingController(text: sp?.notes ?? '');
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Span? _find(ThreadState? s) {
    for (final x in s?.spans ?? const <Span>[]) {
      if (x.id == widget.spanId) return x;
    }
    return null;
  }

  Future<void> _edit(List<Span> Function(List<Span>) op, {bool close = false}) async {
    final err = await ref.read(threadProvider.notifier).edit(op);
    if (!mounted) return;
    if (err != null) return toast(context, err);
    if (close) Navigator.pop(context);
  }

  int get _now => DateTime.now().millisecondsSinceEpoch;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(threadProvider).value;
    final sp = _find(s);
    if (s == null || sp == null) return const SizedBox(height: 120, child: Center(child: Text('This span is no longer on the thread.')));
    final i = s.spans.indexOf(sp);
    final prevTouches = i > 0 && th.touching(s.spans[i - 1], sp);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(sp.title, style: context.tt.titleLarge),
            const SizedBox(height: 4),
            SnapMeta(kosha: sp.kosha, quality: sp.quality, focus: sp.focus, focusColor: s.focus(sp.focusId)?.color),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _TimeButton(
                    label: 'Began',
                    value: '${dayLabel(sp.start)} ${hm(sp.start)}',
                    onTap: () async {
                      final t = await pickTime(context, sp.start, help: prevTouches ? 'Began at (the span before moves with it)' : 'Began at');
                      if (t != null) await _edit((x) => th.moveStart(x, sp.id, t, _now));
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _TimeButton(
                    label: 'Ended',
                    value: sp.isOpen ? 'Still going' : hm(sp.end!),
                    onTap: sp.isOpen
                        ? null
                        : () async {
                            final t = await pickTime(context, sp.end!, help: 'Ended at');
                            if (t != null) await _edit((x) => th.moveEnd(x, sp.id, t, _now));
                          },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.label_outline, size: 18),
                  label: const Text('It was something else'),
                  onPressed: () async {
                    final a = await showSwitcher(context, pick: true, title: 'What was it?');
                    if (a != null) await _edit((x) => th.relabel(x, sp.id, Snap.ofActivity(a, s.focuses)));
                  },
                ),
                ActionChip(
                  avatar: const Icon(Icons.content_cut, size: 18),
                  label: const Text('Split'),
                  onPressed: () async {
                    final mid = sp.start + (sp.endOr(_now) - sp.start) ~/ 2;
                    final t = await pickTime(context, mid, help: 'Split at');
                    if (t == null || !context.mounted) return;
                    final a = await showSwitcher(context, pick: true, title: 'From ${hm(t)} it was…');
                    await _edit((x) => th.split(x, sp.id, t, newId(), _now, a == null ? null : Snap.ofActivity(a, s.focuses)));
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _notes,
              minLines: 1,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder()),
              onEditingComplete: () => _edit((x) => th.annotate(x, sp.id, notes: _notes.text)),
              onTapOutside: (_) {
                if ((_notes.text.trim()) != (sp.notes ?? '')) _edit((x) => th.annotate(x, sp.id, notes: _notes.text));
                FocusManager.instance.primaryFocus?.unfocus();
              },
            ),
            const SectionTitle('Done with (ChU 1.1.10)'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Knowledge (vidyā)'),
              subtitle: const Text('I knew why I was doing it'),
              value: sp.vidya,
              onChanged: (v) => _edit((x) => th.annotate(x, sp.id, vidya: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Faith (śraddhā)'),
              subtitle: const Text('I believed in it'),
              value: sp.shraddha,
              onChanged: (v) => _edit((x) => th.annotate(x, sp.id, shraddha: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Attention (upaniṣad)'),
              subtitle: const Text('I was fully present'),
              value: sp.upanishad,
              onChanged: (v) => _edit((x) => th.annotate(x, sp.id, upanishad: v)),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: context.cs.error),
                  onPressed: () => _edit((x) => th.remove(x, sp.id), close: true),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Remove (leave untracked)'),
                ),
                if (prevTouches)
                  OutlinedButton.icon(
                    onPressed: () => _edit((x) => th.remove(x, sp.id, merge: true), close: true),
                    icon: const Icon(Icons.merge),
                    label: Text('Give its time to “${s.spans[i - 1].title}”', overflow: TextOverflow.ellipsis),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TimeButton extends StatelessWidget {
  const _TimeButton({required this.label, required this.value, this.onTap});
  final String label;
  final String value;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.all(12),
      alignment: Alignment.centerLeft,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: context.tt.labelSmall),
        Text(value, style: context.tt.titleSmall),
      ],
    ),
  );
}
