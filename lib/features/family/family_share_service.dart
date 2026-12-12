import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/ai/prescription_models.dart';
import '../../app/medicine_display.dart';
import '../../core/utils/bidi_text.dart';
import '../../core/utils/time_format.dart';
import '../reminders/dose_schedule.dart';
import '../reminders/dose_tracking.dart';
import 'family_contacts_storage.dart';

abstract interface class FamilyShareGateway {
  Future<bool> openWhatsApp({required String phone, required String message});
  Future<bool> share(String message);
  Future<void> copy(String message);
  Future<void> call(String phone);
}

class PlatformFamilyShareGateway implements FamilyShareGateway {
  const PlatformFamilyShareGateway();

  @override
  Future<bool> openWhatsApp({required String phone, required String message}) =>
      launchUrl(
        Uri.https('wa.me', '/$phone', {'text': message}),
        mode: LaunchMode.externalApplication,
      );

  @override
  Future<bool> share(String message) async {
    final result = await SharePlus.instance.share(ShareParams(text: message));
    return result.status != ShareResultStatus.unavailable;
  }

  @override
  Future<void> copy(String message) =>
      Clipboard.setData(ClipboardData(text: message));

  @override
  Future<void> call(String phone) async {
    final normalized = FamilyShareService.normalizeEgyptianMobile(phone);
    if (normalized == null) {
      throw const FormatException('Invalid Egyptian mobile number.');
    }
    await launchUrl(
      Uri(scheme: 'tel', path: '+$normalized'),
      mode: LaunchMode.externalApplication,
    );
  }
}

class FamilyShareService {
  const FamilyShareService({required this.gateway});

  final FamilyShareGateway gateway;

  static String? normalizeEgyptianMobile(String phone) {
    var digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('0020')) digits = digits.substring(2);
    if (digits.startsWith('20')) {
      final national = digits.substring(2);
      if (RegExp(r'^1[0125]\d{8}$').hasMatch(national)) return '20$national';
      return null;
    }
    if (!RegExp(r'^01[0125]\d{8}$').hasMatch(digits)) return null;
    return '20${digits.substring(1)}';
  }

  static String medicationSummary({
    required String patientName,
    required List<PrescriptionMedicine> medicines,
    required double dailyAdherence,
    required double weeklyAdherence,
    required List<String> activeInteractionAlerts,
    required String languageCode,
    required Map<String, List<String>>? scheduleByMedicine,
  }) {
    final isArabic = languageCode == 'ar';
    final lines = <String>[
      isArabic ? 'ملخص الأدوية — وصفة' : 'Medication summary — Wasfa',
      '${isArabic ? 'اسم المريض' : 'Patient'}: $patientName',
      '',
      isArabic ? 'الأدوية الحالية:' : 'Current medicines:',
    ];
    for (final medicine in medicines) {
      final times = scheduleByMedicine?[medicine.persistenceKey] ?? const [];
      lines.add(
        '• ${localizeMedicineFieldValue(medicine.brandName, !isArabic, keepName: true)} — ${isArabic ? 'الجرعة' : 'Dose'}: '
        '${localizeMedicineFieldValue(medicine.dosage, !isArabic)} — ${isArabic ? 'المواعيد' : 'Times'}: '
        '${times.isEmpty ? ClockDisplay.inText(localizeMedicineFieldValue(medicine.frequency, !isArabic), isArabic: isArabic) : ClockDisplay.schedule(times, isArabic: isArabic)} — '
        '${localizeMedicineFieldValue(medicine.mealTiming, !isArabic)}',
      );
    }
    lines.add('');
    lines.add(
      '${isArabic ? 'التزام اليوم' : "Today's adherence"}: '
      '${(dailyAdherence * 100).round()}%',
    );
    lines.add(
      '${isArabic ? 'الالتزام الأسبوعي' : 'Weekly adherence'}: '
      '${(weeklyAdherence * 100).round()}%',
    );
    if (activeInteractionAlerts.isNotEmpty) {
      lines
        ..add('')
        ..add(isArabic ? 'تنبيهات تداخل نشطة:' : 'Active interaction alerts:');
      lines.addAll(activeInteractionAlerts.map((alert) => '• $alert'));
    }
    return lines.join('\n');
  }

  static String missedDoseMessage({
    required String patientName,
    required String medicineName,
    required DateTime scheduledAt,
    required String languageCode,
  }) {
    final ar = languageCode == 'ar';
    final time = ClockDisplay.dateTime(scheduledAt, isArabic: ar);
    final medicine = isolateName(medicineName, isArabic: ar);
    final patient = isolateName(patientName, isArabic: ar);
    return ar
        ? 'أهلاً، جرعة $medicine كانت الساعة $time ولم يتم تسجيل تناولها بعد. '
              'ممكن تطمّن على $patient؟'
        : 'Hi, $patient has not recorded the $medicine dose scheduled '
              'for $time. Could you please check in?';
  }

  static String overdueDoseMessage({
    required String patientName,
    required List<TodayDoseItem> doses,
    required String languageCode,
    required DateTime now,
  }) {
    final ar = languageCode == 'ar';
    if (doses.length == 1) {
      final dose = doses.single;
      final checkIn = missedDoseMessage(
        patientName: patientName,
        medicineName: dose.medicine.brandName,
        scheduledAt: dose.time,
        languageCode: languageCode,
      );
      final overdue = formatOverdueDuration(
        now.difference(dose.time),
        isArabic: ar,
      );
      return '$checkIn $overdue.';
    }
    final patient = isolateName(patientName, isArabic: ar);
    return [
      ar
          ? 'جرعات متأخرة لم يُسجّل تناولها لـ $patient:'
          : 'Overdue doses still unrecorded for $patient:',
      for (final dose in doses)
        '• ${isolateName(dose.medicine.brandName, isArabic: ar)} — '
            '${ClockDisplay.dateTime(dose.time, isArabic: ar)} '
            '(${formatOverdueDuration(now.difference(dose.time), isArabic: ar)})',
      ar ? 'ممكن تطمّن عليه؟' : 'Could you please check in?',
    ].join('\n');
  }

  static String careCardSummary({
    required String patientName,
    required CareProfile profile,
    required List<PrescriptionMedicine> medicines,
    required double weeklyAdherence,
    required String languageCode,
    required Map<String, List<String>> scheduleByMedicine,
  }) {
    final isArabic = languageCode == 'ar';
    final lines = <String>[
      isArabic ? 'بطاقة الرعاية السريعة — وصفة' : 'Quick care card — Wasfa',
      '${isArabic ? 'اسم المريض' : 'Patient'}: $patientName',
      '',
      isArabic ? 'الأدوية الحالية:' : 'Current medicines:',
      for (final medicine in medicines)
        '• ${localizeMedicineFieldValue(medicine.brandName, !isArabic, keepName: true)} — ${localizeMedicineFieldValue(medicine.dosage, !isArabic)} — '
            '${ClockDisplay.schedule(scheduleByMedicine[medicine.persistenceKey] ?? const [], isArabic: isArabic)} — '
            '${localizeMedicineFieldValue(medicine.mealTiming, !isArabic)}',
      '',
      '${isArabic ? 'الحساسية' : 'Allergies'}: '
          '${profile.allergies.isEmpty ? (isArabic ? 'غير مسجلة' : 'Not recorded') : profile.allergies}',
      '${isArabic ? 'الأمراض المزمنة' : 'Chronic conditions'}: '
          '${profile.chronicConditions.isEmpty ? (isArabic ? 'غير مسجلة' : 'Not recorded') : profile.chronicConditions}',
      '${isArabic ? 'رقم الطوارئ' : 'Emergency phone'}: '
          '${profile.emergencyPhone.isEmpty ? (isArabic ? 'غير مسجل' : 'Not recorded') : profile.emergencyPhone}',
      '${isArabic ? 'الالتزام الأسبوعي' : 'Weekly adherence'}: '
          '${(weeklyAdherence * 100).round()}%',
    ];
    return lines.join('\n');
  }

  Future<void> shareText(String message) async {
    if (!await gateway.share(message)) await gateway.copy(message);
  }

  Future<void> sendSummary({
    required FamilyContact contact,
    required String message,
  }) async {
    final phone = normalizeEgyptianMobile(contact.phone);
    if (phone == null) throw const FormatException('Invalid family mobile.');
    if (!await gateway.openWhatsApp(phone: phone, message: message)) {
      if (!await gateway.share(message)) await gateway.copy(message);
    }
  }

  Future<void> sendMissedDose({
    required FamilyContact contact,
    required String message,
  }) async => sendSummary(contact: contact, message: message);

  Future<void> call(FamilyContact contact) => gateway.call(contact.phone);
}

String doseStatusLabel(DoseStatus status, String languageCode) =>
    switch ((status, languageCode == 'ar')) {
      (DoseStatus.skipped, true) => 'تم التخطي',
      (DoseStatus.skipped, false) => 'Skipped',
      (DoseStatus.taken, true) => 'تم تناولها',
      (DoseStatus.upcoming, true) => 'جاية',
      (DoseStatus.overdue, true) => 'متأخرة',
      (DoseStatus.taken, false) => 'Taken',
      (DoseStatus.upcoming, false) => 'Upcoming',
      (DoseStatus.overdue, false) => 'Overdue',
    };
