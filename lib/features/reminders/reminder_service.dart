import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/utils/on_web.dart';
import '../../core/l10n/l10n.dart';
import 'reminders.dart';

/// Shows notifications on the phone. Tests use their own.
abstract class ReminderNotifier {
  /// Whether the phone lets the app show notifications.
  Future<bool> allowed();

  /// Asks the person for permission; true when they said yes.
  Future<bool> ask();

  /// Replaces everything planned with [notes].
  Future<void> plan(List<ReminderNote> notes);

  Future<void> showNow(ReminderNote note);

  /// Whether the app was opened by tapping a notification. [onTap] runs
  /// for taps from now on.
  Future<bool> start(VoidCallback onTap);
}

class PhoneNotifier implements ReminderNotifier {
  /// Planned notes get 100, 101, …; "show now" gets 99.
  static const _firstId = 100;

  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;
  VoidCallback? _onTap;
  bool _started = false;

  Future<void> _init() => _ready ??= _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_reminder'),
          // Permission is asked when reminders are turned on.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: (_) => _onTap?.call(),
      );

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  IOSFlutterLocalNotificationsPlugin? get _ios =>
      _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();

  @override
  Future<bool> allowed() async {
    await _init();
    final android = _android;
    if (android != null) return await android.areNotificationsEnabled() ?? true;
    return (await _ios?.checkPermissions())?.isEnabled ?? true;
  }

  @override
  Future<bool> ask() async {
    await _init();
    final android = _android;
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    return await _ios?.requestPermissions(alert: true, sound: true) ?? false;
  }

  NotificationDetails _details(ReminderNote note) => NotificationDetails(
        android: AndroidNotificationDetails(
          'daily_reminder',
          tr('Daily reminder'),
          channelDescription:
              tr('Debts, stock and expiry dates, once a day'),
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: BigTextStyleInformation(note.lines.join('\n')),
        ),
        iOS: const DarwinNotificationDetails(),
      );

  @override
  Future<void> plan(List<ReminderNote> notes) async {
    await _init();
    await _plugin.cancelAllPendingNotifications();
    for (final (i, note) in notes.indexed) {
      await _plugin.zonedSchedule(
        id: _firstId + i,
        title: note.title,
        body: note.lines.join('\n'),
        // The same moment in UTC, so no time zone data is needed.
        scheduledDate: tz.TZDateTime.from(note.at, tz.UTC),
        notificationDetails: _details(note),
        // May come some minutes late; exact alarms need a permission
        // meant for alarm clocks.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  @override
  Future<void> showNow(ReminderNote note) async {
    await _init();
    await _plugin.show(
      id: _firstId - 1,
      title: note.title,
      body: note.lines.join('\n'),
      notificationDetails: _details(note),
    );
  }

  @override
  Future<bool> start(VoidCallback onTap) async {
    _onTap = onTap;
    await _init();
    // Asked again after switching business: the tap was handled already.
    if (_started) return false;
    _started = true;
    final launch = await _plugin.getNotificationAppLaunchDetails();
    return launch?.didNotificationLaunchApp ?? false;
  }
}

/// Plans the daily reminder. A phone can't run the app each morning to see
/// what has changed, so the next [daysAhead] days are written in advance
/// and replaced whenever the app is open and something changes.
abstract final class ReminderService {
  static const daysAhead = 14;

  static ReminderNotifier notifier = PhoneNotifier();

  /// Clock (replaced in tests).
  static DateTime Function() now = DateTime.now;

  static List<ReminderNote>? _planned;

  /// Another business is open: what was planned is about the old one.
  static void forget() => _planned = null;

  @visibleForTesting
  static void reset() => _planned = null;

  /// The notes for the coming days.
  static List<ReminderNote> notes(
      ReminderData data, ReminderSettings settings, DateTime now) {
    if (!settings.on) return const [];
    return [
      for (var i = 0; i <= daysAhead; i++)
        if (DateTime(now.year, now.month, now.day + i, settings.hour,
                settings.minute)
            case final DateTime at when at.isAfter(now))
          ReminderNote.of(at, data.on(at, settings)),
    ].nonNulls.take(daysAhead).toList();
  }

  /// Plans again from what is known now. Never throws: a phone that can't
  /// show notifications shouldn't stop the shop.
  static Future<void> refresh(ReminderData data) async {
    // A closed browser can't show anything, nor can Windows yet: the list
    // in the app is it.
    if (onComputer) return;
    final settings = ReminderSettings.current;
    final next = notes(data, settings, now());
    final planned = _planned;
    if (planned == null ? false : listEquals(planned, next)) return;
    try {
      await notifier.plan(next);
      _planned = next;
    } catch (e) {
      debugPrint('Reminders not planned: $e');
    }
  }
}
