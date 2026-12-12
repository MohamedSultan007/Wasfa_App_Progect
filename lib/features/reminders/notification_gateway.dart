import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../core/storage/account_store.dart';
import '../../core/utils/time_format.dart';
import '../../app/medicine_display.dart';
import '../../core/storage/local_key_value_store.dart';
import 'dose_tracking.dart';

import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as timezone_data;
import 'package:timezone/timezone.dart' as timezone;

enum ReminderScheduleMode { exactAllowWhileIdle, inexactAllowWhileIdle }

class ReminderAction {
  const ReminderAction({
    required this.id,
    required this.label,
    this.cancelNotification = true,
  });

  final String id;
  final String label;
  final bool cancelNotification;
}

class ReminderActionEvent {
  const ReminderActionEvent({required this.actionId, required this.payload});

  final String? actionId;
  final String? payload;
}

class ReminderNotification {
  const ReminderNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.payload,
    required this.actions,
    this.severe = false,
  });

  final int id;
  final String title;
  final String body;
  final String payload;
  final List<ReminderAction> actions;
  final bool severe;
}

abstract interface class NotificationGateway {
  Future<void> initialize(ValueChanged<ReminderActionEvent> onAction);
  Future<bool> requestPermission();
  Future<bool> canScheduleExactNotifications();
  Future<void> schedule({
    required ReminderNotification notification,
    required DateTime scheduledAt,
    required ReminderScheduleMode mode,
    required bool repeatsDaily,
  });
  Future<void> show(ReminderNotification notification);
  Future<void> cancel(int id);
}

class FlutterLocalNotificationGateway implements NotificationGateway {
  FlutterLocalNotificationGateway({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  static const _medicationChannel = 'wasfa_medication_reminders';
  static const _severeChannel = 'wasfa_severe_delays';
  Future<void>? _initializing;
  ValueChanged<ReminderActionEvent>? _onAction;

  @override
  Future<void> initialize(ValueChanged<ReminderActionEvent> onAction) async {
    _onAction = onAction;
    try {
      await (_initializing ??= _initialize());
    } on Exception {
      _initializing = null;
      rethrow;
    }
  }

  Future<void> updateLocalTimezone() async {
    timezone_data.initializeTimeZones();
    try {
      final localTimezone = await FlutterTimezone.getLocalTimezone();
      timezone.setLocalLocation(timezone.getLocation(localTimezone.identifier));
    } on Exception {
      final offset = DateTime.now().timeZoneOffset;
      final minutes = offset.inMinutes.abs();
      final sign = offset.isNegative ? '-' : '+';
      final name =
          'UTC$sign${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
      timezone.setLocalLocation(
        timezone.Location(name, const [], const [], [
          timezone.TimeZone(
            offset.inMilliseconds,
            isDst: false,
            abbreviation: name,
          ),
        ]),
      );
    }
  }

  Future<void> _initialize() async {
    await updateLocalTimezone();
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_wasfa'),
        iOS: DarwinInitializationSettings(),
      ),
      onDidReceiveNotificationResponse: (response) {
        _onAction?.call(
          ReminderActionEvent(
            actionId: response.actionId,
            payload: response.payload,
          ),
        );
      },
      onDidReceiveBackgroundNotificationResponse: notificationActionBackground,
    );
  }

  @override
  Future<bool> requestPermission() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      final granted =
          await android.areNotificationsEnabled() == true ||
          await android.requestNotificationsPermission() == true;
      return granted && await _channelEnabled(android, _medicationChannel);
    }
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      return await ios.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          false;
    }
    return false;
  }

  Future<bool> canShowSevere() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return android == null ||
        (await android.areNotificationsEnabled() == true &&
            await _channelEnabled(android, _severeChannel));
  }

  Future<bool> _channelEnabled(
    AndroidFlutterLocalNotificationsPlugin android,
    String id,
  ) async {
    final channels = await android.getNotificationChannels();
    return channels?.every(
          (channel) =>
              channel.id != id || channel.importance != Importance.none,
        ) ??
        true;
  }

  @override
  Future<bool> canScheduleExactNotifications() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return true;
    return await android.canScheduleExactNotifications() ?? false;
  }

  @override
  Future<void> schedule({
    required ReminderNotification notification,
    required DateTime scheduledAt,
    required ReminderScheduleMode mode,
    required bool repeatsDaily,
  }) async {
    final androidMode = switch (mode) {
      ReminderScheduleMode.exactAllowWhileIdle =>
        AndroidScheduleMode.exactAllowWhileIdle,
      ReminderScheduleMode.inexactAllowWhileIdle =>
        AndroidScheduleMode.inexactAllowWhileIdle,
    };
    final zone = timezone.local;
    final at = repeatsDaily
        ? timezone.TZDateTime(
            zone,
            scheduledAt.year,
            scheduledAt.month,
            scheduledAt.day,
            scheduledAt.hour,
            scheduledAt.minute,
          )
        : timezone.TZDateTime.from(scheduledAt, zone);
    await _plugin.zonedSchedule(
      notification.id,
      notification.title,
      notification.body,
      at,
      _details(notification),
      androidScheduleMode: androidMode,
      matchDateTimeComponents: repeatsDaily ? DateTimeComponents.time : null,
      payload: notification.payload,
    );
  }

  @override
  Future<void> show(ReminderNotification notification) => _plugin.show(
    notification.id,
    notification.title,
    notification.body,
    _details(notification),
    payload: notification.payload,
  );

  @override
  Future<void> cancel(int id) => _plugin.cancel(id);

  Future<void> cancelAll() => _plugin.cancelAll();

  Future<Set<int>> pendingDailyIds(String? uid) async => {
    for (final request in await _plugin.pendingNotificationRequests())
      if (decodeReminderPayload(request.payload) case final payload?)
        if (payload['notificationId'] == request.id &&
            payload['accountUid'] == uid)
          request.id,
  };

  NotificationDetails _details(ReminderNotification notification) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        notification.severe ? _severeChannel : _medicationChannel,
        notification.severe ? 'Caregiver follow-up' : 'Medication reminders',
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        icon: 'ic_stat_wasfa',
        actions: [
          for (final action in notification.actions)
            AndroidNotificationAction(
              action.id,
              action.label,
              cancelNotification: action.cancelNotification,
            ),
        ],
      ),
      iOS: const DarwinNotificationDetails(),
    );
  }
}

class NoopNotificationGateway implements NotificationGateway {
  const NoopNotificationGateway();

  @override
  Future<bool> canScheduleExactNotifications() async => false;

  @override
  Future<void> cancel(int id) async {}

  @override
  Future<void> initialize(ValueChanged<ReminderActionEvent> onAction) async {}

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> schedule({
    required ReminderNotification notification,
    required DateTime scheduledAt,
    required ReminderScheduleMode mode,
    required bool repeatsDaily,
  }) async {}

  @override
  Future<void> show(ReminderNotification notification) async {}
}

String encodeReminderPayload(Map<String, Object?> values) => jsonEncode(values);

Map<String, dynamic>? decodeReminderPayload(String? value) {
  if (value == null || value.isEmpty) return null;
  try {
    final decoded = jsonDecode(value);
    return decoded is Map<String, dynamic> ? decoded : null;
  } on FormatException {
    return null;
  }
}

@pragma('vm:entry-point')
Future<void> notificationActionBackground(NotificationResponse response) async {
  final payload = decodeReminderPayload(response.payload);
  if (payload == null) return;
  final root = SharedPreferencesLocalKeyValueStore();
  final uid = payload['accountUid'] as String?;
  final active = await root.read(activeAccountKey);
  if (uid == null ? active != null && active != guestAccount : active != uid) {
    return;
  }
  if (response.actionId == 'taken') {
    final now = DateTime.now();
    final key = actionOccurrenceKey(payload, now);
    if (key == null) return;
    final account = uid == null
        ? null
        : AccountStore(root: root, uid: uid, cloud: null);
    try {
      if (await root.read(activeAccountKey) != active) return;
      await DoseAdherenceStore(store: account ?? root).markTaken(key, at: now);
      await FlutterLocalNotificationsPlugin().cancel(
        scopedNotificationId(uid, 'severe:$key'),
      );
    } finally {
      account?.close();
    }
  } else if (response.actionId == 'snooze') {
    await FlutterLocalNotificationGateway().updateLocalTimezone();
    final medicineName = payload['medicine'];
    final dosage = payload['dosage'];
    final mealTiming = payload['mealTiming'];
    final languageCode = payload['languageCode'] is String
        ? payload['languageCode'] as String
        : 'ar';
    if (medicineName is! String || dosage is! String || mealTiming is! String) {
      return;
    }
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_wasfa'),
      ),
    );
    final isArabic = languageCode == 'ar';
    final scheduledAt = timezone.TZDateTime.now(timezone.local)
        .add(const Duration(minutes: 15));
    final time = ClockDisplay.dateTime(scheduledAt, isArabic: isArabic);
    final doseText = localizeMedicineFieldValue(dosage, !isArabic);
    final mealText = localizeMedicineFieldValue(mealTiming, !isArabic);
    if (await root.read(activeAccountKey) != active) return;
    await plugin.zonedSchedule(
      scopedNotificationId(
        uid,
        'snooze:${actionOccurrenceKey(payload, DateTime.now())}',
      ),
      isArabic
          ? 'ميعاد دواءك: $medicineName'
          : 'Medicine reminder: $medicineName',
      isArabic
          ? 'الجرعة: $doseText • $mealText — $time'
          : 'Dose: $doseText • $mealText — $time',
      scheduledAt,
      NotificationDetails(
        android: AndroidNotificationDetails(
          'wasfa_medication_reminders',
          isArabic ? 'تذكيرات الأدوية' : 'Medication reminders',
          channelDescription: 'Gentle reminders for scheduled medicines',
          importance: Importance.high,
          priority: Priority.high,
          icon: 'ic_stat_wasfa',
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: response.payload,
    );
  }
}

int scopedNotificationId(String? uid, String value) =>
    notificationStableId(uid == null ? value : '$uid:$value');

int notificationStableId(String value) {
  var hash = 0x811c9dc5;
  for (final unit in value.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

String? actionOccurrenceKey(Map<String, dynamic> payload, DateTime now) {
  final time = payload['time'];
  final medicineKey = payload['medicineKey'];
  if (time is! String || medicineKey is! String) return null;
  if (time.isEmpty) return payload['doseKey'] as String?;
  final parts = time.split(':');
  if (parts.length != 2) return null;
  final hour = int.tryParse(parts.first);
  final minute = int.tryParse(parts.last);
  if (hour == null || minute == null || hour > 23 || minute > 59) return null;
  final today = DateTime(now.year, now.month, now.day, hour, minute);
  final day = today.isAfter(now)
      ? DateTime(now.year, now.month, now.day - 1)
      : today;
  return DoseTracking.doseOccurrenceKey(medicineKey, day, time);
}
