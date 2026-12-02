// Preferences, kept in the database's meta table so the background isolate (notification actions) and the iOS
// intents see exactly what the UI set.
import 'thread_repository.dart';

enum ThemePref { system, light, dark }

class Settings {
  const Settings({this.measureAlerts = true, this.ongoing = true, this.idleMinutes = 0, this.theme = ThemePref.system, this.onboarded = false});

  /// Alert when what is running reaches its measure.
  final bool measureAlerts;

  /// Android: keep a "Now" notification with a live timer and switch actions.
  final bool ongoing;

  /// Remind when the thread has been stopped this long (0 = never).
  final int idleMinutes;
  final ThemePref theme;
  final bool onboarded;

  static const idleChoices = [0, 15, 30, 60, 120];

  Settings copyWith({bool? measureAlerts, bool? ongoing, int? idleMinutes, ThemePref? theme, bool? onboarded}) => Settings(
    measureAlerts: measureAlerts ?? this.measureAlerts,
    ongoing: ongoing ?? this.ongoing,
    idleMinutes: idleMinutes ?? this.idleMinutes,
    theme: theme ?? this.theme,
    onboarded: onboarded ?? this.onboarded,
  );

  static Future<Settings> load(ThreadRepository repo) async {
    final m = await repo.meta('settings.alerts');
    final o = await repo.meta('settings.ongoing');
    final i = await repo.meta('settings.idle');
    final t = await repo.meta('settings.theme');
    final b = await repo.meta('settings.onboarded');
    return Settings(
      measureAlerts: m != 'off',
      ongoing: o != 'off',
      idleMinutes: int.tryParse(i ?? '') ?? 0,
      theme: ThemePref.values.firstWhere((x) => x.name == t, orElse: () => ThemePref.system),
      onboarded: b == 'yes',
    );
  }

  Future<void> save(ThreadRepository repo) async {
    await repo.setMeta('settings.alerts', measureAlerts ? 'on' : 'off');
    await repo.setMeta('settings.ongoing', ongoing ? 'on' : 'off');
    await repo.setMeta('settings.idle', '$idleMinutes');
    await repo.setMeta('settings.theme', theme.name);
    await repo.setMeta('settings.onboarded', onboarded ? 'yes' : 'no');
  }
}
