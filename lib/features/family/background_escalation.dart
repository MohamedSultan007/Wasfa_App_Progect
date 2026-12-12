import 'dart:io';

import 'package:workmanager/workmanager.dart';

import '../../app/wasfa_settings.dart';
import '../../core/storage/account_store.dart';
import '../../core/storage/background_account.dart';
import '../../core/storage/local_key_value_store.dart';
import '../auth/auth_service.dart';
import '../medicines/medicine_storage.dart';
import '../reminders/dose_tracking.dart';
import '../reminders/notification_gateway.dart';
import '../reminders/reminder_notification_service.dart';
import '../reminders/reminder_settings_storage.dart';
import 'auto_whatsapp_escalation_service.dart';
import 'escalation_monitor.dart';
import 'family_contacts_storage.dart';

const _task = 'wasfa.caregiver-follow-up';
const _localTask = 'wasfa.local-overdue-notices';
Future<void>? _initialization;
Future<void> _initialize() async {
  try {
    await (_initialization ??= Workmanager().initialize(escalationDispatcher));
  } on Exception {
    _initialization = null;
    rethrow;
  }
}

Future<void> registerBackgroundEscalation() async {
  if (!Platform.isAndroid) return;
  await _initialize();
  await Workmanager().registerPeriodicTask(
    _task,
    _task,
    frequency: const Duration(minutes: 15),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    constraints: Constraints(networkType: NetworkType.connected),
  );
  await Workmanager().registerPeriodicTask(
    _localTask,
    _localTask,
    frequency: const Duration(minutes: 15),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );
}

Future<void> cancelBackgroundEscalation() async {
  if (!Platform.isAndroid) return;
  await _initialize();
  await Workmanager().cancelByUniqueName(_task);
  await Workmanager().cancelByUniqueName(_localTask);
}

@pragma('vm:entry-point')
void escalationDispatcher() {
  Workmanager().executeTask((task, data) async {
    if (task != _task && task != _localTask) return true;
    final root = SharedPreferencesLocalKeyValueStore();
    final active = await root.read(activeAccountKey);
    if (active == signedOutAccount) return true;
    final uid = active == null || active == guestAccount ? null : active;
    AccountStore? account;
    try {
      if (uid != null) {
        account = task == _localTask
            ? AccountStore(root: root, uid: uid, cloud: null)
            : await openBackgroundAccount(root, uid);
        if (account == null) return true;
      }
    } on Exception {
      return false;
    }
    final store = account ?? root;
    final service = AutoWhatsAppEscalationService(store: store);
    final auth = AuthService(storage: root);
    final display = WasfaSettings(storage: root);
    try {
      if (task == _task) await account?.sync();
      final configuration = await AutoEscalationSettings.load(
        store,
        includeMetaToken: task == _task,
      );
      final reminders = ReminderSettingsStorage(store: store);
      final remindersEnabled = await reminders.loadGlobalEnabled();
      final now = DateTime.now();
      final snapshot = await SharedPreferencesMedicineStorage(store: store)
          .load(today: now);
      final adherence = DoseAdherenceStore(store: store);
      final contacts = await SharedPreferencesFamilyContactsStorage(
        store: store,
      ).load();
      await auth.restoreProfile();
      await display.restore();
      final schedules = await reminders.load();
      final records = await adherence.load(today: now);
      final user = auth.currentUser;
      if (await root.read(activeAccountKey) != active ||
          (uid != null && user?.uid != uid) ||
          (active == guestAccount && user?.isGuest != true)) {
        return true;
      }
      final monitor = EscalationMonitor(
        service: service,
        notifications: ReminderNotificationService(
          gateway: FlutterLocalNotificationGateway(),
          accountUid: uid,
          onDoseTaken: (key, at) => adherence.markTaken(key, at: at),
        ),
      );
      await monitor.refresh(
        configuration: configuration,
        globalEnabled: remindersEnabled,
        sendWhatsApp: task == _task,
        showLocalNotice: task == _localTask,
        medicines: snapshot.medicines,
        schedules: schedules,
        records: records,
        takenKeys: snapshot.takenKeys,
        now: now,
        user: user,
        contact: contacts.where((c) => c.isPrimary).firstOrNull,
        languageCode: display.locale.languageCode,
      );
      return true;
    } on Exception {
      return false;
    } finally {
      display.dispose();
      auth.dispose();
      service.close();
      account?.close();
    }
  });
}
