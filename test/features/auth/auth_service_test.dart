import 'package:flutter_test/flutter_test.dart';
import 'package:wasfa/features/auth/auth_service.dart';

void main() {
  late AuthService authService;

  setUp(() => authService = AuthService());
  tearDown(() => authService.dispose());

  test('creates an in-memory account and signs in again', () async {
    final created = await authService.createAccount(
      name: 'Mona',
      email: 'mona@example.com',
      password: 'secure1',
    );
    expect(created.displayName, 'Mona');
    expect(created.isGuest, isFalse);

    authService.signOut();
    expect(authService.currentUser, isNull);
    final signedIn = await authService.signIn(
      email: 'MONA@example.com',
      password: 'secure1',
    );

    expect(signedIn.displayName, 'Mona');
    expect(signedIn.email, 'mona@example.com');
  });

  test('rejects duplicate accounts and invalid credentials', () async {
    await authService.createAccount(
      name: 'Mona',
      email: 'mona@example.com',
      password: 'secure1',
    );

    await expectLater(
      authService.createAccount(
        name: 'Another Mona',
        email: 'MONA@example.com',
        password: 'secure2',
      ),
      throwsA(
        isA<AuthException>().having((error) => error.code, 'code', 'emailUsed'),
      ),
    );
    await expectLater(
      authService.signIn(email: 'mona@example.com', password: 'wrong-password'),
      throwsA(
        isA<AuthException>().having(
          (error) => error.code,
          'code',
          'loginFailed',
        ),
      ),
    );
  });

  test('guest and Google demo sign-in expose local demo users', () async {
    final guest = await authService.continueAsGuest(guestName: 'Guest');
    expect(guest.isGuest, isTrue);
    expect(authService.currentUser, guest);

    final google = await authService.continueWithGoogle(
      displayName: 'Google user',
    );
    expect(google.isGuest, isFalse);
    expect(google.displayName, 'Google user');
    expect(authService.currentUser, google);
  });
}
