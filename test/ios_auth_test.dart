import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimexx/pages/login_android_page.dart';
import 'package:nimexx/service/auth_service.dart';

class _FakeAuthService implements AuthService {
  String? fakeLastAuthError;
  bool googleCalled = false;

  @override
  String? get lastAuthError => fakeLastAuthError;

  @override
  set lastAuthError(String? value) => fakeLastAuthError = value;

  @override
  Future<User?> signInWithGoogle() async {
    googleCalled = true;
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  testWidgets(
    'WelcomeAndLoginAndroidPage shows Google Sign-In only and hides Email form',
    (tester) async {
      final fakeAuth = _FakeAuthService();

      await tester.pumpWidget(
        MaterialApp(
          home: WelcomeAndLoginAndroidPage(
            authService: fakeAuth,
            initialShowLogin: true,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Masuk dengan Google'), findsOneWidget);
      expect(find.text('Masuk dengan Email'), findsNothing);
      expect(find.text('Belum punya akun? Daftar'), findsNothing);
      expect(find.text('Lupa password?'), findsNothing);
    },
  );

  testWidgets(
    'WelcomeAndLoginAndroidPage displays Google Sign-In diagnostic error cleanly',
    (tester) async {
      final fakeAuth = _FakeAuthService()
        ..fakeLastAuthError = 'sign_in_failed: canceled';

      await tester.pumpWidget(
        MaterialApp(
          home: WelcomeAndLoginAndroidPage(
            authService: fakeAuth,
            initialShowLogin: true,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Masuk dengan Google'));
      await tester.pumpAndSettle();

      expect(fakeAuth.googleCalled, isTrue);
      expect(
        find.textContaining('Login gagal: sign_in_failed: canceled'),
        findsAtLeastNWidgets(1),
      );
      expect(find.textContaining('Email & Password'), findsNothing);
    },
  );
}
