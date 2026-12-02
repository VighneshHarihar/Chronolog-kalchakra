// Home-screen shortcuts (long-press the app icon): Android app shortcuts and iOS quick actions. They are rebuilt
// whenever the thread changes, so they always offer the two most recent activities.
import 'package:quick_actions/quick_actions.dart';

import '../domain/command.dart';
import '../domain/models.dart';
import '../domain/thread.dart';

class QuickActionsService {
  QuickActionsService._();
  static final QuickActionsService instance = QuickActionsService._();

  final _qa = const QuickActions();
  String _last = '';

  Future<void> init(void Function(Command) onCommand) => _qa.initialize((type) {
    final c = Command.parse(type);
    if (c != null) onCommand(c);
  });

  /// The shortcut items for [s]: Switch…, Stop (while running), and up to two recent activities.
  static List<ShortcutItem> itemsFor(ThreadState s) {
    final active = s.active;
    final recent = recentSnaps(s.spans, except: active, limit: 2).where((x) => x.activityId != null);
    return [
      const ShortcutItem(type: 'open:switch', localizedTitle: 'Switch…', localizedSubtitle: 'Choose what you are doing', icon: 'ic_shortcut_switch'),
      for (final r in recent)
        ShortcutItem(type: StartActivity(r.activityId!).encode(), localizedTitle: r.title, localizedSubtitle: 'Start now', icon: 'ic_shortcut_start'),
      if (active != null) ShortcutItem(type: 'stop', localizedTitle: 'Stop', localizedSubtitle: active.title, icon: 'ic_shortcut_stop'),
    ];
  }

  Future<void> update(ThreadState s) async {
    final items = itemsFor(s);
    final key = items.map((i) => '${i.type}|${i.localizedTitle}|${i.localizedSubtitle}').join(';');
    if (key == _last) return;
    _last = key;
    try {
      await _qa.setShortcutItems(items);
    } catch (_) {
      // Not supported on this platform (tests, desktop): nothing to update.
    }
  }
}
