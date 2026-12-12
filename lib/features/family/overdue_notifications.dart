import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/storage/local_key_value_store.dart';
import '../../core/storage/account_store.dart';
import '../reminders/dose_tracking.dart';
import '../reminders/reminder_notification_service.dart';

class OverdueNotifications {
  OverdueNotifications(this.store, this.notifications);

  final LocalKeyValueStore store;
  final ReminderNotificationService notifications;

  static const _legacy = 'wasfa.severeAlarms.v1';
  static const _lastNotice = 'wasfa.lastOverdueNotice.v1';
  static final _busy = <LocalKeyValueStore>{};
  static const cooldown = Duration(minutes: 1);

  Future<void> check(
    List<TodayDoseItem> due,
    String languageCode,
    DateTime now,
  ) async {
    if (!_busy.add(store)) return;
    File? lock;
    try {
      final storage = store;
      if (storage is SharedPreferencesLocalKeyValueStore ||
          (storage is AccountStore && storage.usesDeviceStorage)) {
        final directory = await getTemporaryDirectory();
        final candidate = File(
          '${directory.path}/wasfa.overdue-notifications.lock',
        );
        try {
          await candidate.create(exclusive: true);
        } on PathExistsException {
          // Recover a lock left behind by a terminated Android process. A
          // normal claim only performs local storage and notification calls.
          try {
            if (DateTime.now().difference(await candidate.lastModified()) >
                const Duration(minutes: 5)) {
              await candidate.delete();
            }
          } on PathNotFoundException {
            // The owner finished while this check was starting.
          }
          return;
        }
        lock = candidate;
      }

      if (storage is AccountStore &&
          await storage.root.read(activeAccountKey) != storage.uid) {
        return;
      }
      await _migrateAlarms(now);
      if (due.isEmpty) return;
      final last = DateTime.tryParse(await store.read(_lastNotice) ?? '');
      if (last != null && now.difference(last) < cooldown) return;

      // Read the latest history again inside the claim. Background actions
      // can record or skip a dose after the caller loaded its snapshot.
      final settledKeys = (await DoseAdherenceStore(
        store: store,
      ).load(today: now)).map((record) => record.doseKey).toSet();
      for (final dose in due) {
        if (settledKeys.contains(dose.key)) continue;
        final key = _noticeKey(dose.key);
        if (await store.read(key) != null) continue;

        // Write the durable claim before handing off to Android. A restart
        // between the platform call and a storage write could otherwise ring twice.
        final timestamp = now.toUtc().toIso8601String();
        await store.write(key, timestamp);
        try {
          if (await notifications.showSevere(dose, languageCode)) {
            await store.write(_lastNotice, timestamp);
          } else {
            await store.remove(key);
          }
        } on Exception {
          await store.remove(key);
          rethrow;
        }
        return;
      }
    } finally {
      try {
        await lock?.delete();
      } finally {
        _busy.remove(store);
      }
    }
  }

  Future<void> _migrateAlarms(DateTime now) async {
    final raw = await store.read(_legacy);
    if (raw == null) return;
    final alarms = jsonDecode(raw) as Map<String, dynamic>;
    // Older versions used this map for both scheduled alarms and direct sends.
    // Treat past alarms as already shown so an upgrade cannot replay them.
    for (final entry in alarms.entries) {
      final timestamp = int.tryParse(entry.value.toString().split('-').first);
      if (timestamp != null && timestamp <= now.millisecondsSinceEpoch) {
        await store.write(_noticeKey(entry.key), now.toIso8601String());
      }
      await notifications.gateway.cancel(notifications.severeId(entry.key));
    }
    await store.remove(_legacy);
  }

  static String _noticeKey(String doseKey) {
    final parts = doseKey.split('|');
    final time = parts.removeLast();
    final date = parts.removeLast();
    final medicine = Uri.encodeComponent(parts.join('|'));
    return 'local_overdue_notified:$medicine:$date:$time';
  }
}
