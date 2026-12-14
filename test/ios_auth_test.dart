import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimexx/pages/login_android_page.dart';
import 'package:nimexx/service/auth_service.dart';

class _FakeAuthService implements AuthService {
  String? nextLoginResult;
  String? nextRegisterResult;
  String? nextResetResult;
  String? fakeLastAuthError;

  String? lastEmail;
  String? lastPassword;
  bool loginCalled = false;
  bool registerCalled = false;
  bool googleCalled = false;

  @override
  String? get lastAuthError => fakeLastAuthError;

  @override
  set lastAuthError(String? value) => fakeLastAuthError = value;

  @override
  Future<String?> loginWithEmail({
    required String email,
    required String password,
  }) async {
    loginCalled = true;
    lastEmail = email;
    lastPassword = password;
    return nextLoginResult;
  }

  @override
  Future<String?> registerWithEmail({
    required String email,
    required String password,
  }) async {
    registerCalled = true;
    lastEmail = email;
    lastPassword = password;
    return nextRegisterResult;
  }

  @override
  Future<String?> sendPasswordReset(String email) async {
    lastEmail = email;
    return nextResetResult;
  }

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
    'WelcomeAndLoginAndroidPage supports email login validation and register flow',
    (tester) async {
      final fakeAuth = _FakeAuthService();

      await tester.pumpWidget(
        MaterialApp(
          routes: {
            '/': (_) => WelcomeAndLoginAndroidPage(
                  authService: fakeAuth,
                  initialShowLogin: true,
                ),
          },
        ),
      );
      await tester.pump();

      expect(find.text('Masuk dengan Email'), findsOneWidget);
      expect(find.text('Masuk dengan Google'), findsOneWidget);

      // Submit empty form -> shows validation messages
      await tester.tap(find.text('Masuk dengan Email'));
      await tester.pump();
      expect(find.text('Email wajib diisi'), findsOneWidget);
      expect(find.text('Password wajib diisi'), findsOneWidget);
      expect(fakeAuth.loginCalled, isFalse);

      // Switch to register mode
      await tester.tap(find.text('Belum punya akun? Daftar'));
      await tester.pump();
      expect(find.text('Daftar dengan Email'), findsOneWidget);
      expect(find.text('Konfirmasi Password'), findsOneWidget);

      // Enter valid email and matching passwords
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'otaku@nimexx.id');
      await tester.enterText(fields.at(1), 'secret123');
      await tester.enterText(fields.at(2), 'secret123');
      await tester.tap(find.text('Daftar dengan Email'));
      await tester.pumpAndSettle();

      expect(fakeAuth.registerCalled, isTrue);
      expect(fakeAuth.lastEmail, 'otaku@nimexx.id');
      expect(fakeAuth.lastPassword, 'secret123');
      expect(
        find.textContaining('Cek email (otaku@nimexx.id) untuk verifikasi'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'WelcomeAndLoginAndroidPage shows iOS fallback hint when Google Sign-In fails',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final fakeAuth = _FakeAuthService()
          ..fakeLastAuthError = 'sign_in_failed: simulator canceled';

        await tester.pumpWidget(
          MaterialApp(
            home: WelcomeAndLoginAndroidPage(
              authService: fakeAuth,
              initialShowLogin: true,
            ),
          ),
        );
        await tester.pump();

        await tester.ensureVisible(find.text('Masuk dengan Google'));
        await tester.tap(find.text('Masuk dengan Google'));
        await tester.pumpAndSettle();

        expect(fakeAuth.googleCalled, isTrue);
        expect(
          find.textContaining('Anda juga dapat masuk dengan Email & Password'),
          findsAtLeastNWidgets(1),
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
}
