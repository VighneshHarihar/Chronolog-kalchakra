// The background half of notification actions. When "Stop", "→ Deep work" or "+10 min" is tapped in the shade, the
// OS runs this in a fresh background isolate, with or without the app alive: open the database, run the command,
// re-render the notifications, and tell the UI isolate (if there is one) to reload.
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../data/thread_repository.dart';
import '../domain/command.dart';
import 'command_executor.dart';
import 'notifications.dart';

/// The UI isolate registers a port under this name; background work sends "reload" to it.
const uiPortName = 'kalachakra.ui';

void signalUi() => IsolateNameServer.lookupPortByName(uiPortName)?.send('reload');

/// The command a notification response carries: an action button's id, or the tap payload.
Command? commandOf(NotificationResponse r) => Command.parse(r.actionId?.isNotEmpty == true ? r.actionId : r.payload);

@pragma('vm:entry-point')
Future<void> onNotificationActionInBackground(NotificationResponse response) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final cmd = commandOf(response);
  if (cmd == null || cmd.needsUi) return;
  final repo = await ThreadRepository.open();
  try {
    await CommandExecutor(repo).run(cmd);
  } catch (_) {
    // e.g. "Nothing is running" after the user already stopped in the app: the re-render below shows the truth.
  }
  try {
    await NotificationService.instance.init();
    await NotificationService.instance.sync(repo);
  } finally {
    await repo.close();
    signalUi();
  }
}

/// Lets the UI isolate hear from background isolates.
ReceivePort listenForBackground(void Function() onReload) {
  IsolateNameServer.removePortNameMapping(uiPortName);
  final port = ReceivePort();
  IsolateNameServer.registerPortWithName(port.sendPort, uiPortName);
  port.listen((_) => onReload());
  return port;
}
