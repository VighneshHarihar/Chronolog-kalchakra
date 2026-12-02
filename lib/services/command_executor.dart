// Applies a Command to the database. Shared by the UI isolate and the background isolate that answers notification
// actions, so a tap on "Stop" in the shade and a tap on Stop in the app are the same code path.
import '../core/ids.dart';
import '../data/thread_repository.dart';
import '../domain/command.dart';
import '../domain/models.dart';
import '../domain/notice_plan.dart';
import '../domain/thread.dart';

class CommandExecutor {
  CommandExecutor(this.repo, {int Function()? clock}) : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final ThreadRepository repo;
  final int Function() _clock;

  /// Runs [cmd]. Throws [ThreadError] with a readable message when it cannot be done.
  Future<void> run(Command cmd) async {
    final now = _clock();
    switch (cmd) {
      case StartActivity(:final activityId, :final minutesAgo):
        final state = await repo.load();
        final a = state.activity(activityId);
        if (a == null) throw const ThreadError('That activity no longer exists.');
        await startSnap(Snap.ofActivity(a, state.focuses), minutesAgo: minutesAgo);
      case StartPrevious():
        await repo.mutate((spans) {
          final active = spans.isNotEmpty && spans.last.isOpen ? spans.last : null;
          // When stopped, "previous" resumes the last thing; when running, it goes back to the one before.
          final r = recentSnaps(spans, except: active, limit: 1);
          if (r.isEmpty) throw const ThreadError('There is nothing earlier on the thread to go back to.');
          return switchTo(spans, r.first, now, newId(), now);
        });
      case StopThread():
        await repo.mutate((spans) => stop(spans, now));
        await repo.setMeta(extendKey, null);
      case ExtendMeasure(:final minutes):
        final active = (await repo.load()).active;
        if (active == null) throw const ThreadError('Nothing is running.');
        await repo.setMeta(extendKey, encodeExtend(active.id, now + minutes * 60000));
      case OpenApp():
        break;
    }
  }

  /// Begin [snap] now (or [minutesAgo]).
  Future<void> startSnap(Snap snap, {int minutesAgo = 0}) async {
    final now = _clock();
    await repo.mutate((spans) => switchTo(spans, snap, now - minutesAgo * 60000, newId(), now));
    await repo.setMeta(extendKey, null);
  }
}
