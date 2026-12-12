import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase;
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'auth_service.dart';

class FirebaseAuthBackend implements AuthBackend {
  FirebaseAuthBackend(this._auth, this._firestore, {GoogleSignIn? google})
    : _google = google ?? GoogleSignIn.instance;

  final firebase.FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final GoogleSignIn _google;
  Future<void>? _googleInitialization;

  Future<void> _initializeGoogle() async {
    try {
      await (_googleInitialization ??= _google.initialize());
    } catch (_) {
      _googleInitialization = null;
      rethrow;
    }
  }

  @override
  Future<WasfaUser?> restore() async {
    final user = await _auth.authStateChanges().first;
    return user == null ? null : _profile(user);
  }

  @override
  Future<WasfaUser> create(String name, String email, String password) =>
      _translate(() async {
        final credentials = await _auth.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
        final user = credentials.user!;
        await user.updateDisplayName(name);
        return _profile(user, name: name, provider: 'password', creating: true);
      });

  @override
  Future<WasfaUser> signIn(String email, String password) =>
      _translate(() async {
        final credentials = await _auth.signInWithEmailAndPassword(
          email: email,
          password: password,
        );
        return _profile(credentials.user!);
      });

  @override
  Future<WasfaUser> signInWithGoogle() => _translate(() async {
    await _initializeGoogle();
    final account = await _google.authenticate();
    final token = account.authentication.idToken;
    if (token == null) throw const AuthException('googleConfiguration');
    final credentials = await _auth.signInWithCredential(
      firebase.GoogleAuthProvider.credential(idToken: token),
    );
    return _profile(
      credentials.user!,
      name: account.displayName,
      photoUrl: account.photoUrl,
      provider: 'google.com',
      creating: credentials.additionalUserInfo?.isNewUser ?? false,
    );
  });

  @override
  Future<WasfaUser> updateProfile(String name, String? email) =>
      _translate(() async {
        final user = _auth.currentUser;
        if (user == null) throw const AuthException('loginFailed');
        if (email != null && email.isNotEmpty && email != user.email) {
          await user.verifyBeforeUpdateEmail(email);
        }
        await user.updateDisplayName(name);
        return _profile(user, name: name);
      });

  @override
  Future<void> signOut() => _translate(() async {
    await _auth.signOut();
    try {
      await _initializeGoogle();
      await _google.signOut();
    } on Exception {
      // Firebase has already ended this session, even if Google was unavailable.
    }
  });

  Future<WasfaUser> _profile(
    firebase.User user, {
    String? name,
    String? photoUrl,
    String? provider,
    bool creating = false,
  }) async {
    final document = _firestore.collection('users').doc(user.uid);
    Map<String, dynamic>? saved;
    var canCreate = creating;
    if (!creating) {
      try {
        final snapshot = await document.get().timeout(
          const Duration(seconds: 3),
        );
        saved = snapshot.data();
        canCreate = !snapshot.exists && !snapshot.metadata.isFromCache;
      } on Exception {
        // Auth persists offline. Its profile is the fallback for a cold cache.
      }
    }

    final displayName = _firstText([
      name,
      saved?['name'] as String?,
      user.displayName,
      user.email,
      user.uid,
    ]);
    final photo = photoUrl ?? user.photoURL ?? saved?['photoUrl'] as String?;
    final method =
        provider ??
        saved?['provider'] as String? ??
        user.providerData.firstOrNull?.providerId ??
        'password';
    final profile = WasfaUser(
      uid: user.uid,
      displayName: displayName,
      email: user.email,
      photoUrl: photo,
      isGuest: false,
    );
    final fields = <String, Object?>{
      'uid': user.uid,
      'name': displayName,
      'email': user.email,
      'provider': method,
      'photoUrl': photo,
      if (canCreate) 'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    // Native Firestore queues the write offline. Keep auth independent of its acknowledgement.
    final write = !canCreate && saved == null
        ? _firestore.runTransaction<void>((transaction) async {
            final existing = await transaction.get(document);
            transaction.set(document, {
              ...fields,
              if (!existing.exists) 'createdAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
          })
        : document.set(fields, SetOptions(merge: true));
    unawaited(
      write.catchError((Object error) {
        // A later sign-in will reconcile the profile against Firebase Auth.
      }),
    );
    return profile;
  }

  String _firstText(List<String?> values) => values
      .whereType<String>()
      .map((value) => value.trim())
      .firstWhere((value) => value.isNotEmpty);

  Future<T> _translate<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on firebase.FirebaseAuthException catch (error) {
      throw AuthException(switch (error.code) {
        'email-already-in-use' => 'emailUsed',
        'invalid-credential' || 'wrong-password' => 'loginFailed',
        'user-not-found' => 'userNotFound',
        'weak-password' => 'weakPassword',
        'network-request-failed' => 'networkError',
        'requires-recent-login' => 'recentLogin',
        _ => 'unavailable',
      });
    } on GoogleSignInException catch (error) {
      final detail = (error.description ?? '').toLowerCase();
      if (error.code == GoogleSignInExceptionCode.clientConfigurationError ||
          error.code == GoogleSignInExceptionCode.providerConfigurationError ||
          detail.contains('apiexception: 10') ||
          detail.contains('developer_error')) {
        throw const AuthException('googleConfiguration');
      }
      if (detail.contains('network')) throw const AuthException('networkError');
      if (error.code == GoogleSignInExceptionCode.canceled ||
          error.code == GoogleSignInExceptionCode.interrupted) {
        throw const AuthException('googleCancelled');
      }
      throw const AuthException('unavailable');
    } on PlatformException catch (error) {
      final detail = '${error.code} ${error.message}'.toLowerCase();
      if (detail.contains('apiexception: 10') ||
          detail.contains('developer_error')) {
        throw const AuthException('googleConfiguration');
      }
      throw AuthException(
        detail.contains('network') ? 'networkError' : 'unavailable',
      );
    } on TimeoutException {
      throw const AuthException('networkError');
    }
  }
}
