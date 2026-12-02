// One command model for every way into the app: notification actions, home-screen quick actions, deep links and
// iOS Shortcuts. Each command has one string form, used as the action id, payload, shortcut type, or URL.
//
//   start:<activityId>[@<minutesAgo>]   kalachakra://start/<activityId>
//   previous                            kalachakra://previous   back to the most recent other thing
//   stop                                kalachakra://stop
//   extend:<minutes>                    (notifications only) push the measure alert later
//   open:switch | open:now              kalachakra://switch     open the app (on the switcher)
sealed class Command {
  const Command();

  String encode();

  /// True when the command needs the app's UI (iOS: a foreground action; Android: shows UI).
  bool get needsUi => false;

  static Command? parse(String? s) {
    if (s == null || s.isEmpty) return null;
    final i = s.indexOf(':');
    final head = i < 0 ? s : s.substring(0, i);
    final rest = i < 0 ? '' : s.substring(i + 1);
    switch (head) {
      case 'start':
        if (rest.isEmpty) return null;
        final at = rest.lastIndexOf('@');
        if (at > 0) {
          final ago = int.tryParse(rest.substring(at + 1));
          if (ago != null && ago >= 0) return StartActivity(rest.substring(0, at), minutesAgo: ago);
        }
        return StartActivity(rest);
      case 'previous':
        return const StartPrevious();
      case 'stop':
        return const StopThread();
      case 'extend':
        final n = int.tryParse(rest);
        return n != null && n > 0 && n <= 24 * 60 ? ExtendMeasure(n) : null;
      case 'open':
        return rest == 'switch' ? const OpenApp(switcher: true) : const OpenApp();
    }
    return null;
  }

  /// kalachakra://start/k-deep, kalachakra://stop, kalachakra://previous, kalachakra://switch
  static Command? fromUri(Uri uri) {
    final parts = [if (uri.host.isNotEmpty) uri.host, ...uri.pathSegments.where((p) => p.isNotEmpty)];
    if (parts.isEmpty) return null;
    final ago = int.tryParse(uri.queryParameters['ago'] ?? '');
    switch (parts.first) {
      case 'start':
        return parts.length > 1 ? StartActivity(parts[1], minutesAgo: ago ?? 0) : const OpenApp(switcher: true);
      case 'previous':
        return const StartPrevious();
      case 'stop':
        return const StopThread();
      case 'switch':
        return const OpenApp(switcher: true);
    }
    return null;
  }
}

class StartActivity extends Command {
  const StartActivity(this.activityId, {this.minutesAgo = 0});
  final String activityId;
  final int minutesAgo;
  @override
  String encode() => minutesAgo > 0 ? 'start:$activityId@$minutesAgo' : 'start:$activityId';
  @override
  bool operator ==(Object other) => other is StartActivity && other.activityId == activityId && other.minutesAgo == minutesAgo;
  @override
  int get hashCode => Object.hash(activityId, minutesAgo);
}

class StartPrevious extends Command {
  const StartPrevious();
  @override
  String encode() => 'previous';
  @override
  bool operator ==(Object other) => other is StartPrevious;
  @override
  int get hashCode => 1;
}

class StopThread extends Command {
  const StopThread();
  @override
  String encode() => 'stop';
  @override
  bool operator ==(Object other) => other is StopThread;
  @override
  int get hashCode => 2;
}

class ExtendMeasure extends Command {
  const ExtendMeasure(this.minutes);
  final int minutes;
  @override
  String encode() => 'extend:$minutes';
  @override
  bool operator ==(Object other) => other is ExtendMeasure && other.minutes == minutes;
  @override
  int get hashCode => Object.hash(3, minutes);
}

class OpenApp extends Command {
  const OpenApp({this.switcher = false});
  final bool switcher;
  @override
  String encode() => switcher ? 'open:switch' : 'open:now';
  @override
  bool get needsUi => true;
  @override
  bool operator ==(Object other) => other is OpenApp && other.switcher == switcher;
  @override
  int get hashCode => Object.hash(4, switcher);
}
