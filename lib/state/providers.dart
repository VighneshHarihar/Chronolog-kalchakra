// App state. ThreadController is the single source of truth for the UI: every change goes through the repository
// (one transaction), then the state reloads, then the side effects run (notifications, quick actions, native).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/settings.dart';
import '../data/thread_repository.dart';
import '../domain/command.dart';
import '../domain/models.dart';
import '../domain/thread.dart';
import '../services/command_executor.dart';
import '../services/notifications.dart';
import '../services/platform_bridge.dart';
import '../services/quick_actions.dart';

/// Overridden in main() with the opened repository.
final repositoryProvider = Provider<ThreadRepository>((ref) => throw UnimplementedError('repositoryProvider must be overridden'));

/// What happens after the thread changes, outside the UI. Overridden with [Effects.none] in tests.
final effectsProvider = Provider<Effects>((ref) => const Effects.platform());

class Effects {
  const Effects.platform() : _enabled = true;
  const Effects.none() : _enabled = false;
  final bool _enabled;

  Future<void> afterChange(ThreadRepository repo, ThreadState s) async {
    if (!_enabled) return;
    await Future.wait([
      NotificationService.instance.sync(repo).catchError((Object _) {}),
      QuickActionsService.instance.update(s),
      PlatformBridge.instance.threadChanged(),
    ]);
  }
}

final threadProvider = AsyncNotifierProvider<ThreadController, ThreadState>(ThreadController.new);

class ThreadController extends AsyncNotifier<ThreadState> {
  ThreadRepository get _repo => ref.read(repositoryProvider);
  CommandExecutor get _exec => CommandExecutor(_repo);

  @override
  Future<ThreadState> build() => _repo.load();

  /// Re-read the database (another isolate or an iOS intent wrote it, or the app came back to the front).
  Future<void> reload({bool effects = true}) async {
    final s = await _repo.load();
    state = AsyncData(s);
    if (effects) await ref.read(effectsProvider).afterChange(_repo, s);
  }

  Future<String?> _apply(Future<void> Function() change) async {
    try {
      await change();
      await reload();
      return null;
    } on ThreadError catch (e) {
      return e.message;
    }
  }

  /// Run a command (from a button, a notification, a quick action or a deep link). Returns an error message, or null.
  Future<String?> run(Command cmd) => _apply(() => _exec.run(cmd));

  /// Begin [snap] now or [minutesAgo].
  Future<String?> start(Snap snap, {int minutesAgo = 0}) => _apply(() => _exec.startSnap(snap, minutesAgo: minutesAgo));

  /// Begin something typed in: an existing activity with that title, or a new activity.
  Future<String?> startTitle(String title, {Kosha kosha = Kosha.prana, TimeQuality quality = TimeQuality.sustain, int minutesAgo = 0}) async {
    final t = title.trim();
    if (t.isEmpty) return 'Name what you are doing.';
    final s = state.value ?? await _repo.load();
    Activity? a;
    for (final x in s.activities) {
      if (x.title.toLowerCase() == t.toLowerCase()) a = x;
    }
    a ??= await _repo.newActivity(title: t, kosha: kosha, quality: quality);
    if (a.archived) await _repo.saveActivity(a.copyWith(archived: false));
    return start(Snap.ofActivity(a, s.focuses), minutesAgo: minutesAgo);
  }

  /// A retroactive edit of the thread (move, split, paint, relabel, annotate, remove).
  Future<String?> edit(List<Span> Function(List<Span> spans) op) => _apply(() => _repo.mutate(op));

  Future<void> saveActivity(Activity a) async {
    await _repo.saveActivity(a);
    await reload();
  }

  Future<Activity> newActivity({
    required String title,
    required Kosha kosha,
    required TimeQuality quality,
    int minutes = 0,
    String? focusId,
    bool rest = false,
  }) async {
    final a = await _repo.newActivity(title: title, kosha: kosha, quality: quality, minutes: minutes, focusId: focusId, rest: rest);
    await reload();
    return a;
  }

  Future<void> saveFocus(Focus f) async {
    await _repo.saveFocus(f);
    await reload();
  }
}

final settingsProvider = AsyncNotifierProvider<SettingsController, Settings>(SettingsController.new);

class SettingsController extends AsyncNotifier<Settings> {
  @override
  Future<Settings> build() => Settings.load(ref.read(repositoryProvider));

  Future<void> change(Settings Function(Settings) edit) async {
    final repo = ref.read(repositoryProvider);
    final next = edit(state.value ?? await Settings.load(repo));
    await next.save(repo);
    state = AsyncData(next);
    final s = ref.read(threadProvider).value;
    if (s != null) await ref.read(effectsProvider).afterChange(repo, s);
  }
}

/// Requests from outside the widget tree (a notification, a quick action, a deep link) to show the switcher.
final switcherRequestProvider = NotifierProvider<SwitcherRequests, int>(SwitcherRequests.new);

class SwitcherRequests extends Notifier<int> {
  @override
  int build() => 0;
  void request() => state++;
}
