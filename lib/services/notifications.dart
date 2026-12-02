// Renders the notice plan (domain/notice_plan.dart) with flutter_local_notifications: the ongoing "Now" notification
// on Android, the measure alert and the idle reminder (scheduled with the OS, so they fire with the app closed), and
// their action buttons. Actions that need no UI run in a background isolate (notification_actions.dart).
import 'dart:io' show Platform;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/settings.dart';
import '../data/thread_repository.dart';
import '../domain/notice_plan.dart';

/// iOS categories are registered once, so their actions are fixed; the plan uses matching generic actions on iOS.
const iosMeasureCategory = 'kalachakra.measure';
const iosIdleCategory = 'kalachakra.idle';

const _nowChannel = AndroidNotificationChannel(
  'now',
  'Now running',
  description: 'What is on the thread right now, with a live timer.',
  importance: Importance.low,
  showBadge: false,
  playSound: false,
);
const _alertChannel = AndroidNotificationChannel(
  'measure',
  'Measure alerts',
  description: 'When an activity reaches its measure.',
  importance: Importance.high,
);
const _idleChannel = AndroidNotificationChannel(
  'idle',
  'Idle reminders',
  description: 'When the thread has been stopped for a while.',
  importance: Importance.defaultImportance,
);

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool get _android => !kIsWeb && Platform.isAndroid;

  /// Initialise once per isolate. [onTap] handles taps and foreground actions in the UI isolate; [onBackground] must
  /// be a top-level function annotated with @pragma('vm:entry-point').
  Future<void> init({DidReceiveNotificationResponseCallback? onTap, DidReceiveBackgroundNotificationResponseCallback? onBackground}) async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) {
      // Unknown zone name: UTC instants are still exact; only display would differ, and we schedule by instant.
    }
    final darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      notificationCategories: [
        DarwinNotificationCategory(
          iosMeasureCategory,
          actions: [
            DarwinNotificationAction.plain('extend:10', '+10 min'),
            DarwinNotificationAction.plain('previous', 'Back to previous'),
            DarwinNotificationAction.plain('open:switch', 'Switch…', options: {DarwinNotificationActionOption.foreground}),
            DarwinNotificationAction.plain('stop', 'Stop', options: {DarwinNotificationActionOption.destructive}),
          ],
        ),
        DarwinNotificationCategory(
          iosIdleCategory,
          actions: [
            DarwinNotificationAction.plain('previous', 'Resume previous'),
            DarwinNotificationAction.plain('open:switch', 'Switch…', options: {DarwinNotificationActionOption.foreground}),
          ],
        ),
      ],
    );
    await _plugin.initialize(
      settings: InitializationSettings(android: const AndroidInitializationSettings('ic_stat_kalachakra'), iOS: darwin),
      onDidReceiveNotificationResponse: onTap,
      onDidReceiveBackgroundNotificationResponse: onBackground,
    );
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    for (final c in [_nowChannel, _alertChannel, _idleChannel]) {
      await android?.createNotificationChannel(c);
    }
    _ready = true;
  }

  /// The response that launched the app, if a notification did.
  Future<NotificationResponse?> launchResponse() async {
    final d = await _plugin.getNotificationAppLaunchDetails();
    return d != null && d.didNotificationLaunchApp ? d.notificationResponse : null;
  }

  /// Ask for permission to notify (Android 13+, iOS). Returns whether notifications are allowed.
  Future<bool> requestPermission() async {
    if (_android) {
      final a = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final ok = await a?.requestNotificationsPermission() ?? true;
      if (!(await a?.canScheduleExactNotifications() ?? true)) await a?.requestExactAlarmsPermission();
      return ok;
    }
    final i = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    return await i?.requestPermissions(alert: true, sound: true, badge: false) ?? false;
  }

  Future<bool> exactAlarmsAllowed() async {
    if (!_android) return true;
    return await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.canScheduleExactNotifications() ?? true;
  }

  /// Bring the notifications in line with what is stored now. Safe to call from any isolate after [init].
  Future<void> sync(ThreadRepository repo) async {
    final state = await repo.load();
    final settings = await Settings.load(repo);
    final plan = planNotices(
      state: state,
      measureAlerts: settings.measureAlerts,
      ongoing: settings.ongoing,
      idleMinutes: settings.idleMinutes,
      extendMeta: await repo.meta(extendKey),
      now: DateTime.now().millisecondsSinceEpoch,
      android: _android,
    );
    final wanted = {for (final n in plan) n.kind};
    for (final k in NoticeKind.values) {
      if (!wanted.contains(k)) await _plugin.cancel(id: k.id);
    }
    final exact = await exactAlarmsAllowed();
    for (final n in plan) {
      final details = _details(n);
      if (n.at == null) {
        await _plugin.show(id: n.kind.id, title: n.title, body: n.body, notificationDetails: details, payload: n.payload);
      } else {
        await _plugin.cancel(id: n.kind.id);
        await _plugin.zonedSchedule(
          id: n.kind.id,
          scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(tz.local, n.at!),
          notificationDetails: details,
          androidScheduleMode: exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
          title: n.title,
          body: n.body,
          payload: n.payload,
        );
      }
    }
  }

  NotificationDetails _details(Notice n) {
    final actions = [
      for (final a in n.actions)
        AndroidNotificationAction(a.command.encode(), a.title, showsUserInterface: a.foreground, cancelNotification: n.kind != NoticeKind.now),
    ];
    const accent = Color(0xFF2A6A54);
    final android = switch (n.kind) {
      NoticeKind.now => AndroidNotificationDetails(
        _nowChannel.id,
        _nowChannel.name,
        channelDescription: _nowChannel.description,
        importance: Importance.low,
        priority: Priority.low,
        ongoing: true,
        autoCancel: false,
        onlyAlertOnce: true,
        silent: true,
        showWhen: true,
        when: n.since,
        usesChronometer: true,
        category: AndroidNotificationCategory.stopwatch,
        visibility: NotificationVisibility.public,
        color: accent,
        actions: actions,
      ),
      NoticeKind.measure => AndroidNotificationDetails(
        _alertChannel.id,
        _alertChannel.name,
        channelDescription: _alertChannel.description,
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        color: accent,
        actions: actions,
      ),
      NoticeKind.idle => AndroidNotificationDetails(
        _idleChannel.id,
        _idleChannel.name,
        channelDescription: _idleChannel.description,
        category: AndroidNotificationCategory.reminder,
        color: accent,
        actions: actions,
      ),
    };
    final ios = DarwinNotificationDetails(
      categoryIdentifier: n.kind == NoticeKind.idle ? iosIdleCategory : iosMeasureCategory,
      interruptionLevel: n.kind == NoticeKind.measure ? InterruptionLevel.timeSensitive : InterruptionLevel.active,
      threadIdentifier: 'kalachakra',
    );
    return NotificationDetails(android: android, iOS: ios);
  }
}
