import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/storage/local_key_value_store.dart';

class WasfaUser {
  const WasfaUser({
    required this.displayName,
    required this.email,
    required this.isGuest,
    this.uid,
    this.photoUrl,
  });

  final String displayName;
  final String? email;
  final bool isGuest;
  final String? uid;
  final String? photoUrl;
}

class AuthException implements Exception {
  const AuthException(this.code);

  final String code;
}

abstract interface class AuthBackend {
  Future<WasfaUser?> restore();
  Future<WasfaUser> create(String name, String email, String password);
  Future<WasfaUser> signIn(String email, String password);
  Future<WasfaUser> signInWithGoogle();
  Future<WasfaUser> updateProfile(String name, String? email);
  Future<void> signOut();
}

class AuthService extends ChangeNotifier {
  AuthService({this._storage, this.backend, this.requireBackend = false});

  static const _profileKey = 'wasfa.profile.v1';

  final LocalKeyValueStore? _storage;
  final AuthBackend? backend;
  final bool requireBackend;
  bool get usesCloudAuth => backend != null || requireBackend;
  final Map<String, ({String name, String password})> _accounts = {};
  WasfaUser? _currentUser;
  Future<void> _profileSaveQueue = Future.value();

  WasfaUser? get currentUser => _currentUser;

  Future<void> restoreProfile() async {
    final remote = await backend?.restore();
    if (remote != null) {
      _setUser(remote);
      return;
    }
    final saved = await _storage?.read(_profileKey);
    if (saved == null || saved.isEmpty) return;
    final decoded = jsonDecode(saved);
    if (decoded is! Map<String, dynamic> ||
        decoded['displayName'] is! String ||
        (decoded['email'] != null && decoded['email'] is! String) ||
        decoded['isGuest'] is! bool) {
      throw const FormatException('Saved profile data is invalid.');
    }

    if (usesCloudAuth && decoded['isGuest'] != true) return;
    final name = (decoded['displayName'] as String).trim();
    if (name.isEmpty) {
      throw const FormatException('Saved profile name is empty.');
    }
    final email = (decoded['email'] as String?)?.trim();
    _currentUser = WasfaUser(
      displayName: name,
      email: email == null || email.isEmpty ? null : email,
      isGuest: decoded['isGuest'] as bool,
      uid: decoded['uid'] as String?,
      photoUrl: decoded['photoUrl'] as String?,
    );
    notifyListeners();
  }

  Future<void> flushPersistence() => _profileSaveQueue;

  Future<WasfaUser> signIn({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (backend case final remote?) {
      return _setUser(await remote.signIn(normalizedEmail, password));
    }
    if (requireBackend) throw const AuthException('unavailable');
    final account = _accounts[normalizedEmail];
    if (account == null || account.password != password) {
      throw const AuthException('loginFailed');
    }

    return _setUser(
      WasfaUser(
        displayName: account.name,
        email: normalizedEmail,
        isGuest: false,
      ),
    );
  }

  Future<WasfaUser> createAccount({
    required String name,
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (backend case final remote?) {
      return _setUser(
        await remote.create(name.trim(), normalizedEmail, password),
      );
    }
    if (requireBackend) throw const AuthException('unavailable');
    if (_accounts.containsKey(normalizedEmail)) {
      throw const AuthException('emailUsed');
    }

    _accounts[normalizedEmail] = (name: name.trim(), password: password);
    return _setUser(
      WasfaUser(
        displayName: name.trim(),
        email: normalizedEmail,
        isGuest: false,
      ),
    );
  }

  Future<WasfaUser> continueAsGuest({required String guestName}) async {
    return _setUser(
      WasfaUser(displayName: guestName, email: null, isGuest: true),
    );
  }

  Future<WasfaUser> continueWithGoogle({String? displayName}) async {
    if (backend case final remote?) {
      return _setUser(await remote.signInWithGoogle());
    }
    if (requireBackend || displayName == null) {
      throw const AuthException('unavailable');
    }
    return _setUser(
      WasfaUser(displayName: displayName, email: null, isGuest: false),
    );
  }

  Future<void> signOut() async {
    if (backend case final remote?) await remote.signOut();
    _currentUser = null;
    notifyListeners();
    _scheduleProfileSave(null);
  }

  Future<void> updateProfile({
    required String displayName,
    String? email,
  }) async {
    final user = _currentUser;
    if (user == null) throw StateError('No signed-in user to update.');

    final newName = displayName.trim();
    if (backend case final remote? when !user.isGuest) {
      _setUser(
        await remote.updateProfile(newName, email?.trim().toLowerCase()),
      );
      return;
    }
    final requestedEmail = email?.trim().toLowerCase();
    final newEmail = requestedEmail == null || requestedEmail.isEmpty
        ? user.email
        : requestedEmail;
    if (newEmail != null &&
        newEmail != user.email &&
        _accounts.containsKey(newEmail)) {
      throw const AuthException('emailUsed');
    }

    if (user.email case final oldEmail?) {
      final account = _accounts.remove(oldEmail);
      if (account != null && newEmail != null) {
        _accounts[newEmail] = (name: newName, password: account.password);
      }
    }
    _currentUser = WasfaUser(
      displayName: newName,
      email: newEmail,
      isGuest: user.isGuest,
    );
    notifyListeners();
    _scheduleProfileSave(_currentUser);
  }

  WasfaUser _setUser(WasfaUser user) {
    _currentUser = user;
    notifyListeners();
    _scheduleProfileSave(user);
    return user;
  }

  void _scheduleProfileSave(WasfaUser? user) {
    final storage = _storage;
    if (storage == null) return;
    _profileSaveQueue = _profileSaveQueue
        .then((_) {
          if (user == null) return storage.remove(_profileKey);
          return storage.write(
            _profileKey,
            jsonEncode({
              'displayName': user.displayName,
              'email': user.email,
              'isGuest': user.isGuest,
              'uid': user.uid,
              'photoUrl': user.photoUrl,
            }),
          );
        })
        .catchError((Object error, StackTrace stackTrace) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stackTrace,
              library: 'Wasfa profile persistence',
            ),
          );
        });
    unawaited(_profileSaveQueue);
  }
}
