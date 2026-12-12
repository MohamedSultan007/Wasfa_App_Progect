import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/family/family_contacts_storage.dart';
import '../../features/reminders/dose_tracking.dart';
import '../../features/reminders/reminder_settings_storage.dart';
import '../ai/prescription_models.dart';
import 'local_key_value_store.dart';

typedef CloudDocument = Map<String, dynamic>;
typedef CloudChanges = Map<String, CloudDocument?>;

abstract interface class AccountCloud {
  Future<Map<String, CloudDocument>> read(String uid, String collection);
  Future<void> apply(String uid, String collection, CloudChanges changes);
}

const activeAccountKey = 'wasfa.activeAccount.v1';
const signedOutAccount = '-';
const guestAccount = 'guest';

/// An immutable UID and a durable outbox prevent a late write from one route
/// changing the account opened by a later route.
class AccountStore implements AtomicLocalKeyValueStore {
  AccountStore({required this.root, required this.uid, required this.cloud});

  final LocalKeyValueStore root;
  final String uid;
  final AccountCloud? cloud;

  bool get usesDeviceStorage => root is SharedPreferencesLocalKeyValueStore;
  String get namespace => _hash(uid);
  String get _key => 'wasfa.account.$namespace';
  static const _medicines = 'wasfa.medicines.v1';
  static const _schedules = 'wasfa.reminderSettings.v1';
  static const _doseLogs = 'wasfa.doseHistory.v1';
  static const _contacts = 'wasfa.familyContacts.v1';
  static const _collections = ['medicines', 'dose_logs', 'family_contacts'];
  static const _syncKeys = {_medicines, _schedules, _doseLogs, _contacts};

  final _updates = StreamController<void>.broadcast();
  Stream<void> get updates => _updates.stream;
  Future<void> _localQueue = Future.value();
  Future<void>? _syncing;
  bool _closed = false;
  bool _clearing = false;

  static String _hash(String value) =>
      sha256.convert(utf8.encode(value)).toString();

  @override
  Future<String?> read(String key) async => (await _readState()).values[key];

  @override
  Future<void> write(String key, String value) => update(key, (_) => value);

  @override
  Future<void> remove(String key) => update(key, (_) => null);

  @override
  Future<void> update(
    String key,
    String? Function(String? current) transform,
  ) async {
    final collection = switch (key) {
      _medicines || _schedules => 'medicines',
      _doseLogs => 'dose_logs',
      _contacts => 'family_contacts',
      _ => null,
    };
    await _local(() async {
      if (_clearing) return;
      final state = await _readState();
      final value = transform(state.values[key]);
      if (state.values[key] == value) return;
      final before = collection == null
          ? null
          : _documents(state.values, collection);
      if (value == null) {
        state.values.remove(key);
      } else {
        state.values[key] = value;
      }
      if (collection != null) {
        final after = _documents(state.values, collection);
        final changes = state.outbox.putIfAbsent(collection, () => {});
        for (final entry in after.entries) {
          if (jsonEncode(entry.value) != jsonEncode(before![entry.key])) {
            changes[entry.key] = entry.value;
          }
        }
        for (final id in before!.keys.where((id) => !after.containsKey(id))) {
          // The local seven-day history prunes old entries. Keep those cloud logs.
          final oldest = DateTime.now().subtract(const Duration(days: 7));
          final date = collection == 'dose_logs'
              ? DateTime.tryParse(
                  (before[id]?['record'] as Map)['date'] as String,
                )
              : null;
          if (date == null || !date.isBefore(oldest)) changes[id] = null;
        }
      }
      await _saveState(state);
    });
    if (collection != null && !_closed && !_clearing) unawaited(sync());
  }

  Future<void> sync({bool pull = false}) async {
    final remote = cloud;
    if (_closed || _clearing || remote == null) return;
    if (_syncing case final running?) return running;
    final job = _synchronize(remote, pull: pull);
    _syncing = job;
    try {
      await job;
    } finally {
      _syncing = null;
    }
  }

  Future<void> _synchronize(AccountCloud remote, {required bool pull}) async {
    if (pull) {
      try {
        final beforePull = await _readState();
        final snapshots = await Future.wait(
          _collections.map((collection) => remote.read(uid, collection)),
        ).timeout(const Duration(seconds: 6));
        await _local(() async {
          if (_closed || _clearing) return;
          final state = await _readState();
          final old = {for (final key in _syncKeys) key: state.values[key]};
          // Don't apply an older server snapshot over an edit made during the read.
          if (_syncKeys.any((key) => old[key] != beforePull.values[key])) {
            return;
          }
          for (var i = 0; i < _collections.length; i++) {
            final collection = _collections[i];
            final merged = Map<String, CloudDocument>.of(snapshots[i]);
            final pending = {
              ...?beforePull.outbox[collection],
              ...?state.outbox[collection],
            };
            for (final change in pending.entries) {
              if (change.value case final value?) {
                merged[change.key] = value;
              } else {
                merged.remove(change.key);
              }
            }
            _restoreDocuments(state.values, collection, merged);
          }
          if (_syncKeys.any((key) => old[key] != state.values[key])) {
            await _saveState(state);
            if (!_closed) _updates.add(null);
          }
        });
      } on Exception catch (error) {
        debugPrint('Wasfa cloud read deferred: ${error.runtimeType}');
      }
    }
    if (!usesDeviceStorage) {
      await _flush(remote);
      return;
    }
    try {
      final lock = await _deviceLock(
        'cloud',
        attempts: 0,
        expiry: const Duration(minutes: 2),
      );
      if (lock == null) return;
      try {
        await _flush(remote);
      } finally {
        await _release(lock);
      }
    } on Exception catch (error) {
      debugPrint('Wasfa cloud outbox deferred: ${error.runtimeType}');
    }
  }

  Future<void> _flush(AccountCloud remote) async {
    try {
      while (!_closed && !_clearing) {
        final state = await _readState();
        if (state.outbox.values.every((changes) => changes.isEmpty)) return;
        for (final entry in state.outbox.entries) {
          if (_closed || _clearing) return;
          if (entry.value.isEmpty) continue;
          await remote
              .apply(uid, entry.key, entry.value)
              .timeout(const Duration(seconds: 12));
          await _local(() async {
            if (_clearing) return;
            final latest = await _readState();
            final pending = latest.outbox[entry.key];
            for (final sent in entry.value.entries) {
              if (jsonEncode(pending?[sent.key]) == jsonEncode(sent.value)) {
                pending?.remove(sent.key);
              }
            }
            await _saveState(latest);
          });
        }
      }
    } on Exception catch (error) {
      // The outbox survives offline, failed writes and process termination.
      debugPrint('Wasfa cloud write deferred: ${error.runtimeType}');
    }
  }

  @override
  Future<void> clearWasfaData() async {
    _clearing = true;
    await _local(() => root.remove(_key));
  }

  void close() {
    _closed = true;
    unawaited(_updates.close());
  }

  Future<T> _local<T>(Future<T> Function() action) {
    final operation = _localQueue.then((_) async {
      if (!usesDeviceStorage) return action();
      final lock = await _deviceLock(
        'local',
        attempts: 80,
        expiry: const Duration(seconds: 30),
      );
      if (lock == null) {
        throw const FileSystemException('Account storage is busy.');
      }
      try {
        return await action();
      } finally {
        await _release(lock);
      }
    });
    _localQueue = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  Future<File?> _deviceLock(
    String kind, {
    required int attempts,
    required Duration expiry,
  }) async {
    final cache = await getTemporaryDirectory();
    final lock = File('${cache.path}/wasfa-sync-$kind-$namespace.lock');
    for (var attempt = 0; attempt <= attempts; attempt++) {
      try {
        await lock.create(exclusive: true);
        return lock;
      } on PathExistsException {
        try {
          if (DateTime.now().difference(await lock.lastModified()) > expiry) {
            await _release(lock);
          }
        } on PathNotFoundException {
          // Another engine released the lock.
        }
        if (attempt < attempts) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }
    }
    return null;
  }

  Future<void> _release(File lock) async {
    try {
      await lock.delete();
    } on PathNotFoundException {
      // Android may clear the temporary directory.
    }
  }

  Future<_AccountState> _readState() async {
    final raw = await root.read(_key);
    if (raw == null) return _AccountState({}, {});
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return _AccountState(
      Map<String, String>.from(json['values'] as Map),
      (json['outbox'] as Map<String, dynamic>).map(
        (key, value) =>
            MapEntry(key, Map<String, CloudDocument?>.from(value as Map)),
      ),
    );
  }

  Future<void> _saveState(_AccountState state) => root.write(
    _key,
    jsonEncode({'values': state.values, 'outbox': state.outbox}),
  );

  static Map<String, CloudDocument> _documents(
    Map<String, String> local,
    String collection,
  ) {
    List<dynamic> list(String key) =>
        jsonDecode(local[key] ?? '[]') as List<dynamic>;
    switch (collection) {
      case 'medicines':
        final schedules =
            jsonDecode(local[_schedules] ?? '{}') as Map<String, dynamic>;
        final result = <String, CloudDocument>{};
        final duplicates = <String, int>{};
        for (final (index, value) in list(_medicines).indexed) {
          final medicine = PrescriptionMedicine.fromJson(value);
          final key = medicine.persistenceKey;
          final occurrence = duplicates.update(
            key,
            (count) => count + 1,
            ifAbsent: () => 0,
          );
          final id = _hash(jsonEncode([key, occurrence]));
          result[id] = {
            'medicine': medicine.toJson(),
            'order': index,
            if (schedules[key] case final schedule?)
              'schedule': MedicationReminderSettings.fromJson(schedule)
                  .toJson(),
          };
        }
        return result;
      case 'dose_logs':
        final records = list(_doseLogs).map(DoseRecord.fromJson);
        return {
          for (final record in records)
            _hash(record.doseKey): {'record': record.toJson()},
        };
      case 'family_contacts':
        final contacts = list(_contacts).map(FamilyContact.fromJson);
        return {
          for (final (index, contact) in contacts.indexed)
            _hash(contact.phone.replaceAll(RegExp(r'\D'), '')): {
              'order': index,
              'contact': contact.toJson(),
            },
        };
    }
    throw ArgumentError.value(collection);
  }

  static void _restoreDocuments(
    Map<String, String> local,
    String collection,
    Map<String, CloudDocument> docs,
  ) {
    final ordered = docs.values.toList()
      ..sort(
        (a, b) => (a['order'] as int? ?? 0).compareTo(b['order'] as int? ?? 0),
      );
    switch (collection) {
      case 'medicines':
        final medicines = <Map<String, dynamic>>[];
        final previous =
            jsonDecode(local[_schedules] ?? '{}') as Map<String, dynamic>;
        final schedules = <String, dynamic>{
          // Retain drafts promoted just before the local medicine write.
          ...previous,
        };
        for (final document in ordered) {
          final medicine = PrescriptionMedicine.fromJson(document['medicine']);
          medicines.add(medicine.toJson());
          if (document['schedule'] case final raw?) {
            schedules[medicine.persistenceKey] =
                MedicationReminderSettings.fromJson(raw).toJson();
          } else {
            schedules.remove(medicine.persistenceKey);
          }
        }
        local[_medicines] = jsonEncode(medicines);
        local[_schedules] = jsonEncode(schedules);
      case 'dose_logs':
        final cutoff = DateTime.now().subtract(const Duration(days: 8));
        final records =
            ordered
                .map((doc) => DoseRecord.fromJson(doc['record']))
                .where((record) => record.date.isAfter(cutoff))
                .toList()
              ..sort((a, b) => a.doseKey.compareTo(b.doseKey));
        local[_doseLogs] = jsonEncode(
          records.map((record) => record.toJson()).toList(),
        );
      case 'family_contacts':
        local[_contacts] = jsonEncode([
          for (final doc in ordered)
            FamilyContact.fromJson(doc['contact']).toJson(),
        ]);
    }
  }
}

class _AccountState {
  _AccountState(this.values, this.outbox);
  final Map<String, String> values;
  final Map<String, CloudChanges> outbox;
}
