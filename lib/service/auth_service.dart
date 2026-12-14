import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../firebase_options.dart';
import 'app_lock_service.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  // TODO(ios-appstore): If distributed on the App Store alongside Google Sign-In,
  // Apple Guideline 4.8 requires adding Sign in with Apple (sign_in_with_apple).
  final GoogleSignIn? _googleSignIn = kIsWeb
      ? null
      : GoogleSignIn(
          clientId: defaultTargetPlatform == TargetPlatform.iOS
              ? DefaultFirebaseOptions.ios.iosClientId
              : null,
        );

  String? lastAuthError;

  Stream<User?> get authState => _auth.authStateChanges();
  Stream<DocumentSnapshot<Map<String, dynamic>>> userBanStatusStream(
    String uid,
  ) {
    return FirebaseFirestore.instance.collection('users').doc(uid).snapshots();
  }

  Future<String?> loginWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final UserCredential userCredential = await _auth
          .signInWithEmailAndPassword(email: email, password: password);

      if (!userCredential.user!.emailVerified) {
        await _auth.signOut();
        return "Email belum diverifikasi. Silakan cek email Anda.";
      }

      // 🔒 Cek apakah user diblokir
      final isBanned = await _isUserBanned(userCredential.user!.uid);
      if (isBanned) {
        await _auth.signOut();
        return "Akun Anda telah diblokir oleh admin.";
      }

      await _createOrUpdateUser(userCredential.user!);
      return null;
    } on FirebaseAuthException catch (e) {
      return _getFirebaseErrorMessage(e);
    } catch (e) {
      return "Terjadi kesalahan: $e";
    }
  }

  Future<String?> registerWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final UserCredential userCredential = await _auth
          .createUserWithEmailAndPassword(email: email, password: password);

      await userCredential.user?.sendEmailVerification();
      await _createOrUpdateUser(userCredential.user!);
      await _auth.signOut();
      return null;
    } on FirebaseAuthException catch (e) {
      return _getFirebaseErrorMessage(e);
    } catch (e) {
      return "Terjadi kesalahan: $e";
    }
  }

  Future<String?> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
      return null;
    } on FirebaseAuthException catch (e) {
      return _getFirebaseErrorMessage(e);
    } catch (e) {
      return "Terjadi kesalahan: $e";
    }
  }

  Future<User?> signInWithGoogle() async {
    lastAuthError = null;
    try {
      UserCredential userCredential;
      if (kIsWeb) {
        final googleProvider = GoogleAuthProvider();
        googleProvider.setCustomParameters({'prompt': 'select_account'});
        userCredential = await _auth.signInWithPopup(googleProvider);
      } else {
        AppLockService.instance.suppressAutoLockFor(const Duration(seconds: 120));
        GoogleSignInAccount? googleUser;
        try {
          googleUser = await _googleSignIn?.signIn();
        } finally {
          AppLockService.instance.clearLockSuppression();
        }
        if (googleUser == null) return null;

        final googleAuth = await googleUser.authentication;
        final credential = GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken,
        );

        userCredential = await _auth.signInWithCredential(credential);
      }

      final user = userCredential.user;
      if (user != null) {
        final isBanned = await _isUserBanned(user.uid);
        if (isBanned) {
          await signOut();
          throw FirebaseAuthException(
            code: "user-disabled",
            message: "Akun Anda telah diblokir oleh admin.",
          );
        }

        await _createOrUpdateUser(user);
      }

      return user;
    } on FirebaseAuthException catch (e) {
      lastAuthError = e.message ?? e.code;
      rethrow;
    } on PlatformException catch (e) {
      final msg = (e.message ?? '').trim();
      lastAuthError = msg.isNotEmpty ? '${e.code}: $msg' : e.code;
      debugPrint('❌ Google Sign-In PlatformException: $lastAuthError');
      return null;
    } catch (e) {
      lastAuthError = e.toString();
      debugPrint('❌ Google Sign-In error: $e');
      return null;
    }
  }

  Future<void> signOut() async {
    try {
      await _auth.signOut();
      if (!kIsWeb) {
        await _googleSignIn?.signOut();
      }
    } catch (e) {
      debugPrint('❌ Logout error: $e');
    }
  }

  User? get currentUser => _auth.currentUser;

  Future<void> _createOrUpdateUser(User user) async {
    final userDoc = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid);
    final docSnapshot = await userDoc.get();

    final googleName = user.displayName?.trim() ?? '';
    final emailName = user.email != null && user.email!.contains('@')
        ? user.email!.split('@')[0].trim()
        : '';
    final resolvedName = googleName.isNotEmpty
        ? googleName
        : (emailName.isNotEmpty ? emailName : 'User${user.uid.substring(0, 5)}');
    final googlePhoto = user.photoURL?.trim() ?? '';

    if (!docSnapshot.exists) {
      await userDoc.set({
        'uid': user.uid,
        'email': user.email,
        'username': resolvedName.toLowerCase().replaceAll(' ', '_'),
        'displayName': resolvedName,
        'photoUrl': googlePhoto,
        'role': 'user',
        'isBanned': false,
        'createdAt': FieldValue.serverTimestamp(),
        'lastLogin': FieldValue.serverTimestamp(),
      });
    } else {
      final existingData = docSnapshot.data() ?? {};
      final Map<String, dynamic> updates = {
        'lastLogin': FieldValue.serverTimestamp(),
      };

      // Sinkronkan foto Google asli jika di Firestore masih kosong atau placeholder
      final currentPhoto = (existingData['photoUrl'] as String?)?.trim() ?? '';
      if (googlePhoto.isNotEmpty &&
          (currentPhoto.isEmpty ||
              currentPhoto.contains('dicebear.com') ||
              currentPhoto.contains('default_profile'))) {
        updates['photoUrl'] = googlePhoto;
      }

      // Sinkronkan nama Google asli jika di Firestore masih default 'Pengguna Nimexx'
      final currentName = (existingData['displayName'] as String?)?.trim() ?? '';
      if (googleName.isNotEmpty &&
          (currentName.isEmpty ||
              currentName == 'Pengguna Nimexx' ||
              currentName.startsWith('User'))) {
        updates['displayName'] = googleName;
      }

      await userDoc.set(updates, SetOptions(merge: true));
    }
  }

  Future<String?> getUserRole(String uid) async {
    final doc =
        await FirebaseFirestore.instance.collection('users').doc(uid).get();
    return doc.data()?['role'] ?? 'user';
  }

  // 🔒 Tambahan: Cek apakah user diblokir
  Future<bool> _isUserBanned(String uid) async {
    final doc =
        await FirebaseFirestore.instance.collection('users').doc(uid).get();
    return doc.data()?['isBanned'] == true;
  }

  Future<void> _deleteCollectionDocs(
    Query<Map<String, dynamic>> query,
  ) async {
    final db = FirebaseFirestore.instance;
    while (true) {
      final snap = await query.limit(400).get();
      if (snap.docs.isEmpty) break;
      final batch = db.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
      if (snap.docs.length < 400) break;
    }
  }

  /// Menghapus permanen seluruh data akun di Firestore dan akun Firebase Auth.
  /// Mengembalikan `null` jika sukses, `'requires-recent-login'` jika sesi
  /// email/password terlalu lama dan perlu memasukkan ulang kata sandi,
  /// atau pesan kesalahan bila gagal.
  Future<String?> deleteCurrentAccount({String? password}) async {
    final user = _auth.currentUser;
    if (user == null) {
      return 'Sesi pengguna tidak ditemukan. Silakan masuk kembali.';
    }

    try {
      final providerIds = user.providerData.map((p) => p.providerId).toSet();
      final lastSignIn = user.metadata.lastSignInTime;
      final isSessionStale = lastSignIn == null ||
          DateTime.now().difference(lastSignIn).inMinutes >= 4;

      if (password != null && password.trim().isNotEmpty && user.email != null) {
        final cred = EmailAuthProvider.credential(
          email: user.email!,
          password: password.trim(),
        );
        await user.reauthenticateWithCredential(cred);
      } else if (isSessionStale) {
        if (providerIds.contains('google.com')) {
          if (kIsWeb) {
            final googleProvider = GoogleAuthProvider();
            googleProvider.setCustomParameters({'prompt': 'select_account'});
            await user.reauthenticateWithPopup(googleProvider);
          } else {
            final googleUser = await _googleSignIn?.signIn();
            if (googleUser == null) {
              return 'Verifikasi ulang Google dibatalkan.';
            }
            final googleAuth = await googleUser.authentication;
            final cred = GoogleAuthProvider.credential(
              accessToken: googleAuth.accessToken,
              idToken: googleAuth.idToken,
            );
            await user.reauthenticateWithCredential(cred);
          }
        } else {
          return 'requires-recent-login';
        }
      }

      final db = FirebaseFirestore.instance;
      final userRef = db.collection('users').doc(user.uid);
      final historyRootRef = db.collection('watch_history').doc(user.uid);

      for (final sub in const ['favorites', 'notifications', 'user_comments']) {
        try {
          await _deleteCollectionDocs(userRef.collection(sub));
        } catch (e) {
          debugPrint('⚠️ Gagal membersihkan subkoleksi $sub: $e');
        }
      }

      try {
        await _deleteCollectionDocs(historyRootRef.collection('history'));
        await historyRootRef.delete();
      } catch (e) {
        debugPrint('⚠️ Gagal membersihkan watch_history: $e');
      }

      await userRef.delete();
      await user.delete();

      if (!kIsWeb) {
        try {
          await _googleSignIn?.signOut();
        } catch (_) {}
      }
      return null;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        return 'requires-recent-login';
      }
      return _getFirebaseErrorMessage(e);
    } catch (e) {
      return 'Gagal menghapus akun: $e';
    }
  }

  String _getFirebaseErrorMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return "Format email salah.";
      case 'invalid-credential':
        return "Email atau password salah.";
      case 'user-disabled':
        return "Akun ini dinonaktifkan.";
      case 'user-not-found':
        return "Pengguna tidak ditemukan.";
      case 'wrong-password':
        return "Password salah.";
      case 'email-already-in-use':
        return "Email sudah digunakan.";
      case 'weak-password':
        return "Password terlalu lemah.";
      case 'too-many-requests':
        return "Terlalu banyak percobaan. Coba beberapa saat lagi.";
      case 'network-request-failed':
        return "Koneksi internet bermasalah.";
      default:
        return e.message ?? "Terjadi kesalahan autentikasi.";
    }
  }
}
