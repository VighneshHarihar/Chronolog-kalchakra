// Settings: notifications and reminders, Shortcuts, appearance, and your data (export/import, compatible with the PWA).
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/csv.dart';
import '../../data/settings.dart';
import '../../services/notifications.dart';
import '../../state/providers.dart';
import '../common/widgets.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  bool get _ios => !kIsWeb && Platform.isIOS;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(settingsProvider).value ?? const Settings();
    final ctl = ref.read(settingsProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('Activities & focuses'),
            subtitle: const Text('What your day goes to, measures, sheaths and labels'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/more/activities'),
          ),
          const _Header('Notifications'),
          SwitchListTile(
            secondary: const Icon(Icons.timer_outlined),
            title: const Text('Measure alerts'),
            subtitle: const Text('When an activity reaches its measure, with +10 min, switch and stop'),
            value: st.measureAlerts,
            onChanged: (v) async {
              if (v) await NotificationService.instance.requestPermission();
              await ctl.change((s) => s.copyWith(measureAlerts: v));
            },
          ),
          if (!_ios)
            SwitchListTile(
              secondary: const Icon(Icons.push_pin_outlined),
              title: const Text('“Now” notification'),
              subtitle: const Text('A live timer in the shade, with one-tap switches and Stop'),
              value: st.ongoing,
              onChanged: (v) async {
                if (v) await NotificationService.instance.requestPermission();
                await ctl.change((s) => s.copyWith(ongoing: v));
              },
            ),
          ListTile(
            leading: const Icon(Icons.notifications_paused_outlined),
            title: const Text('Remind me when the thread is stopped'),
            subtitle: Text(st.idleMinutes == 0 ? 'Never' : 'After ${dur(st.idleMinutes)}'),
            trailing: DropdownButton<int>(
              value: Settings.idleChoices.contains(st.idleMinutes) ? st.idleMinutes : 0,
              underline: const SizedBox(),
              items: [for (final m in Settings.idleChoices) DropdownMenuItem(value: m, child: Text(m == 0 ? 'Never' : dur(m)))],
              onChanged: (v) async {
                if ((v ?? 0) > 0) await NotificationService.instance.requestPermission();
                await ctl.change((s) => s.copyWith(idleMinutes: v ?? 0));
              },
            ),
          ),
          FutureBuilder<bool>(
            future: NotificationService.instance.exactAlarmsAllowed(),
            builder: (context, snap) => snap.data == false
                ? ListTile(
                    leading: Icon(Icons.warning_amber, color: context.k.pleasant),
                    title: const Text('Alarms may be late'),
                    subtitle: const Text('Allow “Alarms & reminders” so measure alerts arrive on the minute'),
                    onTap: NotificationService.instance.requestPermission,
                  )
                : const SizedBox.shrink(),
          ),
          const _Header('Shortcuts'),
          ListTile(
            leading: const Icon(Icons.bolt_outlined),
            title: Text(_ios ? 'Siri & Shortcuts' : 'Home-screen shortcuts'),
            subtitle: Text(
              _ios
                  ? 'In the Shortcuts app, Kālacakra offers “Switch activity”, “Stop the thread” and “What am I doing”. '
                        'Say “Switch in Kālacakra” to Siri, or add them to the Action button, Back Tap or an automation.'
                  : 'Long-press the app icon for Switch…, Stop, and your two most recent activities. Drag one to the home screen to pin it.',
            ),
          ),
          const _Header('Appearance'),
          ListTile(
            leading: const Icon(Icons.contrast),
            title: const Text('Theme'),
            trailing: SegmentedButton<ThemePref>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: ThemePref.system, label: Text('Auto')),
                ButtonSegment(value: ThemePref.light, label: Text('Light')),
                ButtonSegment(value: ThemePref.dark, label: Text('Dark')),
              ],
              selected: {st.theme},
              onSelectionChanged: (v) => ctl.change((s) => s.copyWith(theme: v.first)),
            ),
          ),
          const _Header('Your data'),
          ListTile(
            leading: const Icon(Icons.ios_share),
            title: const Text('Export database (.sqlite)'),
            subtitle: const Text('Opens in any SQLite tool; imports here or in the Kālacakra web app'),
            onTap: () => _exportDb(context, ref),
          ),
          ListTile(leading: const Icon(Icons.table_view_outlined), title: const Text('Export the thread as CSV'), onTap: () => _exportCsv(context, ref)),
          ListTile(
            leading: const Icon(Icons.file_download_outlined),
            title: const Text('Import a database'),
            subtitle: const Text('From this app or the Kālacakra web app. Replaces the thread on this device.'),
            onTap: () => _import(context, ref),
          ),
          const _Header('About'),
          const AboutListTile(
            icon: Icon(Icons.info_outline),
            applicationName: 'Kālacakra',
            applicationLegalese: 'MIT licence. Measures actions, never a person’s worth or the Self (MuU 1.2.12).',
            aboutBoxChildren: [
              SizedBox(height: 12),
              Text('One unbroken thread of time (BU 3.7.2): switching ends what was being done at the very instant the next thing begins.'),
            ],
          ),
        ],
      ),
    );
  }

  String get _stamp => DateFormat('yyyy-MM-dd_HHmm').format(DateTime.now());

  Future<void> _share(BuildContext context, File f, String mime) async {
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(f.path, mimeType: mime)],
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  Future<void> _exportDb(BuildContext context, WidgetRef ref) async {
    final dir = await getTemporaryDirectory();
    final f = await ref.read(repositoryProvider).exportTo('${dir.path}/kalachakra_$_stamp.sqlite');
    if (context.mounted) await _share(context, f, 'application/vnd.sqlite3');
  }

  Future<void> _exportCsv(BuildContext context, WidgetRef ref) async {
    final s = await ref.read(repositoryProvider).load();
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/kalachakra_thread_$_stamp.csv');
    await f.writeAsString(threadCsv(s.spans, DateTime.now().millisecondsSinceEpoch));
    if (context.mounted) await _share(context, f, 'text/csv');
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.pickFiles(dialogTitle: 'Choose a Kālacakra database');
    final path = picked.isEmpty ? null : picked.first.path;
    if (path == null || !context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Replace the thread on this device?'),
        content: const Text('Activities, focuses and every span will be replaced with the ones in this file. Export first if you want to keep a copy.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Replace')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final n = await ref.read(repositoryProvider).importFrom(path);
      await ref.read(threadProvider.notifier).reload();
      if (context.mounted) toast(context, 'Imported $n spans.');
    } catch (e) {
      if (context.mounted) toast(context, e is FormatException ? e.message : 'Could not read that file.');
    }
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SectionTitle(text));
}
