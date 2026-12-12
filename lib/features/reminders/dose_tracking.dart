import 'dart:convert';

import '../../core/ai/prescription_models.dart';
import '../../core/storage/local_key_value_store.dart';
import 'dose_schedule.dart';
import 'reminder_settings_storage.dart';

enum DoseStatus { taken, skipped, upcoming, overdue }

class TodayDoseItem {
  const TodayDoseItem({
    required this.medicine,
    required this.time,
    required this.key,
    required this.status,
    this.takenAt,
  });

  final PrescriptionMedicine medicine;
  final DateTime time;
  final String key;
  final DoseStatus status;
  final DateTime? takenAt;
}

class DoseRecord {
  const DoseRecord({
    required this.date,
    required this.doseKey,
    required this.takenAt,
    this.skipped = false,
  });

  final DateTime date;
  final String doseKey;
  final DateTime takenAt;
  final bool skipped;

  Map<String, String> toJson() => {
    'date': _dateKey(date),
    'doseKey': doseKey,
    'takenAt': takenAt.toIso8601String(),
    if (skipped) 'status': 'skipped',
  };

  factory DoseRecord.fromJson(Object? source) {
    if (source is! Map<String, dynamic> ||
        source['date'] is! String ||
        source['doseKey'] is! String ||
        source['takenAt'] is! String) {
      throw const FormatException('Saved dose record is invalid.');
    }
    final date = DateTime.tryParse(source['date'] as String);
    final takenAt = DateTime.tryParse(source['takenAt'] as String);
    if (date == null || takenAt == null) {
      throw const FormatException('Saved dose record has an invalid date.');
    }
    return DoseRecord(
      date: date,
      doseKey: source['doseKey'] as String,
      takenAt: takenAt,
      skipped: source['status'] == 'skipped',
    );
  }
}

class DoseAdherenceStore {
  DoseAdherenceStore({required this.store});

  static const _key = 'wasfa.doseHistory.v1';
  final LocalKeyValueStore store;

  Future<List<DoseRecord>> load({DateTime? today}) async {
    return _decode(await store.read(_key), today ?? DateTime.now());
  }

  List<DoseRecord> _decode(String? value, DateTime today) {
    if (value == null || value.isEmpty) return const [];
    final decoded = jsonDecode(value);
    if (decoded is! List) {
      throw const FormatException('Saved dose history is not a list.');
    }
    final cutoff = _dateOnly(today)
        .subtract(const Duration(days: 6));
    return List.unmodifiable(
      decoded
          .map(DoseRecord.fromJson)
          .where((record) => !_dateOnly(record.date).isBefore(cutoff)),
    );
  }

  Future<void> markTaken(String doseKey, {DateTime? at, DateTime? today}) =>
      _record(doseKey, at: at, today: today, skipped: false);

  Future<void> markSkipped(String doseKey, {DateTime? at, DateTime? today}) =>
      _record(doseKey, at: at, today: today, skipped: true);

  Future<void> _record(String doseKey, {
    DateTime? at,
    DateTime? today,
    required bool skipped,
  }) async {
    final instant = at ?? DateTime.now();
    final date = today ?? instant;
    await _change(date, (records) => [
      ...records.where((record) => record.doseKey != doseKey),
      DoseRecord(date: _dateOnly(date), doseKey: doseKey, takenAt: instant, skipped: skipped),
    ]);
  }

  Future<void> undo(String doseKey, {DateTime? today}) => _change(
    today ?? DateTime.now(),
    (records) => records.where((record) => record.doseKey != doseKey),
  );

  Future<void> _change(DateTime today, Iterable<DoseRecord> Function(List<DoseRecord>) mutate) async {
    String transform(String? current) => jsonEncode(
      mutate(_decode(current, today)).map((record) => record.toJson()).toList(),
    );
    final storage = store;
    if (storage is AtomicLocalKeyValueStore) {
      await storage.update(_key, transform);
    } else {
      await storage.write(_key, transform(await storage.read(_key)));
    }
  }
}

class DoseTracking {
  const DoseTracking._();

  static List<TodayDoseItem> forDay({
    required List<PrescriptionMedicine> medicines,
    required Map<String, MedicationReminderSettings> settings,
    required List<DoseRecord> records,
    required DateTime day,
    required DateTime now,
    Set<String> legacyTakenMedicineKeys = const {},
  }) {
    final date = _dateOnly(day);
    final items = <TodayDoseItem>[];
    final recordsByKey = <String, DoseRecord>{};
    for (final record in records) {
      recordsByKey.putIfAbsent(record.doseKey, () => record);
    }
    for (final medicine in medicines) {
      final reminder =
          settings[medicine.persistenceKey] ??
          MedicationReminderSettings.defaultsFor(medicine);
      if (!CourseProgress.isScheduledOn(
        medicine,
        startDate: reminder.courseStartDate,
        date: date,
      )) {
        continue;
      }
      for (final time in reminder.times) {
        final parsed = DoseScheduleParser.parseTime(time);
        final scheduled = DateTime(
          date.year,
          date.month,
          date.day,
          parsed.hour,
          parsed.minute,
        );
        final key = doseOccurrenceKey(medicine.persistenceKey, date, time);
        final record = recordsByKey[key];
        final isLegacyTaken =
            date == _dateOnly(now) &&
            legacyTakenMedicineKeys.contains(medicine.persistenceKey);
        final status = record?.skipped == true
            ? DoseStatus.skipped
            : record != null || isLegacyTaken
            ? DoseStatus.taken
            : now.isAfter(scheduled.add(const Duration(minutes: 30)))
            ? DoseStatus.overdue
            : DoseStatus.upcoming;
        items.add(
          TodayDoseItem(
            medicine: medicine,
            time: scheduled,
            key: key,
            status: status,
            takenAt: record?.takenAt,
          ),
        );
      }
    }
    items.sort((a, b) {
      final byTime = a.time.compareTo(b.time);
      return byTime == 0 ? a.key.compareTo(b.key) : byTime;
    });
    return List.unmodifiable(items);
  }

  static String doseOccurrenceKey(
    String medicineKey,
    DateTime day,
    String time,
  ) => '$medicineKey|${_dateKey(day)}|$time';
}

class WeeklyAdherence {
  const WeeklyAdherence({
    required this.scheduled,
    required this.taken,
    required this.dailyRatios,
  });

  final int scheduled;
  final int taken;
  final List<double> dailyRatios;

  double get ratio => scheduled == 0 ? 0 : taken / scheduled;

  static WeeklyAdherence calculate({
    required List<PrescriptionMedicine> medicines,
    required Map<String, MedicationReminderSettings> settings,
    required List<DoseRecord> records,
    required DateTime today,
  }) {
    var totalScheduled = 0;
    var totalTaken = 0;
    final ratios = <double>[];
    for (var offset = 6; offset >= 0; offset--) {
      final day = _dateOnly(today).subtract(Duration(days: offset));
      final dayItems = DoseTracking.forDay(
        medicines: medicines,
        settings: settings,
        records: records,
        day: day,
        now: day.add(const Duration(days: 1)),
      );
      totalScheduled += dayItems.length;
      final taken = dayItems
          .where((item) => item.status == DoseStatus.taken)
          .length;
      totalTaken += taken;
      ratios.add(dayItems.isEmpty ? 0 : taken / dayItems.length);
    }
    return WeeklyAdherence(
      scheduled: totalScheduled,
      taken: totalTaken,
      dailyRatios: List.unmodifiable(ratios),
    );
  }
}

class CourseProgress {
  const CourseProgress({
    required this.currentDay,
    required this.totalDays,
    required this.daysRemaining,
    required this.completed,
  });

  final int currentDay;
  final int totalDays;
  final int daysRemaining;
  final bool completed;

  static bool isScheduledOn(
    PrescriptionMedicine medicine, {
    required DateTime? startDate,
    required DateTime date,
  }) {
    if (startDate == null) return true;
    final elapsed = _dateOnly(date).difference(_dateOnly(startDate)).inDays;
    if (elapsed < 0) return false;
    final days = _durationDays(medicine.duration);
    return days == null || elapsed < days;
  }

  static CourseProgress? fromMedicine(
    PrescriptionMedicine medicine, {
    required DateTime startDate,
    DateTime? today,
  }) {
    final days = _durationDays(medicine.duration);
    if (days == null) return null;
    final elapsed = _dateOnly(today ?? DateTime.now())
        .difference(_dateOnly(startDate))
        .inDays;
    if (elapsed < 0) return null;
    final current = (elapsed + 1).clamp(1, days);
    return CourseProgress(
      currentDay: current,
      totalDays: days,
      daysRemaining: (days - current).clamp(0, days),
      completed: elapsed >= days,
    );
  }

  static int? _durationDays(String duration) {
    final normalized = duration
        .replaceAll('٠', '0')
        .replaceAll('١', '1')
        .replaceAll('٢', '2')
        .replaceAll('٣', '3')
        .replaceAll('٤', '4')
        .replaceAll('٥', '5')
        .replaceAll('٦', '6')
        .replaceAll('٧', '7')
        .replaceAll('٨', '8')
        .replaceAll('٩', '9')
        .toLowerCase();
    if (normalized.contains('أسبوع') ||
        normalized.contains('اسبوع') ||
        normalized.contains('week')) {
      return 7;
    }
    if (normalized.contains('شهر') || normalized.contains('month')) {
      return 30;
    }
    final match = RegExp(r'(\d+)\s*(day|days|يوم|أيام|ايام)?')
        .firstMatch(normalized);
    if (match != null) return int.tryParse(match.group(1)!);
    return null;
  }
}

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
