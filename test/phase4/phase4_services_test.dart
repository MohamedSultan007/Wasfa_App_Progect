import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasfa/core/ai/prescription_models.dart';
import 'package:wasfa/core/storage/local_key_value_store.dart';
import 'package:wasfa/features/auth/auth_service.dart';
import 'package:wasfa/features/family/auto_whatsapp_escalation_service.dart';
import 'package:wasfa/features/family/escalation_monitor.dart';
import 'package:wasfa/features/family/family_contacts_storage.dart';
import 'package:wasfa/features/family/family_share_service.dart';
import 'package:wasfa/features/medicines/medicine_storage.dart';
import 'package:wasfa/features/reminders/dose_schedule.dart';
import 'package:wasfa/features/reminders/dose_tracking.dart';
import 'package:wasfa/features/reminders/notification_gateway.dart';
import 'package:wasfa/features/reminders/reminder_notification_service.dart';
import 'package:wasfa/features/reminders/reminder_settings_storage.dart';

void main() {
  test('manual escalation resends real overdue doses and keeps automatic receipts', () async {
    final store = _MemoryKeyValueStore();
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('accepted', 200);
    });
    addTearDown(client.close);
    final service = AutoWhatsAppEscalationService(store: store, client: client);
    final monitor = EscalationMonitor(
      service: service,
      notifications: ReminderNotificationService(
        gateway: const NoopNotificationGateway(), onDoseTaken: (_, _) async {},
      ),
    );
    const user = WasfaUser(displayName: 'Nora Amin', email: null, isGuest: false);
    const contact = FamilyContact(name: 'Caregiver', phone: '01012345678', isPrimary: true);
    const configuration = AutoEscalationSettings(
      enabled: true, thresholdMinutes: 90, caregiverPhone: '201012345678',
      webhook: 'https://example.test/alert',
    );
    final now = DateTime(2026, 12, 11, 11);
    final medicines = [
      for (final name in ['Pantoprazole', 'Primperan', 'Skipped medicine', 'Upcoming medicine'])
        _medicine().copyWith(brandName: name),
    ];
    const times = ['09:00', '10:25', '08:00', '12:00'];
    final schedules = {
      for (final (i, medicine) in medicines.indexed)
        medicine.persistenceKey: MedicationReminderSettings(enabled: true, times: [times[i]]),
    };
    final history = DoseAdherenceStore(store: store);
    String key(int i) => DoseTracking.doseOccurrenceKey(medicines[i].persistenceKey, now, times[i]);
    await history.markSkipped(key(2), at: now);
    Future<Map<String, EscalationReceipt>> auto() async => monitor.refresh(
      configuration: configuration, globalEnabled: true, medicines: medicines,
      schedules: schedules, records: await history.load(today: now), takenKeys: const {},
      now: now, user: user, contact: contact, languageCode: 'en', showLocalNotice: false,
    );
    Future<EscalationReceipt?> sendManually() async => monitor.simulate(
      configuration: configuration, contact: contact, user: user, languageCode: 'en',
      now: now, medicines: medicines, schedules: schedules, records: await history.load(today: now),
    );
    String text(http.Request request) => jsonDecode(request.body)['text'] as String;

    await auto();
    final receipt = await service.receipt(key(0));
    expect(receipt?.result, AlertResult.accepted);
    expect(requests, hasLength(1));
    for (var attempt = 0; attempt < 2; attempt++) {
      expect((await sendManually())?.result, AlertResult.accepted);
      final message = text(requests.last);
      for (final content in ['Nora Amin', 'Pantoprazole', 'Primperan', '9:00 AM', '10:25 AM', '35 min']) {
        expect(message, contains(content));
      }
      for (final omitted in ['simulation', 'Skipped medicine', 'Upcoming medicine']) {
        expect(message, isNot(contains(omitted)));
      }
    }
    expect(requests.map((request) => request.headers['idempotency-key']).toSet(), hasLength(3));
    expect(await service.receipt(key(0)), receipt);
    expect(await service.receipt(key(1)), isNull);
    await auto();
    expect(requests, hasLength(3));

    await history.markTaken(key(0), at: now);
    await history.markTaken(key(1), at: now);
    expect((await sendManually())?.result, AlertResult.accepted);
    expect(requests, hasLength(4));
    expect(text(requests.last), startsWith('Wasfa simulation. There are no overdue doses right now.'));
    expect(text(requests.last), contains('Nora Amin'));
  });

  test('monitor sends one automatic alert per dose and logs a separate demo', () async {
    final store = _MemoryKeyValueStore();
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('accepted', 200);
    });
    addTearDown(client.close);
    final service = AutoWhatsAppEscalationService(store: store, client: client);
    final monitor = EscalationMonitor(
      service: service,
      notifications: ReminderNotificationService(
        gateway: const NoopNotificationGateway(),
        onDoseTaken: (_, _) async {},
      ),
    );
    const user = WasfaUser(displayName: 'Nora', email: null, isGuest: false);
    const contact = FamilyContact(name: 'Caregiver', phone: '01012345678', isPrimary: true);
    const configuration = AutoEscalationSettings(
      enabled: true,
      caregiverPhone: '201012345678',
      webhook: 'https://example.test/alert',
    );
    final now = DateTime(2026, 12, 11, 11);
    Future<Map<String, EscalationReceipt>> refresh() => monitor.refresh(
      configuration: configuration,
      globalEnabled: true,
      medicines: [_medicine()],
      schedules: const {},
      records: const [],
      takenKeys: const {},
      now: now,
      user: user,
      contact: contact,
      languageCode: 'en',
    );
    expect((await refresh()).values.single.result, AlertResult.accepted);
    expect((await refresh()).values.single.result, AlertResult.accepted);
    expect(requests, hasLength(1));
    expect(requests.single.method, 'POST');
    expect(jsonDecode(requests.single.body)['text'], contains('Nora'));
    final demo = await monitor.simulate(
      configuration: configuration,
      contact: contact,
      user: user,
      languageCode: 'en',
      now: now,
    );
    expect(demo?.result, AlertResult.accepted);
    expect(requests, hasLength(2));
    expect(jsonDecode(requests.last.body)['text'], startsWith('Wasfa simulation.'));
    expect(requests.last.headers['idempotency-key'], isNot(requests.first.headers['idempotency-key']));
  });

  test('overdue notices survive monitor recreation and respect the cooldown and dose status', () async {
    final store = _MemoryKeyValueStore();
    final gateway = _MemoryNotificationGateway();
    final medicine = _medicine();
    final key = medicine.persistenceKey;
    final history = DoseAdherenceStore(store: store);
    final day = DateTime(2026, 12, 11, 14);
    String occurrence(String time, [DateTime? on]) =>
        DoseTracking.doseOccurrenceKey(key, on ?? day, time);

    await history.markTaken(occurrence('08:00'), at: day);
    await history.markSkipped(occurrence('09:00'), at: day);
    await store.write('wasfa.severeAlarms.v1', jsonEncode({
      occurrence('09:45'): '${day.subtract(const Duration(minutes: 5)).millisecondsSinceEpoch}-en',
    }));

    Future<void> check(DateTime now, {String language = 'en'}) async {
      final service = AutoWhatsAppEscalationService(store: store);
      try {
        await EscalationMonitor(
          service: service,
          notifications: ReminderNotificationService(
            gateway: gateway,
            onDoseTaken: (_, _) async {},
          ),
        ).refresh(
          configuration: const AutoEscalationSettings(enabled: true),
          globalEnabled: true,
          medicines: [medicine],
          schedules: {
            key: const MedicationReminderSettings(
              enabled: true,
              times: ['08:00', '09:00', '09:45', '10:00', '10:30'],
            ),
          },
          records: await history.load(today: now),
          takenKeys: const {},
          now: now,
          user: const WasfaUser(displayName: 'Nora', email: null, isGuest: false),
          contact: null,
          languageCode: language,
        );
      } finally {
        service.close();
      }
    }

    await Future.wait([check(day), check(day, language: 'ar')]);
    await check(day.add(const Duration(seconds: 59)));
    expect(gateway.shown.map((notification) => notification.id), [
      notificationStableId('severe:${occurrence('10:00')}'),
    ]);
    await check(day.add(const Duration(minutes: 1)));
    await check(day.add(const Duration(minutes: 2)), language: 'ar');
    expect(gateway.shown.map((notification) => notification.id), [
      notificationStableId('severe:${occurrence('10:00')}'),
      notificationStableId('severe:${occurrence('10:30')}'),
    ]);
    final id = Uri.encodeComponent(key);
    expect(store.values.keys, contains('local_overdue_notified:$id:2026-12-11:10:00'));
    expect(store.values.keys, isNot(contains('local_overdue_notified:$id:2026-12-11:09:00')));
    expect(gateway.schedules, isEmpty);
    expect(gateway.cancelled, contains(notificationStableId('severe:${occurrence('09:45')}')));
    expect(await store.read('wasfa.severeAlarms.v1'), isNull);

    final tomorrow = day.add(const Duration(days: 1));
    await check(tomorrow);
    expect(gateway.shown.last.id, notificationStableId('severe:${occurrence('08:00', tomorrow)}'));
  });

  group('DoseScheduleParser', () {
    test('maps Arabic once daily and morning schedules to 09:00', () {
      expect(DoseScheduleParser.parse('مرة يومياً').formattedTimes, ['09:00']);
      expect(DoseScheduleParser.parse('صباحاً').formattedTimes, ['09:00']);
    });

    test('maps English once daily to 09:00', () {
      expect(DoseScheduleParser.parse('once daily').formattedTimes, ['09:00']);
    });

    test('maps Arabic and English twice daily schedules', () {
      expect(DoseScheduleParser.parse('مرتين يومياً').formattedTimes, [
        '09:00',
        '21:00',
      ]);
      expect(DoseScheduleParser.parse('BID').formattedTimes, [
        '09:00',
        '21:00',
      ]);
    });

    test(
      'maps three doses and every eight hours to practical waking times',
      () {
        expect(DoseScheduleParser.parse('3 مرات يومياً').formattedTimes, [
          '08:00',
          '14:00',
          '21:00',
        ]);
        expect(DoseScheduleParser.parse('every 8 hours').formattedTimes, [
          '08:00',
          '14:00',
          '21:00',
        ]);
        expect(DoseScheduleParser.parse('TID').formattedTimes, [
          '08:00',
          '14:00',
          '21:00',
        ]);
      },
    );

    test('maps four doses and six-hour intervals', () {
      expect(DoseScheduleParser.parse('4 مرات يومياً').formattedTimes, [
        '07:00',
        '13:00',
        '19:00',
        '00:00',
      ]);
      expect(DoseScheduleParser.parse('QID').formattedTimes.length, 4);
    });

    test(
      'bedtime is prioritized and unknown schedules require confirmation',
      () {
        expect(DoseScheduleParser.parse('قبل النوم').formattedTimes, ['22:00']);
        expect(DoseScheduleParser.parse('bedtime').formattedTimes, ['22:00']);
        final unknown = DoseScheduleParser.parse('غير مقروء');
        expect(unknown.formattedTimes, ['09:00']);
        expect(unknown.requiresConfirmation, isTrue);
        expect(
          DoseScheduleParser.parse('Unreadable').requiresConfirmation,
          isTrue,
        );
      },
    );
  });

  group('ReminderNotificationService', () {
    late _MemoryNotificationGateway gateway;
    late DateTime now;
    late List<(String, DateTime)> taken;
    late ReminderNotificationService service;

    setUp(() {
      gateway = _MemoryNotificationGateway();
      now = DateTime(2026, 12, 11, 8);
      taken = [];
      service = ReminderNotificationService(
        gateway: gateway,
        onDoseTaken: (key, at) async => taken.add((key, at)),
        clock: () => now,
      );
    });

    test(
      'schedules a daily localized medication reminder with actions',
      () async {
        await service.scheduleMedicine(
          _medicine(),
          times: const ['09:00', '21:00'],
          enabled: true,
          languageCode: 'ar',
        );

        expect(gateway.schedules, hasLength(2));
        expect(gateway.schedules.first.scheduledAt, DateTime(2026, 12, 11, 9));
        expect(gateway.schedules.first.repeatsDaily, isTrue);
        expect(
          gateway.schedules.first.notification.title,
          'ميعاد دواءك: دواء تجريبي',
        );
        expect(
          gateway.schedules.first.notification.body,
          'الجرعة: قرص واحد • بعد الأكل — 9:00 ص',
        );
        expect(
          gateway.schedules.first.notification.actions.map(
            (action) => action.id,
          ),
          ['taken', 'snooze'],
        );
      },
    );

    test(
      'uses the inexact mode when exact alarm permission is unavailable',
      () async {
        gateway.exactAllowed = false;
        await service.scheduleMedicine(
          _medicine(),
          times: const ['09:00'],
          enabled: true,
          languageCode: 'en',
        );
        expect(
          gateway.schedules.single.mode,
          ReminderScheduleMode.inexactAllowWhileIdle,
        );
      },
    );

    test('retries exact-alarm platform failure in inexact mode', () async {
      gateway.failExactOnce = true;
      await service.scheduleMedicine(
        _medicine(),
        times: const ['09:00'],
        enabled: true,
        languageCode: 'en',
      );
      expect(gateway.schedules, hasLength(1));
      expect(gateway.attemptedModes, [
        ReminderScheduleMode.exactAllowWhileIdle,
        ReminderScheduleMode.inexactAllowWhileIdle,
      ]);
    });

    test('does not schedule when notification permission is denied', () async {
      gateway.permissionGranted = false;
      await service.scheduleMedicine(
        _medicine(),
        times: const ['09:00'],
        enabled: true,
        languageCode: 'ar',
      );
      expect(gateway.schedules, isEmpty);
    });

    test('test reminder is scheduled five seconds ahead', () async {
      await service.scheduleTestNotification(languageCode: 'ar');
      expect(
        gateway.schedules.single.scheduledAt,
        now.add(const Duration(seconds: 5)),
      );
      expect(gateway.schedules.single.repeatsDaily, isFalse);
    });

    test(
      'snooze action schedules one reminder fifteen minutes later',
      () async {
        await service.scheduleMedicine(
          _medicine(),
          times: const ['09:00'],
          enabled: true,
          languageCode: 'ar',
        );
        final first = gateway.schedules.single.notification;
        await gateway.dispatch(
          ReminderActionEvent(actionId: 'snooze', payload: first.payload),
        );
        expect(gateway.schedules, hasLength(2));
        expect(
          gateway.schedules.last.scheduledAt,
          now.add(const Duration(minutes: 15)),
        );
        expect(gateway.schedules.last.repeatsDaily, isFalse);
      },
    );

    test(
      'taken action records the dose and closes its active notification',
      () async {
        await service.scheduleMedicine(
          _medicine(),
          times: const ['09:00'],
          enabled: true,
          languageCode: 'ar',
        );
        final scheduled = gateway.schedules.single.notification;
        await gateway.dispatch(
          ReminderActionEvent(actionId: 'taken', payload: scheduled.payload),
        );
        expect(taken, hasLength(1));
        expect(taken.single.$2, now);
        expect(
          gateway.schedules.single.notification.actions.every(
            (action) => action.cancelNotification,
          ),
          isTrue,
        );
      },
    );
  });

  group('DoseTracking', () {
    test('creates separately sorted dose items and marks doses overdue after grace', () {
      final medicine = _medicine(frequency: '3 مرات يومياً');
      final today = DateTime(2026, 12, 11);
      final items = DoseTracking.forDay(
        medicines: [medicine],
        settings: const {},
        records: const [],
        day: today,
        now: DateTime(2026, 12, 11, 15),
      );
      expect(items.map((item) => item.time.hour), [8, 14, 21]);
      expect(items.map((item) => item.status), [
        DoseStatus.overdue,
        DoseStatus.overdue,
        DoseStatus.upcoming,
      ]);
    });

    test(
      'records and restores recent doses without changing legacy medicine JSON',
      () async {
        final store = _MemoryKeyValueStore();
        final medicineStorage = SharedPreferencesMedicineStorage(store: store);
        await medicineStorage.saveMedicines([_medicine()]);
        await medicineStorage.saveTakenKeys({'old-medicine-key'});

        final reminders = ReminderSettingsStorage(store: store);
        final savedSettings = {
          _medicine().persistenceKey: const MedicationReminderSettings(
            enabled: true,
            times: ['09:00', '21:00'],
          ),
        };
        await reminders.save(savedSettings);
        final history = DoseAdherenceStore(store: store);
        final now = DateTime.now();
        final at = DateTime(now.year, now.month, now.day, 9, 3);
        await history.markTaken('dose-key', at: at, today: at);

        expect((await medicineStorage.load(today: at)).medicines, hasLength(1));
        expect((await medicineStorage.load(today: at)).takenKeys, {
          'old-medicine-key',
        });
        expect((await reminders.load()).values.single.times, [
          '09:00',
          '21:00',
        ]);
        expect((await history.load(today: at)).single.takenAt, at);
      },
    );

    test('calculates true weekly scheduled-to-taken ratio', () {
      final medicine = _medicine(frequency: 'twice daily');
      final settings = {
        medicine.persistenceKey: const MedicationReminderSettings(
          enabled: true,
          times: ['09:00', '21:00'],
        ),
      };
      final today = DateTime(2026, 12, 11);
      final records = [
        for (var day = 5; day <= 6; day++)
          DoseRecord(
            date: today.subtract(Duration(days: day)),
            doseKey: DoseTracking.doseOccurrenceKey(
              medicine.persistenceKey,
              today.subtract(Duration(days: day)),
              '09:00',
            ),
            takenAt: today
                .subtract(Duration(days: day))
                .add(const Duration(hours: 9)),
          ),
      ];
      final adherence = WeeklyAdherence.calculate(
        medicines: [medicine],
        settings: settings,
        records: records,
        today: today,
      );
      expect(adherence.scheduled, 14);
      expect(adherence.taken, 2);
      expect(adherence.ratio, closeTo(2 / 14, 0.0001));
      expect(adherence.dailyRatios, hasLength(7));
    });

    test('calculates Arabic and English course durations', () {
      final medicine = _medicine(duration: '7 أيام');
      final progress = CourseProgress.fromMedicine(
        medicine,
        startDate: DateTime(2026, 12, 10),
        today: DateTime(2026, 12, 11),
      );
      expect(progress?.currentDay, 2);
      expect(progress?.totalDays, 7);
      expect(
        CourseProgress.fromMedicine(
          _medicine(duration: '10 days'),
          startDate: DateTime(2026, 12, 1),
          today: DateTime(2026, 12, 3),
        )?.currentDay,
        3,
      );
      expect(
        CourseProgress.fromMedicine(
          _medicine(duration: 'أسبوع'),
          startDate: DateTime(2026, 12, 11),
          today: DateTime(2026, 12, 11),
        )?.totalDays,
        7,
      );
    });
  });

  group('Family sharing', () {
    test('normalizes valid Egyptian mobiles and rejects invalid ones', () {
      expect(
        FamilyShareService.normalizeEgyptianMobile('01012345678'),
        '201012345678',
      );
      expect(
        FamilyShareService.normalizeEgyptianMobile('+20 10 1234 5678'),
        '201012345678',
      );
      expect(FamilyShareService.normalizeEgyptianMobile('02012345678'), isNull);
    });

    test(
      'builds medication and missed-dose messages with requested details',
      () {
        final medicine = _medicine();
        final summary = FamilyShareService.medicationSummary(
          patientName: 'منى',
          medicines: [medicine],
          dailyAdherence: 0.5,
          weeklyAdherence: 0.75,
          activeInteractionAlerts: const ['تنبيه تداخل'],
          languageCode: 'ar',
          scheduleByMedicine: {
            medicine.persistenceKey: const ['09:00', '21:00'],
          },
        );
        expect(summary, contains('منى'));
        expect(summary, contains('دواء تجريبي'));
        expect(summary, contains('9:00 ص، 9:00 م'));
        expect(summary, contains('50%'));
        expect(summary, contains('75%'));
        expect(summary, contains('تنبيه تداخل'));
        expect(
          FamilyShareService.missedDoseMessage(
            patientName: 'منى',
            medicineName: 'دواء تجريبي',
            scheduledAt: DateTime(2026, 12, 11, 9),
            languageCode: 'ar',
          ),
          contains('الساعة 9:00 ص'),
        );
      },
    );

    test('falls back from WhatsApp to share and then clipboard', () async {
      final gateway = _MemoryFamilyShareGateway()
        ..whatsAppAvailable = false
        ..shareAvailable = false;
      final service = FamilyShareService(gateway: gateway);
      await service.sendSummary(
        contact: const FamilyContact(name: 'منى', phone: '01012345678'),
        message: 'ملخص الأدوية',
      );
      expect(gateway.openedPhone, '201012345678');
      expect(gateway.sharedMessage, 'ملخص الأدوية');
      expect(gateway.copiedMessage, 'ملخص الأدوية');
    });

    test(
      'contact and care-profile storage round-trip including old contacts',
      () async {
        final store = _MemoryKeyValueStore();
        final contacts = SharedPreferencesFamilyContactsStorage(store: store);
        await store.write(
          'wasfa.familyContacts.v1',
          '[{"name":"منى","phone":"01012345678"}]',
        );
        expect((await contacts.load()).single.isPrimary, isFalse);

        await contacts.save([
          const FamilyContact(
            name: 'منى',
            phone: '01012345678',
            relationship: 'ابنتي',
            isPrimary: true,
          ),
        ]);
        expect((await contacts.load()).single.relationship, 'ابنتي');
        final profileStorage = CareProfileStorage(store: store);
        await profileStorage.save(
          const CareProfile(
            allergies: 'penicillin',
            chronicConditions: 'asthma',
            emergencyPhone: '01012345678',
          ),
        );
        expect((await profileStorage.load()).allergies, 'penicillin');
      },
    );
  });
}

PrescriptionMedicine _medicine({
  String frequency = 'مرة يومياً',
  String duration = '7 أيام',
}) => PrescriptionMedicine(
  brandName: 'دواء تجريبي',
  activeIngredientGuess: '',
  dosage: 'قرص واحد',
  frequency: frequency,
  mealTiming: 'بعد الأكل',
  duration: duration,
  simpleArabicInstruction: 'اتبع تعليمات الطبيب.',
  confidence: 'high',
  uncertainFields: const [],
);

class _MemoryKeyValueStore implements LocalKeyValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }

  @override
  Future<void> clearWasfaData() async => values.clear();
}

class _ScheduledCall {
  const _ScheduledCall({
    required this.notification,
    required this.scheduledAt,
    required this.mode,
    required this.repeatsDaily,
  });

  final ReminderNotification notification;
  final DateTime scheduledAt;
  final ReminderScheduleMode mode;
  final bool repeatsDaily;
}

class _MemoryNotificationGateway implements NotificationGateway {
  final schedules = <_ScheduledCall>[];
  final attemptedModes = <ReminderScheduleMode>[];
  final cancelled = <int>[];
  final shown = <ReminderNotification>[];
  ValueChanged<ReminderActionEvent>? onAction;
  bool permissionGranted = true;
  bool exactAllowed = true;
  bool failExactOnce = false;

  @override
  Future<bool> canScheduleExactNotifications() async => exactAllowed;

  @override
  Future<void> cancel(int id) async => cancelled.add(id);

  @override
  Future<void> initialize(ValueChanged<ReminderActionEvent> onAction) async {
    this.onAction = onAction;
  }

  @override
  Future<bool> requestPermission() async => permissionGranted;

  @override
  Future<void> schedule({
    required ReminderNotification notification,
    required DateTime scheduledAt,
    required ReminderScheduleMode mode,
    required bool repeatsDaily,
  }) async {
    attemptedModes.add(mode);
    if (failExactOnce && mode == ReminderScheduleMode.exactAllowWhileIdle) {
      failExactOnce = false;
      throw PlatformException(code: 'exact_alarms_not_permitted');
    }
    schedules.add(
      _ScheduledCall(
        notification: notification,
        scheduledAt: scheduledAt,
        mode: mode,
        repeatsDaily: repeatsDaily,
      ),
    );
  }

  @override
  Future<void> show(ReminderNotification notification) async => shown.add(notification);

  Future<void> dispatch(ReminderActionEvent event) async {
    onAction?.call(event);
    await Future<void>.delayed(Duration.zero);
  }
}

class _MemoryFamilyShareGateway implements FamilyShareGateway {
  bool whatsAppAvailable = true;
  bool shareAvailable = true;
  String? openedPhone;
  String? sharedMessage;
  String? copiedMessage;

  @override
  Future<void> call(String phone) async {}

  @override
  Future<void> copy(String message) async {
    copiedMessage = message;
  }

  @override
  Future<bool> openWhatsApp({
    required String phone,
    required String message,
  }) async {
    openedPhone = phone;
    return whatsAppAvailable;
  }

  @override
  Future<bool> share(String message) async {
    sharedMessage = message;
    return shareAvailable;
  }
}
