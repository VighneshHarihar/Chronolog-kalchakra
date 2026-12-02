// Bootstrap: open the database, wire every way into the app (notification taps and actions, home-screen quick
// actions, deep links, iOS Shortcuts) to one command path, then run.
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'data/thread_repository.dart';
import 'domain/command.dart';
import 'services/notification_actions.dart';
import 'services/notifications.dart';
import 'services/platform_bridge.dart';
import 'services/quick_actions.dart';
import 'state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repo = await ThreadRepository.open();
  final container = ProviderContainer(overrides: [repositoryProvider.overrideWithValue(repo)]);

  /// Every outside command lands here: open the switcher, or run it and reload.
  Future<void> handle(Command cmd) async {
    if (cmd is OpenApp) {
      if (cmd.switcher) container.read(switcherRequestProvider.notifier).request();
      return;
    }
    await container.read(threadProvider.notifier).run(cmd);
  }

  void onResponse(NotificationResponse r) {
    final cmd = commandOf(r);
    if (cmd != null) handle(cmd);
  }

  Future<void> reload() => container.read(threadProvider.notifier).reload();
  // Background isolates (notification actions) and iOS intents write the database directly; they signal here.
  listenForBackground(reload);
  PlatformBridge.instance.init(onReload: reload, onCommand: handle);
  await NotificationService.instance.init(onTap: onResponse, onBackground: onNotificationActionInBackground);
  await QuickActionsService.instance.init(handle);

  final router = buildRouter(handle);
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: _Lifecycle(
        onResume: reload,
        child: KalachakraApp(router: router),
      ),
    ),
  );

  // After the first frame: settle anything that launched the app, then make notifications and shortcuts current.
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    await container.read(threadProvider.future);
    final launch = await NotificationService.instance.launchResponse();
    if (launch != null) onResponse(launch);
    final pending = await PlatformBridge.instance.takePendingCommand();
    if (pending != null) await handle(pending);
    await reload();
  });
}

/// Reload when the app comes back to the front: another isolate, an iOS intent or the clock may have moved on.
class _Lifecycle extends StatefulWidget {
  const _Lifecycle({required this.onResume, required this.child});
  final Future<void> Function() onResume;
  final Widget child;
  @override
  State<_Lifecycle> createState() => _LifecycleState();
}

class _LifecycleState extends State<_Lifecycle> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.onResume();
      PlatformBridge.instance.takePendingCommand().then((c) {
        if (c != null && mounted) {
          final container = ProviderScope.containerOf(context);
          if (c is OpenApp) {
            if (c.switcher) container.read(switcherRequestProvider.notifier).request();
          } else {
            container.read(threadProvider.notifier).run(c);
          }
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
