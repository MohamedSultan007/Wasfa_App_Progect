import 'dart:convert';

import '../../core/storage/local_key_value_store.dart';

class FamilyContact {
  const FamilyContact({
    required this.name,
    required this.phone,
    this.relationship = '',
    this.isPrimary = false,
  });

  final String name;
  final String phone;
  final String relationship;
  final bool isPrimary;

  Map<String, Object> toJson() => {
    'name': name,
    'phone': phone,
    'relationship': relationship,
    'isPrimary': isPrimary,
  };

  factory FamilyContact.fromJson(Object? source) {
    if (source is! Map<String, dynamic>) {
      throw const FormatException('Invalid saved family contact.');
    }
    final name = source['name'];
    final phone = source['phone'];
    final relationship = source['relationship'];
    final isPrimary = source['isPrimary'];
    if (name is! String ||
        name.trim().isEmpty ||
        phone is! String ||
        phone.trim().isEmpty ||
        (relationship != null && relationship is! String) ||
        (isPrimary != null && isPrimary is! bool)) {
      throw const FormatException('Saved family contact is incomplete.');
    }
    return FamilyContact(
      name: name.trim(),
      phone: phone.trim(),
      relationship: (relationship as String?)?.trim() ?? '',
      isPrimary: isPrimary as bool? ?? false,
    );
  }
}

abstract interface class FamilyContactsStorage {
  Future<List<FamilyContact>> load();
  Future<void> save(List<FamilyContact> contacts);
}

class SharedPreferencesFamilyContactsStorage implements FamilyContactsStorage {
  SharedPreferencesFamilyContactsStorage({LocalKeyValueStore? store})
    : _store = store ?? SharedPreferencesLocalKeyValueStore();

  static const _storageKey = 'wasfa.familyContacts.v1';

  final LocalKeyValueStore _store;

  @override
  Future<List<FamilyContact>> load() async {
    final saved = await _store.read(_storageKey);
    if (saved == null || saved.isEmpty) return const [];
    final decoded = jsonDecode(saved);
    if (decoded is! List) {
      throw const FormatException('Saved family contacts are not a list.');
    }
    return decoded.map(FamilyContact.fromJson).toList(growable: false);
  }

  @override
  Future<void> save(List<FamilyContact> contacts) {
    return _store.write(
      _storageKey,
      jsonEncode(contacts.map((contact) => contact.toJson()).toList()),
    );
  }
}

class CareProfile {
  const CareProfile({
    this.allergies = '',
    this.chronicConditions = '',
    this.emergencyPhone = '',
  });

  final String allergies;
  final String chronicConditions;
  final String emergencyPhone;

  Map<String, String> toJson() => {
    'allergies': allergies,
    'chronicConditions': chronicConditions,
    'emergencyPhone': emergencyPhone,
  };

  factory CareProfile.fromJson(Object? source) {
    if (source is! Map<String, dynamic>) {
      throw const FormatException('Saved care profile is invalid.');
    }
    String read(String key) {
      final value = source[key];
      if (value == null) return '';
      if (value is! String) {
        throw const FormatException('Saved care profile is invalid.');
      }
      return value.trim();
    }

    return CareProfile(
      allergies: read('allergies'),
      chronicConditions: read('chronicConditions'),
      emergencyPhone: read('emergencyPhone'),
    );
  }
}

class CareProfileStorage {
  CareProfileStorage({required this.store});

  static const _key = 'wasfa.careProfile.v1';
  final LocalKeyValueStore store;

  Future<CareProfile> load() async {
    final saved = await store.read(_key);
    if (saved == null || saved.isEmpty) return const CareProfile();
    return CareProfile.fromJson(jsonDecode(saved));
  }

  Future<void> save(CareProfile profile) =>
      store.write(_key, jsonEncode(profile.toJson()));
}
