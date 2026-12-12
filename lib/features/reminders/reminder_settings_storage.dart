import 'dart:convert';

import '../../core/ai/prescription_models.dart';
import '../../core/storage/local_key_value_store.dart';
import 'dose_schedule.dart';

class MedicationReminderSettings {
  const MedicationReminderSettings({
    required this.enabled,
    required this.times,
    this.courseStartDate,
  });

  final bool enabled;
  final List<String> times;
  final DateTime? courseStartDate;

  factory MedicationReminderSettings.defaultsFor(
    PrescriptionMedicine medicine,
  ) {
    return MedicationReminderSettings(
      enabled: true,
      times: DoseScheduleParser.parse(medicine.frequency).formattedTimes,
    );
  }

  MedicationReminderSettings copyWith({
    bool? enabled,
    List<String>? times,
    DateTime? courseStartDate,
    bool clearCourseStartDate = false,
  }) => MedicationReminderSettings(
    enabled: enabled ?? this.enabled,
    times: List.unmodifiable(times ?? this.times),
    courseStartDate: clearCourseStartDate
        ? null
        : courseStartDate ?? this.courseStartDate,
  );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'times': times,
    'courseStartDate': courseStartDate?.toIso8601String(),
  };

  factory MedicationReminderSettings.fromJson(Object? source) {
    if (source is! Map<String, dynamic> ||
        source['enabled'] is! bool ||
        source['times'] is! List ||
        (source['times'] as List).any((time) => time is! String)) {
      throw const FormatException('Saved reminder settings are invalid.');
    }
    final times = (source['times'] as List).cast<String>();
    for (final time in times) {
      DoseScheduleParser.parseTime(time);
    }
    final rawStart = source['courseStartDate'];
    if (rawStart != null && rawStart is! String) {
      throw const FormatException('Saved course start date is invalid.');
    }
    final start = rawStart == null
        ? null
        : DateTime.tryParse(rawStart as String);
    if (rawStart != null && start == null) {
      throw const FormatException('Saved course start date is invalid.');
    }
    return MedicationReminderSettings(
      enabled: source['enabled'] as bool,
      times: List.unmodifiable(times),
      courseStartDate: start,
    );
  }
}

class ReminderSettingsStorage {
  ReminderSettingsStorage({required this.store});

  static const _key = 'wasfa.reminderSettings.v1';
  static const _globalKey = 'wasfa.globalRemindersEnabled.v1';
  final LocalKeyValueStore store;

  static const _draftKey = 'wasfa.reminderDrafts.v1';
  Future<void> _writes = Future.value();

  Future<T> _write<T>(Future<T> Function() operation) {
    final result = _writes.then((_) => operation());
    _writes = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<Map<String, MedicationReminderSettings>> load() => _read(_key);
  Future<bool> loadGlobalEnabled() async {
    final saved = await store.read(_globalKey);
    if (saved == null) return true;
    return bool.parse(saved);
  }

  Future<void> saveGlobalEnabled(bool enabled) =>
      _write(() => store.write(_globalKey, enabled.toString()));

  Future<Map<String, MedicationReminderSettings>> loadDrafts() =>
      _read(_draftKey);

  Future<Map<String, MedicationReminderSettings>> _read(String key) async =>
      _decode(await store.read(key));

  Map<String, MedicationReminderSettings> _decode(String? saved) {
    if (saved == null || saved.isEmpty) return const {};
    final decoded = jsonDecode(saved);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Saved reminder settings are invalid.');
    }
    return Map.unmodifiable(
      decoded.map(
        (key, value) =>
            MapEntry(key, MedicationReminderSettings.fromJson(value)),
      ),
    );
  }

  String _encode(Map<String, MedicationReminderSettings> settings) =>
      jsonEncode(settings.map((key, value) => MapEntry(key, value.toJson())));

  Future<void> _save(
    String key,
    Map<String, MedicationReminderSettings> settings,
  ) => store.write(key, _encode(settings));

  Future<void> _patch(
    String key,
    Map<String, MedicationReminderSettings> patch,
  ) async {
    final storage = store;
    if (storage is AtomicLocalKeyValueStore) {
      await storage.update(key, (raw) => _encode({..._decode(raw), ...patch}));
    } else {
      await _save(key, {...await _read(key), ...patch});
    }
  }

  Future<void> save(Map<String, MedicationReminderSettings> settings) =>
      _write(() => _save(_key, settings));

  Future<void> setMedicine(String key, MedicationReminderSettings value) =>
      _write(() => _patch(_key, {key: value}));

  Future<void> saveDraft(String key, MedicationReminderSettings value) =>
      _write(() => _patch(_draftKey, {key: value}));

  Future<void> confirmDrafts(Map<String, MedicationReminderSettings> values) =>
      _write(() async {
        if (values.isEmpty) return;
        await _patch(_key, values);
        final drafts = Map.of(await loadDrafts())
          ..removeWhere((key, _) => values.containsKey(key));
        await _save(_draftKey, drafts);
      });

  Future<Map<String, MedicationReminderSettings>> syncMedicines(
    List<PrescriptionMedicine> medicines,
  ) => _write(() async {
    Map<String, MedicationReminderSettings> project(
      Map<String, MedicationReminderSettings> saved,
    ) => {
      for (final medicine in medicines)
        medicine.persistenceKey:
            saved[medicine.persistenceKey] ??
            MedicationReminderSettings.defaultsFor(medicine),
    };
    final storage = store;
    if (storage is AtomicLocalKeyValueStore) {
      late Map<String, MedicationReminderSettings> settings;
      await storage.update(_key, (raw) {
        final saved = _decode(raw);
        settings = project(saved);
        // A cloud import can write schedules before the Home notifier publishes
        // its medicine list. Preserve those schedules until the list arrives.
        return _encode({...saved, ...settings});
      });
      return Map.unmodifiable(settings);
    }
    final saved = await load();
    final settings = project(saved);
    if (settings.length != saved.length ||
        !settings.keys.every(saved.containsKey)) {
      await _save(_key, settings);
    }
    return Map.unmodifiable(settings);
  });

  Future<void> clear() => _write(() async {
    await store.remove(_key);
    await store.remove(_draftKey);
    await store.remove(_globalKey);
  });
}
