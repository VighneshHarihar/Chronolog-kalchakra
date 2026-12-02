// Activities (kriyā: everything the day goes to) and focuses (lakṣya: what they are for).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide Focus;

import '../../core/format.dart';
import '../../core/ids.dart';
import '../../core/theme.dart';
import '../../domain/canon.dart';
import '../../domain/models.dart';
import '../../state/providers.dart';
import '../common/widgets.dart';

class ActivitiesScreen extends ConsumerWidget {
  const ActivitiesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(threadProvider).value ?? ThreadState.empty;
    final archived = s.activities.where((a) => a.archived).toList();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Activities & focuses'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Activities'),
              Tab(text: 'Focuses'),
            ],
          ),
        ),
        floatingActionButton: Builder(
          builder: (context) => FloatingActionButton(
            tooltip: 'Add',
            onPressed: () => DefaultTabController.of(context).index == 0 ? editActivity(context, null) : editFocus(context, null),
            child: const Icon(Icons.add),
          ),
        ),
        body: TabBarView(
          children: [
            ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                for (final k in Kosha.values) ...[
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SectionTitle('${k.en} · ${k.iast}')),
                  for (final a in s.liveActivities.where((a) => a.kosha == k)) _ActivityTile(a: a, s: s),
                ],
                if (archived.isNotEmpty) ...[
                  const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: SectionTitle('Archived')),
                  for (final a in archived) _ActivityTile(a: a, s: s),
                ],
              ],
            ),
            ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                for (final f in [...s.focuses]..sort((a, b) => a.order.compareTo(b.order)))
                  ListTile(
                    leading: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(color: Color(f.color), borderRadius: BorderRadius.circular(4)),
                    ),
                    title: Text(
                      f.title,
                      style: f.archived ? TextStyle(color: context.cs.onSurfaceVariant, decoration: TextDecoration.lineThrough) : null,
                    ),
                    subtitle: Text('${s.activities.where((a) => a.focusId == f.id && !a.archived).length} activities'),
                    onTap: () => editFocus(context, f),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({required this.a, required this.s});
  final Activity a;
  final ThreadState s;
  @override
  Widget build(BuildContext context) {
    final f = s.focus(a.focusId);
    return ListTile(
      leading: KoshaDot(a.kosha, size: 12),
      title: Text(a.title, style: a.archived ? TextStyle(color: context.cs.onSurfaceVariant) : null),
      subtitle: SnapMeta(
        kosha: a.kosha,
        quality: a.quality,
        focus: f?.title,
        focusColor: f?.color,
        extra: [if (a.minutes > 0) 'measure ${dur(a.minutes)}', if (a.rest) 'rest'].join(' · '),
      ),
      onTap: () => editActivity(context, a),
    );
  }
}

Future<void> editActivity(BuildContext context, Activity? a) => showModalBottomSheet<void>(
  useRootNavigator: true,
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _ActivityEditor(initial: a),
);

class _ActivityEditor extends ConsumerStatefulWidget {
  const _ActivityEditor({this.initial});
  final Activity? initial;
  @override
  ConsumerState<_ActivityEditor> createState() => _ActivityEditorState();
}

class _ActivityEditorState extends ConsumerState<_ActivityEditor> {
  late final _title = TextEditingController(text: widget.initial?.title ?? '');
  late Kosha _kosha = widget.initial?.kosha ?? Kosha.vijnana;
  late TimeQuality _quality = widget.initial?.quality ?? TimeQuality.shreyas;
  late int _minutes = widget.initial?.minutes ?? 30;
  late bool _rest = widget.initial?.rest ?? false;
  late String? _focus = widget.initial?.focusId;
  static const _measures = [0, 5, 10, 15, 20, 25, 30, 45, 60, 90, 120, 180, 240, 480];

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _save({bool? archived}) async {
    final t = _title.text.trim();
    if (t.isEmpty) return toast(context, 'Give it a name.');
    final c = ref.read(threadProvider.notifier);
    final a = widget.initial;
    if (a == null) {
      await c.newActivity(title: t, kosha: _kosha, quality: _quality, minutes: _minutes, focusId: _focus, rest: _rest);
    } else {
      await c.saveActivity(a.copyWith(title: t, kosha: _kosha, quality: _quality, minutes: _minutes, rest: _rest, focusId: () => _focus, archived: archived));
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(threadProvider).value ?? ThreadState.empty;
    final measures = {..._measures, _minutes}.toList()..sort();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.initial == null ? 'New activity' : 'Edit activity', style: context.tt.titleLarge),
            const SizedBox(height: 12),
            TextField(
              controller: _title,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder()),
            ),
            const SectionTitle('Sheath'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final k in Kosha.values)
                  ChoiceChip(avatar: KoshaDot(k), label: Text(k.en), selected: _kosha == k, onSelected: (_) => setState(() => _kosha = k)),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(_kosha.domain, style: context.tt.bodySmall),
            ),
            const SectionTitle('Quality of the time'),
            SegmentedButton<TimeQuality>(
              showSelectedIcon: false,
              segments: [for (final q in TimeQuality.values) ButtonSegment(value: q, label: Text(q.en))],
              selected: {_quality},
              onSelectionChanged: (v) => setState(() => _quality = v.first),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(_quality.desc, style: context.tt.bodySmall),
            ),
            const SectionTitle('Measure'),
            DropdownButtonFormField<int>(
              initialValue: _minutes,
              decoration: const InputDecoration(border: OutlineInputBorder(), helperText: 'Progress while it runs, and an alert at the mark'),
              items: [for (final m in measures) DropdownMenuItem(value: m, child: Text(m == 0 ? 'None' : dur(m)))],
              onChanged: (v) => setState(() => _minutes = v ?? 0),
            ),
            const SectionTitle('Focus'),
            DropdownButtonFormField<String?>(
              initialValue: s.focus(_focus) == null ? null : _focus,
              decoration: const InputDecoration(border: OutlineInputBorder()),
              items: [
                const DropdownMenuItem(value: null, child: Text('No focus')),
                for (final f in s.liveFocuses)
                  DropdownMenuItem(
                    value: f.id,
                    child: Row(
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(color: Color(f.color), borderRadius: BorderRadius.circular(3)),
                        ),
                        const SizedBox(width: 8),
                        Text(f.title),
                      ],
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _focus = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Counts as sleep'),
              subtitle: const Text('Measured as the night’s rest'),
              value: _rest,
              onChanged: (v) => setState(() => _rest = v),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (widget.initial != null)
                  TextButton(
                    onPressed: () => _save(archived: !widget.initial!.archived),
                    child: Text(widget.initial!.archived ? 'Restore' : 'Archive'),
                  ),
                const Spacer(),
                FilledButton(onPressed: _save, child: const Text('Save')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> editFocus(BuildContext context, Focus? f) => showModalBottomSheet<void>(
  useRootNavigator: true,
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _FocusEditor(initial: f),
);

class _FocusEditor extends ConsumerStatefulWidget {
  const _FocusEditor({this.initial});
  final Focus? initial;
  @override
  ConsumerState<_FocusEditor> createState() => _FocusEditorState();
}

class _FocusEditorState extends ConsumerState<_FocusEditor> {
  late final _title = TextEditingController(text: widget.initial?.title ?? '');
  late int _color = widget.initial?.color ?? focusColors[6];

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _save({bool? archived}) async {
    final t = _title.text.trim();
    if (t.isEmpty) return toast(context, 'Give it a name.');
    final s = ref.read(threadProvider).value ?? ThreadState.empty;
    final f = widget.initial ?? Focus(id: 'f-${newId()}', title: t, color: _color, order: s.focuses.fold<int>(0, (m, x) => x.order > m ? x.order : m) + 1);
    await ref.read(threadProvider.notifier).saveFocus(f.copyWith(title: t, color: _color, archived: archived));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.initial == null ? 'New focus' : 'Edit focus', style: context.tt.titleLarge),
        const SizedBox(height: 12),
        TextField(
          controller: _title,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final c in focusColors)
              Semantics(
                selected: c == _color,
                button: true,
                label: 'colour',
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => setState(() => _color = c),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Color(c),
                      shape: BoxShape.circle,
                      border: Border.all(color: c == _color ? context.cs.onSurface : Colors.transparent, width: 3),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            if (widget.initial != null)
              TextButton(
                onPressed: () => _save(archived: !widget.initial!.archived),
                child: Text(widget.initial!.archived ? 'Restore' : 'Archive'),
              ),
            const Spacer(),
            FilledButton(onPressed: _save, child: const Text('Save')),
          ],
        ),
      ],
    ),
  );
}
