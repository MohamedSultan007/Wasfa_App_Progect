import 'package:cloud_firestore/cloud_firestore.dart';

import 'account_store.dart';

class FirestoreAccountCloud implements AccountCloud {
  FirestoreAccountCloud(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<CloudDocument> _collection(String uid, String name) =>
      _firestore.collection('users').doc(uid).collection(name);

  @override
  Future<Map<String, CloudDocument>> read(String uid, String collection) async {
    final snapshot = await _collection(
      uid,
      collection,
    ).get(const GetOptions(source: Source.server));
    return {for (final document in snapshot.docs) document.id: document.data()};
  }

  @override
  Future<void> apply(
    String uid,
    String collection,
    CloudChanges changes,
  ) async {
    final reference = _collection(uid, collection);
    final entries = changes.entries.toList();
    for (var start = 0; start < entries.length; start += 450) {
      final batch = _firestore.batch();
      for (final change in entries.skip(start).take(450)) {
        final document = reference.doc(change.key);
        if (change.value case final data?) {
          batch.set(document, data);
        } else {
          batch.delete(document);
        }
      }
      await batch.commit();
    }
  }
}
