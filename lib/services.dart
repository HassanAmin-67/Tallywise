import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import 'core/brand.dart';
import 'data/database.dart';

/// Opens and saves files through the phone's own file screen, so the app needs
/// no storage permission.
class FileService {
  /// Returns false if the user backed out.
  Future<bool> save(String name, String text, String mimeType) async =>
      await FilePicker.saveFile(
        fileName: name,
        bytes: Uint8List.fromList(utf8.encode(text)),
        mimeType: mimeType,
      ) !=
      null;

  /// Null if the user backed out.
  Future<String?> open() async {
    final file = await FilePicker.pickFile();
    return file == null ? null : utf8.decode(await file.readAsBytes(), allowMalformed: true);
  }
}

final fileServiceProvider = Provider<FileService>((ref) => FileService());

/// A daily nudge to log expenses, and a notice on the day a debt is due.
class ReminderService {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;
  Future<void> _last = Future.value();

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails('reminders', 'Reminders'),
  );

  Future<void> _start() async {
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier));
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_launcher_monochrome'),
      ),
    );
  }

  Future<bool> askPermission() async {
    await (_ready ??= _start());
    return await _plugin
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission() ??
        false;
  }

  /// Replaces all scheduled reminders. [time] is `HH:mm`, or null for none.
  Future<void> sync(String? time, List<DebtSummary> debts) =>
      _last = _last.then((_) => _sync(time, debts)).catchError((Object e) {
        debugPrint('Reminders could not be scheduled: $e');
      });

  Future<void> _sync(String? time, List<DebtSummary> debts) async {
    await (_ready ??= _start());
    await _plugin.cancelAllPendingNotifications();
    if (time == null) return;
    final [hour, minute] = time.split(':').map(int.parse).toList();
    final now = tz.TZDateTime.now(tz.local);
    var next = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    if (!next.isAfter(now)) {
      next = tz.TZDateTime(tz.local, now.year, now.month, now.day + 1, hour, minute);
    }
    // Inexact, because exact alarms need a special permission.
    const mode = AndroidScheduleMode.inexactAllowWhileIdle;
    await _plugin.zonedSchedule(
      id: 0,
      scheduledDate: next,
      notificationDetails: _details,
      androidScheduleMode: mode,
      title: appName,
      body: 'Anything to add from today?',
      matchDateTimeComponents: DateTimeComponents.time,
    );
    for (final d in debts) {
      final due = d.debt.dueAt;
      if (due == null || d.isSettled) continue;
      final at = tz.TZDateTime(tz.local, due.year, due.month, due.day, 9);
      if (!at.isAfter(now)) continue;
      // No name or amount: notifications show on the phone's lock screen.
      await _plugin.zonedSchedule(
        id: d.debt.id,
        scheduledDate: at,
        notificationDetails: _details,
        androidScheduleMode: mode,
        title: appName,
        body: 'You have a debt due today.',
      );
    }
  }
}

final reminderServiceProvider = Provider<ReminderService>((ref) => ReminderService());
