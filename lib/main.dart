import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'core/storage/firestore_account_cloud.dart';
import 'features/auth/firebase_auth_backend.dart';
import 'wasfa_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp().timeout(const Duration(seconds: 8));
    final firestore = FirebaseFirestore.instance;
    runApp(
      WasfaApp(
        authBackend: FirebaseAuthBackend(FirebaseAuth.instance, firestore),
        accountCloud: FirestoreAccountCloud(firestore),
        requireCloudAuth: true,
      ),
    );
  } on Exception catch (error) {
    debugPrint('Wasfa Firebase initialization failed: ${error.runtimeType}');
    runApp(const WasfaApp(requireCloudAuth: true));
  }
}
