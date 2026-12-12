import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'account_store.dart';
import 'firestore_account_cloud.dart';
import 'local_key_value_store.dart';

/// Background plugins run in a separate engine. Require both the on-device
/// session marker and Firebase's restored identity for a signed-in scope.
Future<AccountStore?> openBackgroundAccount(
  LocalKeyValueStore root,
  String uid,
) async {
  if (await root.read(activeAccountKey) != uid) return null;
  if (Firebase.apps.isEmpty) await Firebase.initializeApp();
  final user = await FirebaseAuth.instance.authStateChanges().first;
  if (user?.uid != uid || await root.read(activeAccountKey) != uid) return null;
  return AccountStore(
    root: root,
    uid: uid,
    cloud: FirestoreAccountCloud(FirebaseFirestore.instance),
  );
}
