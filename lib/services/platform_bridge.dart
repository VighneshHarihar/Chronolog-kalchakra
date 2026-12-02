// The channel to native code. On iOS, Shortcuts and Siri run App Intents (ios/Runner/KalachakraIntents.swift) that
// write the database directly, even when the Flutter UI is not running. When it is, they call "reload" here; an
// intent that wants the app open ("Open the switcher") leaves a command that Flutter takes on start and on resume.
import 'package:flutter/services.dart';

import '../domain/command.dart';

class PlatformBridge {
  PlatformBridge._();
  static final PlatformBridge instance = PlatformBridge._();

  static const _channel = MethodChannel('app.kalachakra/native');

  void init({required void Function() onReload, required void Function(Command) onCommand}) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'reload':
          onReload();
        case 'command':
          final c = Command.parse(call.arguments as String?);
          if (c != null) onCommand(c);
      }
      return null;
    });
  }

  /// A command left by a native intent before Flutter was listening (null on Android, or when there is none).
  Future<Command?> takePendingCommand() async {
    try {
      return Command.parse(await _channel.invokeMethod<String>('takePendingCommand'));
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Tell native code the thread changed (iOS: refresh Shortcuts' activity suggestions).
  Future<void> threadChanged() async {
    try {
      await _channel.invokeMethod<void>('threadChanged');
    } on MissingPluginException {
      // Android / tests: nothing listens.
    } on PlatformException {
      // ignore
    }
  }
}
