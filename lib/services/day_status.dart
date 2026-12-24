import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

/// The streak in the Mac's menu bar (native side: MainFlutterWindow.swift).
abstract class StreakBar {
  /// Called when the menu opens and when a new day begins.
  set onRefresh(Future<void> Function() callback);

  /// While shown, closing the window leaves Rada running. [keepAwake] stops
  /// macOS from slowing Rada down while phones depend on it.
  Future<void> show(
      {required String title,
      required List<String> lines,
      required String open,
      required String quit,
      required bool keepAwake});

  Future<void> hide();
}

class MacStreakBar implements StreakBar {
  static const _channel = MethodChannel('rada/menubar');

  @override
  set onRefresh(Future<void> Function() callback) =>
      _channel.setMethodCallHandler((_) => callback());

  @override
  Future<void> show(
          {required String title,
          required List<String> lines,
          required String open,
          required String quit,
          required bool keepAwake}) =>
      _channel.invokeMethod('show', {
        'title': title,
        'lines': lines,
        'open': open,
        'quit': quit,
        'keepAwake': keepAwake,
      });

  @override
  Future<void> hide() => _channel.invokeMethod('hide');
}

typedef Reminder = ({DateTime at, String text});

abstract class Reminders {
  /// Asks for permission if needed; false if the user said no.
  Future<bool> allowed();

  /// Drops everything planned earlier.
  Future<void> plan(List<Reminder> reminders);
}

class AndroidReminders implements Reminders {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;

  Future<void> _init() => _ready ??= _plugin.initialize(
      settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_reminder')));

  @override
  Future<bool> allowed() async {
    await _init();
    return await _plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission() ??
        false;
  }

  @override
  Future<void> plan(List<Reminder> reminders) async {
    await _init();
    await _plugin.cancelAll();
    for (final (i, r) in reminders.indexed) {
      await _plugin.zonedSchedule(
        id: i + 1,
        title: 'Rada',
        body: r.text,
        // An exact moment, already worked out from the phone's own clock.
        scheduledDate: tz.TZDateTime.from(r.at, tz.UTC),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('daily', 'Daily reminder',
              icon: 'ic_reminder'),
        ),
        // A few minutes late is fine and needs no special permission.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}
