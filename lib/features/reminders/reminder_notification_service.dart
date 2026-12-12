import '../../core/utils/time_format.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../../core/ai/prescription_models.dart';
import '../../app/medicine_display.dart';
import 'dose_tracking.dart';
import 'dose_schedule.dart';
import 'notification_gateway.dart';
import 'reminder_settings_storage.dart';

typedef DoseTakenCallback = Future<void> Function(
  String occurrenceKey,
  DateTime takenAt,
);

class ReminderNotificationService {
  ReminderNotificationService({
    required this.gateway,
    required this.onDoseTaken,
    this.accountUid,
    this.isActive,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final NotificationGateway gateway;
  final DoseTakenCallback onDoseTaken;
  final String? accountUid;
  final bool Function()? isActive;
  bool get _active => isActive?.call() ?? true;
  int _notificationId(String key) => scopedNotificationId(accountUid, key);
  int severeId(String key) => _notificationId('severe:$key');

  final DateTime Function() _clock;
  Future<void>? _initializeFuture;
  final _slotCounts = <String, int>{};
  final _installedIds = <int>{};
  final _dailyIds = <int>{};
  Future<void> _rescheduling = Future.value();

  Future<void> initialize() async {
    try {
      await (_initializeFuture ??= gateway.initialize(_handleAction));
    } on Exception {
      _initializeFuture = null;
      rethrow;
    }
  }

  Future<bool> rescheduleAll({
    required List<PrescriptionMedicine> medicines,
    required Map<String, MedicationReminderSettings> settings,
    required bool enabled,
    required String languageCode,
  }) {
    final job = _rescheduling.then((_) async {
      if (!_active) return false;
      if (!enabled) return _cancelForDisabledReminders();
      await initialize();
      final platform = gateway;
      if (platform is FlutterLocalNotificationGateway) {
        await platform.updateLocalTimezone();
        _dailyIds.addAll(await platform.pendingDailyIds(accountUid));
      }
      final schedules = {
        for (final medicine in medicines)
          medicine:
              settings[medicine.persistenceKey] ??
              MedicationReminderSettings.defaultsFor(medicine),
      };
      final desired = {
        for (final entry in schedules.entries)
          if (entry.value.enabled)
            ..._reminderIds(
              entry.key.persistenceKey,
              entry.value.times.length,
            ).take(entry.value.times.length),
      };
      for (final id in _dailyIds.difference(desired)) {
        await gateway.cancel(id);
        _installedIds.remove(id);
        _dailyIds.remove(id);
      }
      if (desired.isEmpty) return true;
      if (!await gateway.requestPermission() || !_active) return false;
      for (final entry in schedules.entries) {
        if (!_active) return false;
        if (!entry.value.enabled || entry.value.times.isEmpty) continue;
        await _scheduleSlots(entry.key, entry.value.times, languageCode);
      }
      return _active;
    });
    _rescheduling = job.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return job;
  }

  Future<bool> _cancelForDisabledReminders() async {
    await cancelAll();
    return true;
  }

  Future<bool> scheduleMedicine(
    PrescriptionMedicine medicine, {
    required List<String> times,
    required bool enabled,
    int previousCount = 0,
    required String languageCode,
  }) async {
    if (!_active) return false;
    await initialize();
    final count = math.max(
      times.length,
      math.max(previousCount, _slotCounts[medicine.persistenceKey] ?? 0),
    );
    final ids = _reminderIds(medicine.persistenceKey, count);
    _slotCounts[medicine.persistenceKey] = times.length;
    for (final id in ids) {
      await gateway.cancel(id);
    }
    if (!enabled) return true;
    if (times.isEmpty) return true;
    if (!await gateway.requestPermission()) return false;
    await _scheduleSlots(medicine, times, languageCode);
    return _active;
  }

  Future<void> _scheduleSlots(
    PrescriptionMedicine medicine,
    List<String> times,
    String languageCode,
  ) async {
    final ids = _reminderIds(medicine.persistenceKey, times.length);
    for (var index = 0; index < times.length; index++) {
      final parsed = DoseScheduleParser.parseTime(times[index]);
      final now = _clock();
      var scheduledAt = DateTime(
        now.year,
        now.month,
        now.day,
        parsed.hour,
        parsed.minute,
      );
      if (!scheduledAt.isAfter(now)) {
        scheduledAt = DateTime(
          now.year,
          now.month,
          now.day + 1,
          parsed.hour,
          parsed.minute,
        );
      }
      final occurrenceKey = _doseKey(
        medicine.persistenceKey,
        scheduledAt,
        times[index],
      );
      final notification = _buildNotification(
        id: ids[index],
        scheduledAt: scheduledAt,
        medicine: medicine,
        languageCode: languageCode,
        payload: {
          'medicineKey': medicine.persistenceKey,
          'doseKey': occurrenceKey,
          'time': times[index],
          'medicine': medicine.brandName,
          'dosage': medicine.dosage,
          'mealTiming': medicine.mealTiming,
          'notificationId': ids[index],
          'languageCode': languageCode,
        },
      );
      await _scheduleWithFallback(
        notification: notification,
        scheduledAt: scheduledAt,
        repeatsDaily: true,
      );
    }
  }

  Future<bool> scheduleTestNotification({required String languageCode}) async {
    await initialize();
    if (!_active || !await gateway.requestPermission()) return false;
    final now = _clock();
    final notification = ReminderNotification(
      id: _notificationId('wasfa:test'),
      title: languageCode == 'ar'
          ? 'تجربة إشعار من وصفة'
          : 'Wasfa notification test',
      body: languageCode == 'ar'
          ? 'هنفكّرك بمواعيد أدويتك بكل هدوء.'
          : 'We will gently remind you about your medicines.',
      payload: encodeReminderPayload({
        'kind': 'test',
        'accountUid': ?accountUid,
      }),
      actions: const [],
    );
    await _scheduleWithFallback(
      notification: notification,
      scheduledAt: now.add(const Duration(seconds: 5)),
      repeatsDaily: false,
    );
    return _active;
  }

  Future<void> snooze({
    required PrescriptionMedicine medicine,
    required String occurrenceKey,
    required String languageCode,
  }) async {
    await initialize();
    final scheduledAt = _clock().add(const Duration(minutes: 15));
    final notification = _buildNotification(
      id: _notificationId('snooze:$occurrenceKey'),
      scheduledAt: scheduledAt,
      medicine: medicine,
      languageCode: languageCode,
      payload: {
        'medicineKey': medicine.persistenceKey,
        'doseKey': occurrenceKey,
        'time': '',
        'medicine': medicine.brandName,
        'dosage': medicine.dosage,
        'mealTiming': medicine.mealTiming,
        'languageCode': languageCode,
      },
    );
    await _scheduleWithFallback(
      notification: notification,
      scheduledAt: scheduledAt,
      repeatsDaily: false,
    );
  }

  Future<void> _scheduleWithFallback({
    required ReminderNotification notification,
    required DateTime scheduledAt,
    required bool repeatsDaily,
  }) async {
    if (!_active) return;
    final mode = await gateway.canScheduleExactNotifications()
        ? ReminderScheduleMode.exactAllowWhileIdle
        : ReminderScheduleMode.inexactAllowWhileIdle;
    if (!_active) return;
    try {
      await gateway.schedule(
        notification: notification,
        scheduledAt: scheduledAt,
        mode: mode,
        repeatsDaily: repeatsDaily,
      );
    } on PlatformException catch (error) {
      if (!_active) return;
      if (mode != ReminderScheduleMode.exactAllowWhileIdle ||
          error.code != 'exact_alarms_not_permitted') {
        rethrow;
      }
      await gateway.schedule(
        notification: notification,
        scheduledAt: scheduledAt,
        mode: ReminderScheduleMode.inexactAllowWhileIdle,
        repeatsDaily: repeatsDaily,
      );
    }
    if (_active) {
      _installedIds.add(notification.id);
      if (repeatsDaily) _dailyIds.add(notification.id);
    } else {
      await gateway.cancel(notification.id);
    }
  }

  Future<void> cancelDose(String medicineKey, int slot) async {
    await gateway.cancel(_reminderIds(medicineKey)[slot]);
  }

  Future<void> cancelMedicine(
    String medicineKey, {
    int previousCount = 0,
  }) async {
    final count = math.max(previousCount, _slotCounts.remove(medicineKey) ?? 0);
    for (final id in _reminderIds(medicineKey, count)) {
      await gateway.cancel(id);
    }
  }

  Future<void> cancelAll() async {
    final platform = gateway;
    if (platform is FlutterLocalNotificationGateway) {
      await initialize();
      await platform.cancelAll();
    } else {
      for (final id in _installedIds) {
        await gateway.cancel(id);
      }
    }
    _installedIds.clear();
    _dailyIds.clear();
    _slotCounts.clear();
  }

  Future<bool> showSevere(TodayDoseItem dose, String languageCode) async {
    await initialize();
    final platform = gateway;
    if (!_active ||
        (platform is FlutterLocalNotificationGateway &&
            !await platform.canShowSevere())) {
      return false;
    }
    final ar = languageCode == 'ar';
    final name = dose.medicine.brandName;
    final time = ClockDisplay.dateTime(dose.time, isArabic: ar);
    final notice = ReminderNotification(
      id: severeId(dose.key),
      severe: true,
      title: ar ? 'وصفة · متابعة جرعة متأخرة' : 'Wasfa · Overdue dose check-in',
      body: ar
          ? 'لم يُسجّل تناول $name الساعة $time. افتح وصفة للاطمئنان.'
          : 'The $name dose at $time has no record yet. Open Wasfa to check in.',
      payload: encodeReminderPayload({
        'kind': 'severe',
        'doseKey': dose.key,
        'accountUid': ?accountUid,
      }),
      actions: const [],
    );
    if (!_active) return false;
    await gateway.show(notice);
    if (!_active) {
      await gateway.cancel(notice.id);
      return false;
    }
    _installedIds.add(notice.id);
    return true;
  }

  Future<void> _handleAction(ReminderActionEvent event) async {
    if (!_active || event.actionId == null || event.payload == null) return;
    final payload = decodeReminderPayload(event.payload);
    if (payload == null || payload['accountUid'] != accountUid) return;
    final medicineKey = payload['medicineKey'];
    final doseKey = payload['doseKey'];
    final time = payload['time'];
    if (medicineKey is! String || doseKey is! String || time is! String) return;

    final actionTime = _clock();
    final occurrenceKey = actionOccurrenceKey(payload, actionTime);
    if (occurrenceKey == null) return;
    if (event.actionId == 'taken') {
      await onDoseTaken(occurrenceKey, actionTime);
      await gateway.cancel(severeId(occurrenceKey));
    } else if (event.actionId == 'snooze') {
      final medicineName = payload['medicine'];
      final dosage = payload['dosage'];
      final meal = payload['mealTiming'];
      if (medicineName is! String || dosage is! String || meal is! String) {
        return;
      }
      final medicine = PrescriptionMedicine(
        brandName: medicineName,
        activeIngredientGuess: '',
        dosage: dosage,
        frequency: '',
        mealTiming: meal,
        duration: '',
        simpleArabicInstruction: '',
        confidence: 'high',
        uncertainFields: const [],
      );
      await snooze(
        medicine: medicine,
        occurrenceKey: occurrenceKey,
        languageCode: payload['languageCode'] is String
            ? payload['languageCode'] as String
            : 'ar',
      );
    }
  }

  ReminderNotification _buildNotification({
    required int id,
    required DateTime scheduledAt,
    required PrescriptionMedicine medicine,
    required String languageCode,
    required Map<String, Object?> payload,
  }) {
    final isArabic = languageCode == 'ar';
    final time = ClockDisplay.dateTime(scheduledAt, isArabic: isArabic);
    final meal = medicine.mealTiming.trim().isEmpty
        ? ''
        : localizeMedicineFieldValue(medicine.mealTiming, !isArabic);
    final dosage = localizeMedicineFieldValue(medicine.dosage, !isArabic);
    final mealText = meal.isEmpty ? '' : ' • $meal';
    return ReminderNotification(
      id: id,
      title: isArabic
          ? 'ميعاد دواءك: ${medicine.brandName}'
          : 'Time for your medicine: ${medicine.brandName}',
      body: isArabic
          ? 'الجرعة: $dosage$mealText — $time'
          : 'Dose: $dosage$mealText — $time',
      payload: encodeReminderPayload({...payload, 'accountUid': ?accountUid}),
      actions: [
        ReminderAction(id: 'taken', label: isArabic ? 'تم التناول' : 'Taken'),
        ReminderAction(
          id: 'snooze',
          label: isArabic ? 'تأجيل 15 دقيقة' : 'Snooze 15 min',
        ),
      ],
    );
  }

  List<int> _reminderIds(String medicineKey, [int count = 0]) => List.generate(
    math.max(16, count),
    (slot) =>
        _notificationId('$medicineKey|${slot.toString().padLeft(2, '0')}'),
  );

  static String _doseKey(String medicineKey, DateTime date, String time) =>
      '$medicineKey|${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}|$time';
}
