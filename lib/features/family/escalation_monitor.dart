import '../../app/medicine_display.dart';
import '../../core/ai/prescription_models.dart';
import '../../core/storage/local_key_value_store.dart';
import '../auth/auth_service.dart';
import '../reminders/dose_tracking.dart';
import '../reminders/reminder_notification_service.dart';
import '../reminders/reminder_settings_storage.dart';
import 'auto_whatsapp_escalation_service.dart';
import 'family_contacts_storage.dart';
import 'overdue_notifications.dart';

class EscalationMonitor {
  EscalationMonitor({required this.service, required this.notifications});
  final AutoWhatsAppEscalationService service;
  final ReminderNotificationService notifications;
  LocalKeyValueStore get store => service.store;

  Future<Map<String, EscalationReceipt>> refresh({
    required AutoEscalationSettings configuration,
    required bool globalEnabled,
    required List<PrescriptionMedicine> medicines,
    required Map<String, MedicationReminderSettings> schedules,
    required List<DoseRecord> records,
    required Set<String> takenKeys,
    required DateTime now,
    required WasfaUser? user,
    required FamilyContact? contact,
    required String languageCode,
    bool sendWhatsApp = true,
    bool showLocalNotice = true,
  }) async {
    final items = <TodayDoseItem>[];
    final enabled = globalEnabled && configuration.enabled && user != null;
    if (enabled) {
      final active = medicines
          .where((med) => schedules[med.persistenceKey]?.enabled ?? true)
          .toList();
      final today = DateTime(now.year, now.month, now.day);
      // Yesterday is relevant only for a late dose whose threshold falls today.
      for (var offset = -1; offset <= 1; offset++) {
        final day = DateTime(now.year, now.month, now.day + offset);
        final daily = DoseTracking.forDay(
          medicines: active,
          settings: schedules,
          records: records,
          day: day,
          now: now,
          legacyTakenMedicineKeys: offset == 0 ? takenKeys : const {},
        );
        items.addAll(
          daily.where(
            (dose) =>
                (dose.status == DoseStatus.upcoming ||
                    dose.status == DoseStatus.overdue) &&
                !dose.time
                    .add(Duration(minutes: configuration.thresholdMinutes))
                    .isBefore(today),
          ),
        );
      }
    }
    if (showLocalNotice) {
      final due =
          items
              .where(
                (dose) =>
                    dose.status == DoseStatus.overdue &&
                    now.difference(dose.time).inMinutes >=
                        configuration.thresholdMinutes,
              )
              .toList()
            ..sort((a, b) => a.time.compareTo(b.time));
      await OverdueNotifications(
        store,
        notifications,
      ).check(due, languageCode, now);
    }
    if (!enabled || !sendWhatsApp) return const {};
    await service.evaluate(
      settings: configuration,
      contact: contact,
      doses: items,
      patientName: localizedDisplayName(
        user.displayName,
        languageCode != 'ar',
        isGuest: user.isGuest,
      ),
      languageCode: languageCode,
      now: now,
    );
    final receipts = <String, EscalationReceipt>{};
    for (final dose in items.where((d) => d.status == DoseStatus.overdue)) {
      final receipt = await service.receipt(dose.key);
      if (receipt != null) receipts[dose.key] = receipt;
    }
    return receipts;
  }

  Future<EscalationReceipt?> simulate({
    required AutoEscalationSettings configuration,
    required FamilyContact contact,
    required WasfaUser user,
    required String languageCode,
    required DateTime now,
    List<PrescriptionMedicine> medicines = const [],
    Map<String, MedicationReminderSettings> schedules = const {},
    List<DoseRecord> records = const [],
    Set<String> takenKeys = const {},
  }) async {
    final doses = DoseTracking.forDay(
      medicines: medicines,
      settings: schedules,
      records: records,
      day: now,
      now: now,
      legacyTakenMedicineKeys: takenKeys,
    ).where((dose) => dose.status == DoseStatus.overdue).toList();
    final demo = doses.isEmpty;
    if (demo) {
      doses.add(
        TodayDoseItem(
          medicine: demoPrescription(languageCode: languageCode)
              .medicines
              .first,
          time: now.subtract(Duration(minutes: configuration.thresholdMinutes)),
          key: 'simulation',
          status: DoseStatus.overdue,
        ),
      );
    }
    return service.sendTestDoses(
      settings: configuration,
      contact: contact,
      doses: doses,
      patientName: localizedDisplayName(
        user.displayName,
        languageCode != 'ar',
        isGuest: user.isGuest,
      ),
      languageCode: languageCode,
      now: now,
      demo: demo,
    );
  }
}
