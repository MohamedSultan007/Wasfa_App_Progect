import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart' show AlertDialog;
import 'package:material_ui/material_ui.dart' show PageStorageKey, Scrollable;
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:wasfa/core/ai/prescription_models.dart';
import 'package:wasfa/core/medicines/drug_interaction_service.dart';
import 'package:wasfa/core/medicines/drug_knowledge_service.dart';
import 'package:wasfa/core/storage/account_store.dart';
import 'package:wasfa/core/storage/local_key_value_store.dart';
import 'package:wasfa/features/auth/auth_service.dart';
import 'package:wasfa/features/auth/firebase_auth_backend.dart';
import 'package:wasfa/features/family/auto_whatsapp_escalation_service.dart';
import 'package:wasfa/features/family/family_contacts_storage.dart';
import 'package:wasfa/features/medicines/medicine_storage.dart';
import 'package:wasfa/features/reminders/dose_tracking.dart';
import 'package:wasfa/features/reminders/notification_gateway.dart';
import 'package:wasfa/features/reminders/reminder_settings_storage.dart';
import 'package:wasfa/screens/home_screen.dart';
import 'package:wasfa/wasfa_app.dart';

void main() {
  test('notification timezone follows the device IANA timezone', () async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('flutter_timezone');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => 'Asia/Kolkata',
    );
    tz_data.initializeTimeZones();
    final original = tz.local;
    addTearDown(() {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      tz.setLocalLocation(original);
    });
    await FlutterLocalNotificationGateway().updateLocalTimezone();
    expect(tz.local.name, 'Asia/Kolkata');
    final reminder = tz.TZDateTime(tz.local, 2026, 12, 11, 9);
    expect(reminder.toUtc(), DateTime.utc(2026, 12, 11, 3, 30));
  });

  testWidgets(
    'account login schedules synced alarms and sign-out removes them',
    (tester) async {
      final root = _Store();
      await root.write('wasfa.onboarding.v1', 'complete');
      final cloud = _Cloud();
      final seed = AccountStore(root: _Store(), uid: 'uid_2', cloud: cloud);
      final medicine = _medicine('Synced prescription');
      await SharedPreferencesMedicineStorage(store: seed)
          .saveMedicines([medicine]);
      await ReminderSettingsStorage(store: seed).setMedicine(
        medicine.persistenceKey,
        const MedicationReminderSettings(
          enabled: true,
          times: ['09:15', '18:45'],
        ),
      );
      await seed.sync();
      seed.close();
      final alarms = _RecordingNotificationGateway();
      final knowledge = DrugKnowledgeService(entries: const []);
      await tester.pumpWidget(
        WasfaApp(
          localKeyValueStore: root,
          authBackend: FirebaseAuthBackend(
            _FirebaseAuth(),
            _Profiles(),
            google: _Google(),
          ),
          accountCloud: cloud,
          notificationGateway: alarms,
          drugKnowledgeService: knowledge,
          drugInteractionService: DrugInteractionService(
            knowledge: knowledge,
            rules: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final signIn = find.text('المتابعة باستخدام Google');
      await tester.ensureVisible(signIn);
      await tester.tap(signIn);
      await tester.pumpAndSettle();
      expect(await root.read(activeAccountKey), 'uid_2');
      expect(
        alarms.scheduled.values.map((item) => item['accountUid']),
        everyElement('uid_2'),
      );
      expect(
        alarms.scheduled.values.map((item) => item['time']),
        unorderedEquals(['09:15', '18:45']),
      );
      await tester.tap(find.text('حسابي'));
      await tester.pumpAndSettle();
      final signOut = find.text('تسجيل الخروج');
      await tester.scrollUntilVisible(
        signOut.hitTestable(),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const PageStorageKey<String>('account-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(signOut.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: find.byType(AlertDialog), matching: signOut),
      );
      await tester.pumpAndSettle();
      expect(await root.read(activeAccountKey), signedOutAccount);
      expect(alarms.scheduled, isEmpty);
      expect(find.byType(HomeScreen), findsNothing);
    },
  );

  test(
    'email signup updates Firebase Auth and creates a Firestore profile',
    () async {
      final native = _FirebaseAuth();
      final db = _Profiles();
      final auth = AuthService(
        backend: FirebaseAuthBackend(native, db, google: _Google()),
      );
      addTearDown(auth.dispose);

      final created = await auth.createAccount(
        name: ' Nora Amin ',
        email: 'Nora@example.com',
        password: 'valid123',
      );
      expect(created.displayName, 'Nora Amin');
      expect(native.currentUser?.displayName, 'Nora Amin');
      final document = db.docs['users/uid_1']!;
      expect(document['uid'], 'uid_1');
      expect(document['name'], 'Nora Amin');
      expect(document['email'], 'nora@example.com');
      expect(document['provider'], 'password');
      expect(document['createdAt'], isA<FieldValue>());
      expect(document['updatedAt'], isA<FieldValue>());

      await auth.signOut();
      final loggedIn = await auth.signIn(
        email: 'NORA@example.com',
        password: 'valid123',
      );
      expect(loggedIn.uid, created.uid);
      expect(loggedIn.displayName, created.displayName);
      expect(db.docs['users/uid_1']!['createdAt'], same(document['createdAt']));
      expect(native.signOutCount, 1);
    },
  );

  test(
    'Google v7 uses the ID token and stores the real name and photo',
    () async {
      final native = _FirebaseAuth();
      final db = _Profiles();
      final google = _Google();
      final auth = AuthService(
        backend: FirebaseAuthBackend(native, db, google: google),
      );
      addTearDown(auth.dispose);

      final user = await auth.continueWithGoogle();
      expect(user.displayName, 'Mona Google');
      expect(user.email, 'mona@example.com');
      expect(user.photoUrl, 'https://example.test/avatar.jpg');
      expect(native.googleToken, 'fake-id-token');
      expect(db.docs['users/uid_2'], containsPair('name', 'Mona Google'));
      expect(db.docs['users/uid_2'], containsPair('provider', 'google.com'));
      expect(db.docs['users/uid_2'], containsPair('photoUrl', user.photoUrl));
      await auth.signOut();
      expect(google.initializations, 1);
      expect(google.signOutCount, 1);
      expect(native.signOutCount, 1);
      expect(auth.currentUser, isNull);
    },
  );

  test('auth maps Firebase errors and Google cancellation without changing the session', () async {
    final native = _FirebaseAuth();
    final google = _Google();
    final auth = AuthService(
      backend: FirebaseAuthBackend(native, _Profiles(), google: google),
    );
    addTearDown(auth.dispose);

    for (final (sdkCode, code) in [
      ('email-already-in-use', 'emailUsed'),
      ('invalid-credential', 'loginFailed'),
      ('wrong-password', 'loginFailed'),
      ('user-not-found', 'userNotFound'),
      ('weak-password', 'weakPassword'),
      ('network-request-failed', 'networkError'),
    ]) {
      native.error = sdkCode;
      await expectLater(
        auth.createAccount(
          name: 'Nora',
          email: 'a@example.com',
          password: '123',
        ),
        throwsA(
          isA<AuthException>().having((error) => error.code, 'code', code),
        ),
      );
    }

    for (final (exception, code) in [
      (
        const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
        'googleCancelled',
      ),
      (
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.unknownError,
          description: 'ApiException: 10',
        ),
        'googleConfiguration',
      ),
    ]) {
      google.error = exception;
      await expectLater(
        auth.continueWithGoogle(),
        throwsA(
          isA<AuthException>().having((error) => error.code, 'code', code),
        ),
      );
      expect(auth.currentUser, isNull);
    }
  });

  test(
    'offline data and the durable outbox stay isolated across account changes',
    () async {
      final root = _Store();
      final cloud = _Cloud()..offline = true;
      final native = _FirebaseAuth();
      final auth = AuthService(
        backend: FirebaseAuthBackend(native, _Profiles(), google: _Google()),
      );
      addTearDown(auth.dispose);
      final userA = await auth.createAccount(
        name: 'Nora',
        email: 'nora@example.com',
        password: 'valid123',
      );
      final a = AccountStore(root: root, uid: userA.uid!, cloud: cloud);
      final today = DateTime.now();
      final medicine = _medicine('Medicine A');
      final taken = DoseTracking.doseOccurrenceKey(
        medicine.persistenceKey,
        today,
        '09:00',
      );
      final skipped = DoseTracking.doseOccurrenceKey(
        medicine.persistenceKey,
        today,
        '21:00',
      );
      await SharedPreferencesMedicineStorage(store: a)
          .saveMedicines([medicine]);
      await ReminderSettingsStorage(store: a).setMedicine(
        medicine.persistenceKey,
        const MedicationReminderSettings(
          enabled: true,
          times: ['09:00', '21:00'],
        ),
      );
      final doses = DoseAdherenceStore(store: a);
      await Future.wait([doses.markTaken(taken), doses.markSkipped(skipped)]);
      await SharedPreferencesFamilyContactsStorage(store: a).save([
        const FamilyContact(
          name: 'Caregiver A',
          phone: '01012345678',
          isPrimary: true,
        ),
      ]);
      await const AutoEscalationSettings(
        metaAccessToken: 'local-only-meta-token',
      ).save(a);
      await a.sync();
      a.close();

      await auth.signOut();
      final userB = await auth.continueWithGoogle();
      final b = AccountStore(root: root, uid: userB.uid!, cloud: cloud);
      expect(userB.uid, 'uid_2');
      expect(
        (await SharedPreferencesMedicineStorage(store: b).load()).medicines,
        isEmpty,
      );
      expect(await DoseAdherenceStore(store: b).load(), isEmpty);
      expect(
        await SharedPreferencesFamilyContactsStorage(store: b).load(),
        isEmpty,
      );
      expect((await AutoEscalationSettings.load(b)).metaAccessToken, isEmpty);
      await SharedPreferencesMedicineStorage(store: b)
          .saveMedicines([_medicine('Medicine B')]);
      await b.sync();
      b.close();

      await auth.signOut();
      final returned = await auth.signIn(
        email: 'nora@example.com',
        password: 'valid123',
      );
      final reopened = AccountStore(
        root: root,
        uid: returned.uid!,
        cloud: cloud,
      );
      expect(
        (await SharedPreferencesMedicineStorage(
          store: reopened,
        ).load()).medicines.single.brandName,
        'Medicine A',
      );
      expect(
        (await DoseAdherenceStore(
          store: reopened,
        ).load()).map((record) => record.skipped),
        unorderedEquals([false, true]),
      );
      expect(
        (await SharedPreferencesFamilyContactsStorage(
          store: reopened,
        ).load()).single.name,
        'Caregiver A',
      );

      cloud.offline = false;
      await reopened.sync(pull: true);
      expect(
        cloud.docs['uid_1/medicines']!.values.single['schedule'],
        containsPair('times', ['09:00', '21:00']),
      );
      expect(cloud.docs['uid_1/dose_logs'], hasLength(2));
      expect(cloud.docs['uid_1/family_contacts'], hasLength(1));
      expect(jsonEncode(cloud.docs), isNot(contains('local-only-meta-token')));
      expect(cloud.docs['uid_2/medicines'], isNull);

      final cleanDevice = AccountStore(
        root: _Store(),
        uid: 'uid_1',
        cloud: cloud,
      );
      await cleanDevice.sync(pull: true);
      expect(
        (await SharedPreferencesMedicineStorage(
          store: cleanDevice,
        ).load()).medicines.single.brandName,
        'Medicine A',
      );
      expect(
        (await ReminderSettingsStorage(
          store: cleanDevice,
        ).load())[medicine.persistenceKey]?.times,
        ['09:00', '21:00'],
      );
      expect(await DoseAdherenceStore(store: cleanDevice).load(), hasLength(2));
      expect(
        (await SharedPreferencesFamilyContactsStorage(
          store: cleanDevice,
        ).load()).single.isPrimary,
        isTrue,
      );
      reopened.close();
      cleanDevice.close();
    },
  );

  test(
    'a server snapshot cannot overwrite a newer offline-first edit',
    () async {
      final cloud = _Cloud();
      final account = AccountStore(root: _Store(), uid: 'uid_1', cloud: cloud);
      addTearDown(account.close);
      final medicines = SharedPreferencesMedicineStorage(store: account);
      await medicines.saveMedicines([_medicine('Initial medicine')]);
      await account.sync();

      final snapshotCaptured = Completer<void>();
      final releaseSnapshot = Completer<void>();
      cloud.afterRead = (collection) async {
        if (collection != 'medicines') return;
        snapshotCaptured.complete();
        await releaseSnapshot.future;
      };
      final pull = account.sync(pull: true);
      await snapshotCaptured.future;
      await medicines.saveMedicines([_medicine('New medicine')]);
      expect(
        (await medicines.load()).medicines.single.brandName,
        'New medicine',
      );
      releaseSnapshot.complete();
      await pull;

      expect(
        (await medicines.load()).medicines.single.brandName,
        'New medicine',
      );
      final document = cloud.docs['uid_1/medicines']!.values.single;
      expect(
        PrescriptionMedicine.fromJson(document['medicine']).brandName,
        'New medicine',
      );
    },
  );

  testWidgets(
    'a canceled Google picker stays on sign-in and a successful retry loads account data',
    (tester) async {
      final root = _Store();
      await root.write('wasfa.onboarding.v1', 'complete');
      final cloud = _Cloud();
      final seed = AccountStore(root: _Store(), uid: 'uid_2', cloud: cloud);
      await SharedPreferencesMedicineStorage(store: seed)
          .saveMedicines([_medicine('Remote Medicine')]);
      await seed.sync();
      seed.close();
      final google = _Google()
        ..error = const GoogleSignInException(
          code: GoogleSignInExceptionCode.canceled,
        );
      final knowledge = DrugKnowledgeService(entries: const []);
      await tester.pumpWidget(
        WasfaApp(
          localKeyValueStore: root,
          authBackend: FirebaseAuthBackend(
            _FirebaseAuth(),
            _Profiles(),
            google: google,
          ),
          accountCloud: cloud,
          notificationGateway: const NoopNotificationGateway(),
          drugKnowledgeService: knowledge,
          drugInteractionService: DrugInteractionService(
            knowledge: knowledge,
            rules: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final googleButton = find.text('المتابعة باستخدام Google');
      await tester.ensureVisible(googleButton);
      await tester.tap(googleButton);
      await tester.pumpAndSettle();
      expect(
        find.text('أُلغيت نافذة تسجيل الدخول بحساب Google.'),
        findsOneWidget,
      );
      expect(find.byType(HomeScreen), findsNothing);

      google.error = null;
      await tester.ensureVisible(googleButton);
      await tester.tap(googleButton);
      await tester.pumpAndSettle();
      final home = tester.widget<HomeScreen>(find.byType(HomeScreen));
      expect(home.authService.currentUser?.displayName, 'Mona Google');
      expect(home.medicines.value.single.brandName, 'Remote Medicine');
      expect(tester.takeException(), isNull);
    },
  );
}

PrescriptionMedicine _medicine(String name) =>
    demoPrescription(languageCode: 'en').medicines.first
        .copyWith(brandName: name);

class _RecordingNotificationGateway extends NoopNotificationGateway {
  final scheduled = <int, Map<String, dynamic>>{};

  @override
  Future<void> schedule({
    required ReminderNotification notification,
    required DateTime scheduledAt,
    required ReminderScheduleMode mode,
    required bool repeatsDaily,
  }) async {
    scheduled[notification.id] = decodeReminderPayload(notification.payload)!;
  }

  @override
  Future<void> cancel(int id) async {
    scheduled.remove(id);
  }
}

class _Store implements LocalKeyValueStore {
  final _values = <String, String>{};
  @override
  Future<String?> read(String key) async => _values[key];
  @override
  Future<void> write(String key, String value) async => _values[key] = value;
  @override
  Future<void> remove(String key) async => _values.remove(key);
  @override
  Future<void> clearWasfaData() async => _values.clear();
}

class _Offline implements Exception {}

class _Cloud implements AccountCloud {
  bool offline = false;
  Future<void> Function(String collection)? afterRead;
  final docs = <String, Map<String, CloudDocument>>{};

  @override
  Future<Map<String, CloudDocument>> read(String uid, String collection) async {
    if (offline) throw _Offline();
    final snapshot = Map<String, CloudDocument>.of(
      docs['$uid/$collection'] ?? {},
    );
    await afterRead?.call(collection);
    return snapshot;
  }

  @override
  Future<void> apply(
    String uid,
    String collection,
    CloudChanges changes,
  ) async {
    if (offline) throw _Offline();
    final target = docs.putIfAbsent('$uid/$collection', () => {});
    for (final entry in changes.entries) {
      if (entry.value case final value?) {
        target[entry.key] = value;
      } else {
        target.remove(entry.key);
      }
    }
  }
}

class _FirebaseAuth implements firebase.FirebaseAuth {
  final _users = <String, _User>{};
  @override
  firebase.User? currentUser;
  String? error;
  String? googleToken;
  int signOutCount = 0;

  void _validate() {
    if (error case final code?) {
      throw firebase.FirebaseAuthException(code: code);
    }
  }

  @override
  Future<firebase.UserCredential> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    _validate();
    final user = _User('uid_1', email);
    _users[email] = user;
    currentUser = user;
    return _Credential(user);
  }

  @override
  Future<firebase.UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    _validate();
    final user = _users[email]!;
    currentUser = user;
    return _Credential(user);
  }

  @override
  Future<firebase.UserCredential> signInWithCredential(
    firebase.AuthCredential credential,
  ) async {
    googleToken = (credential as firebase.OAuthCredential).idToken;
    final user = _User('uid_2', 'mona@example.com');
    currentUser = user;
    return _Credential(user);
  }

  @override
  Stream<firebase.User?> authStateChanges() => Stream.value(currentUser);

  @override
  Future<void> signOut() async {
    signOutCount++;
    currentUser = null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _User implements firebase.User {
  _User(this.uid, this.email);
  @override
  final String uid;
  @override
  final String email;
  @override
  String? displayName;
  @override
  String? get photoURL => null;
  @override
  List<firebase.UserInfo> get providerData => [];
  @override
  Future<void> updateDisplayName(String? displayName) async =>
      this.displayName = displayName;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Credential implements firebase.UserCredential {
  _Credential(this.user);
  @override
  final firebase.User user;
  @override
  firebase.AdditionalUserInfo? get additionalUserInfo => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Google implements GoogleSignIn {
  GoogleSignInException? error;
  int initializations = 0;
  int signOutCount = 0;
  @override
  Future<void> initialize({
    String? clientId,
    String? serverClientId,
    String? nonce,
    String? hostedDomain,
  }) async {
    initializations++;
  }

  @override
  Future<GoogleSignInAccount> authenticate({
    List<String> scopeHint = const [],
  }) async {
    if (error case final exception?) throw exception;
    return _GoogleAccount();
  }

  @override
  Future<void> signOut() async => signOutCount++;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GoogleAccount implements GoogleSignInAccount {
  @override
  String get displayName => 'Mona Google';
  @override
  String get photoUrl => 'https://example.test/avatar.jpg';
  @override
  GoogleSignInAuthentication get authentication =>
      const GoogleSignInAuthentication(idToken: 'fake-id-token');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Profiles implements FirebaseFirestore {
  final docs = <String, Map<String, dynamic>>{};
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Collection(this, path);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// These test doubles implement only the SDK calls used by the profile backend.
// ignore: subtype_of_sealed_class
class _Collection implements CollectionReference<Map<String, dynamic>> {
  _Collection(this.db, this.path);
  final _Profiles db;
  @override
  final String path;
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _Document(db, '${this.path}/$path');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ignore: subtype_of_sealed_class
class _Document implements DocumentReference<Map<String, dynamic>> {
  _Document(this.db, this.path);
  final _Profiles db;
  @override
  final String path;
  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async => _Snapshot(db.docs[path]);
  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    db.docs[path] = {...?db.docs[path], ...data};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ignore: subtype_of_sealed_class
class _Snapshot implements DocumentSnapshot<Map<String, dynamic>> {
  _Snapshot(this.fields);
  final Map<String, dynamic>? fields;
  @override
  bool get exists => fields != null;
  @override
  SnapshotMetadata get metadata => _Metadata();
  @override
  Map<String, dynamic>? data() => fields;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Metadata implements SnapshotMetadata {
  @override
  bool get isFromCache => false;
  @override
  bool get hasPendingWrites => false;
}
