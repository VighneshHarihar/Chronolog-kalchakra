// The switcher: the core ritual, one tap. Search or pick an activity (recent first, then by sheath or by focus), say
// when it began ("10 min ago" repaints the thread from then), or type something new.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../domain/command.dart';
import '../../domain/models.dart';
import '../../domain/thread.dart';
import '../../state/providers.dart';
import '../common/widgets.dart';

/// Shows the switcher. With [pick], it returns the chosen activity instead of starting it (used by the span editor).
Future<Activity?> showSwitcher(BuildContext context, {bool pick = false, String? title}) => showModalBottomSheet<Activity>(
  useRootNavigator: true,
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => SwitcherSheet(pick: pick, title: title),
);

class SwitcherSheet extends ConsumerStatefulWidget {
  const SwitcherSheet({super.key, this.pick = false, this.title});
  final bool pick;
  final String? title;
  @override
  ConsumerState<SwitcherSheet> createState() => _SwitcherSheetState();
}

class _SwitcherSheetState extends ConsumerState<SwitcherSheet> {
  final _q = TextEditingController();
  int _ago = 0;
  bool _byFocus = false;
  static const _agoChoices = [0, 5, 10, 15, 30, 60];

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _choose(Activity a, ThreadState s) async {
    if (widget.pick) {
      Navigator.pop(context, a);
      return;
    }
    final err = await ref.read(threadProvider.notifier).start(Snap.ofActivity(a, s.focuses), minutesAgo: _ago);
    if (!mounted) return;
    if (err != null) return toast(context, err);
    Navigator.pop(context, a);
  }

  Future<void> _new(String title) async {
    if (widget.pick) {
      final a = await ref.read(threadProvider.notifier).newActivity(title: title, kosha: Kosha.prana, quality: TimeQuality.sustain);
      if (mounted) Navigator.pop(context, a);
      return;
    }
    final err = await ref.read(threadProvider.notifier).startTitle(title, minutesAgo: _ago);
    if (!mounted) return;
    if (err != null) return toast(context, err);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(threadProvider).value ?? ThreadState.empty;
    final q = _q.text.trim().toLowerCase();
    final live = s.liveActivities;
    final active = s.active;
    final matches = q.isEmpty ? live : live.where((a) => a.title.toLowerCase().contains(q)).toList();
    final exact = live.any((a) => a.title.toLowerCase() == q);
    final recentIds = recentSnaps(s.spans, limit: 6).map((x) => x.activityId).whereType<String>().toList();
    final recent = [for (final id in recentIds) ?s.activity(id)].where((a) => !a.archived).toList();

    Widget tile(Activity a) {
      final f = s.focus(a.focusId);
      final running = active?.activityId == a.id && active?.vowId == null;
      return ListTile(
        key: ValueKey('act-${a.id}'),
        leading: KoshaDot(a.kosha, size: 12),
        title: Text(a.title),
        subtitle: SnapMeta(kosha: a.kosha, quality: a.quality, focus: f?.title, focusColor: f?.color, extra: a.minutes > 0 ? '${a.minutes} min' : null),
        trailing: running ? Icon(Icons.radio_button_checked, color: context.cs.primary, semanticLabel: 'running') : null,
        onTap: () => _choose(a, s),
      );
    }

    final groups = <(String, Color?, List<Activity>)>[];
    if (_byFocus) {
      for (final f in s.liveFocuses) {
        groups.add((f.title, Color(f.color), matches.where((a) => a.focusId == f.id).toList()));
      }
      groups.add(('No focus', null, matches.where((a) => s.focus(a.focusId) == null || s.focus(a.focusId)!.archived).toList()));
    } else {
      for (final k in Kosha.values) {
        groups.add(('${k.en} · ${k.iast}', context.k.kosha[k], matches.where((a) => a.kosha == k).toList()));
      }
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 1,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Expanded(child: Text(widget.title ?? (widget.pick ? 'Choose an activity' : 'What are you doing now?'), style: context.tt.titleLarge)),
                if (!widget.pick && active != null)
                  TextButton.icon(
                    onPressed: () async {
                      final nav = Navigator.of(context);
                      await ref.read(threadProvider.notifier).run(const StopThread());
                      nav.pop();
                    },
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('Stop'),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              key: const ValueKey('switcher-search'),
              controller: _q,
              autofocus: false,
              textInputAction: TextInputAction.go,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Search, or type something new',
                filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (v) {
                if (v.trim().isEmpty) return;
                final hit = live.where((a) => a.title.toLowerCase() == v.trim().toLowerCase());
                hit.isNotEmpty ? _choose(hit.first, s) : _new(v);
              },
            ),
          ),
          if (!widget.pick)
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                children: [
                  for (final m in _agoChoices)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(label: Text(m == 0 ? 'Began now' : '$m min ago'), selected: _ago == m, onSelected: (_) => setState(() => _ago = m)),
                    ),
                ],
              ),
            ),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                if (q.isNotEmpty && !exact)
                  ListTile(
                    leading: const Icon(Icons.add_circle_outline),
                    title: Text(widget.pick ? 'New activity “${_q.text.trim()}”' : 'Start “${_q.text.trim()}”'),
                    subtitle: const Text('Added to your activities; set its sheath and measure later'),
                    onTap: () => _new(_q.text),
                  ),
                if (q.isEmpty && recent.isNotEmpty) ...[
                  const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: SectionTitle('Recent')),
                  for (final a in recent) tile(a),
                ],
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SectionTitle(
                    'All activities',
                    trailing: SegmentedButton<bool>(
                      showSelectedIcon: false,
                      style: const ButtonStyle(visualDensity: VisualDensity.compact),
                      segments: const [
                        ButtonSegment(value: false, label: Text('Sheath')),
                        ButtonSegment(value: true, label: Text('Focus')),
                      ],
                      selected: {_byFocus},
                      onSelectionChanged: (v) => setState(() => _byFocus = v.first),
                    ),
                  ),
                ),
                for (final (name, color, items) in groups)
                  if (items.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Row(
                        children: [
                          Container(
                            width: 4,
                            height: 14,
                            decoration: BoxDecoration(color: color ?? context.cs.outline, borderRadius: BorderRadius.circular(2)),
                          ),
                          const SizedBox(width: 8),
                          Text(name, style: context.tt.titleSmall),
                        ],
                      ),
                    ),
                    for (final a in items) tile(a),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
