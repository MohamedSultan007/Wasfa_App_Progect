import 'dart:convert';

import '../../core/ai/prescription_models.dart';
import '../../core/storage/local_key_value_store.dart';

class MedicineSnapshot {
  const MedicineSnapshot({required this.medicines, required this.takenKeys});

  final List<PrescriptionMedicine> medicines;
  final Set<String> takenKeys;
}

abstract interface class MedicineStorage {
  Future<MedicineSnapshot> load({DateTime? today});
  Future<void> saveMedicines(List<PrescriptionMedicine> medicines);
  Future<void> saveTakenKeys(Set<String> keys, {DateTime? today});
  Future<void> clear();
}

class SharedPreferencesMedicineStorage implements MedicineStorage {
  SharedPreferencesMedicineStorage({required this.store});

  static const _medicinesKey = 'wasfa.medicines.v1';
  static const _takenKey = 'wasfa.takenDoses.v1';

  final LocalKeyValueStore store;

  @override
  Future<MedicineSnapshot> load({DateTime? today}) async {
    final savedMedicines = await store.read(_medicinesKey);
    final savedTaken = await store.read(_takenKey);
    final medicines = savedMedicines == null
        ? const <PrescriptionMedicine>[]
        : _decodeMedicines(savedMedicines);

    Set<String> takenKeys = const {};
    if (savedTaken != null) {
      final decoded = jsonDecode(savedTaken);
      if (decoded is! Map<String, dynamic> ||
          decoded['date'] is! String ||
          decoded['keys'] is! List ||
          (decoded['keys'] as List).any((key) => key is! String)) {
        throw const FormatException('Saved taken-dose data is invalid.');
      }
      if (decoded['date'] == _dateKey(today ?? DateTime.now())) {
        takenKeys = Set.unmodifiable((decoded['keys'] as List).cast<String>());
      } else {
        await saveTakenKeys(const {}, today: today);
      }
    }

    return MedicineSnapshot(
      medicines: List.unmodifiable(medicines),
      takenKeys: takenKeys,
    );
  }

  @override
  Future<void> saveMedicines(List<PrescriptionMedicine> medicines) {
    return store.write(
      _medicinesKey,
      jsonEncode(medicines.map((medicine) => medicine.toJson()).toList()),
    );
  }

  @override
  Future<void> saveTakenKeys(Set<String> keys, {DateTime? today}) {
    return store.write(
      _takenKey,
      jsonEncode({
        'date': _dateKey(today ?? DateTime.now()),
        'keys': keys.toList()..sort(),
      }),
    );
  }

  @override
  Future<void> clear() async {
    await store.remove(_medicinesKey);
    await store.remove(_takenKey);
  }

  static List<PrescriptionMedicine> _decodeMedicines(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! List) {
      throw const FormatException('Saved medicines are not a list.');
    }
    return decoded.map(PrescriptionMedicine.fromJson).toList(growable: false);
  }

  static String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
