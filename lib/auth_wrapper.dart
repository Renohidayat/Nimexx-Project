import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'admin/dashboard/dashboard_overview_page.dart';
import 'pages/home_page.dart';
import 'pages/login_android_page.dart';
import 'pages/login_web_page.dart';
import 'service/auth_service.dart';
import 'service/remote_config_service.dart';
import 'theme/nimexx_theme.dart';

class AuthWrapper extends StatefulWidget {
  final User? preResolvedUser;
  final bool preResolvedBanned;
  final String? preResolvedRole;
  final bool hasPreResolved;

  const AuthWrapper({
    super.key,
    this.preResolvedUser,
    this.preResolvedBanned = false,
    this.preResolvedRole,
    this.hasPreResolved = false,
  });

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  final AuthService _authService = AuthService();
  late final Stream<User?> _authStream = _authService.authState;

  String? _streamUid;
  Stream<DocumentSnapshot<Map<String, dynamic>>>? _userDocStream;
  Map<String, dynamic>? _lastUserData;
  String? _cachedRole;
  bool _roleLookupInFlight = false;

  @override
  void initState() {
    super.initState();
    if (widget.hasPreResolved) {
      _cachedRole = widget.preResolvedRole;
    }
    final initialUid = widget.preResolvedUser?.uid ??
        FirebaseAuth.instance.currentUser?.uid;
    if (initialUid != null) {
      _ensureUserStreams(initialUid);
    }
  }

  void _ensureUserStreams(String uid) {
    if (_streamUid == uid && _userDocStream != null) return;
    _streamUid = uid;
    _userDocStream = _authService.userBanStatusStream(uid);
    _lastUserData = null;
    _cachedRole = widget.hasPreResolved ? widget.preResolvedRole : null;
    _roleLookupInFlight = false;
  }

  void _ensureRoleFallback(String uid) {
    if (_cachedRole != null || _roleLookupInFlight) return;
    _roleLookupInFlight = true;
    _authService.getUserRole(uid).then((role) {
      if (!mounted || _streamUid != uid) return;
      final resolved = (role ?? '').trim().isNotEmpty ? role!.trim() : 'user';
      if (_cachedRole != resolved) {
        setState(() => _cachedRole = resolved);
      }
    }).catchError((_) {}).whenComplete(() {
      _roleLookupInFlight = false;
    });
  }

  void _syncAdminGateBypass(bool isAdmin) {
    if (RemoteConfigService.isAdminSession == isAdmin) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      RemoteConfigService.setAdminSession(isAdmin);
    });
  }

  Widget _loginPage() =>
      kIsWeb ? const WelcomeToLoginPage() : const WelcomeAndLoginAndroidPage();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      initialData: widget.hasPreResolved
          ? widget.preResolvedUser
          : FirebaseAuth.instance.currentUser,
      stream: _authStream,
      builder: (context, userSnapshot) {
        if (userSnapshot.connectionState == ConnectionState.waiting &&
            !widget.hasPreResolved &&
            userSnapshot.data == null) {
          return const _BrandedAuthLoadingView(message: 'Menyiapkan akun...');
        }

        if (userSnapshot.hasError) {
          return const _BrandedAuthStatusView(
            icon: Icons.wifi_off_rounded,
            title: 'Gagal Memuat Akun',
            subtitle: 'Periksa koneksi internet Anda lalu coba lagi.',
          );
        }

        final user = userSnapshot.data;
        if (user == null) {
          _streamUid = null;
          _userDocStream = null;
          _lastUserData = null;
          _cachedRole = null;
          _syncAdminGateBypass(false);
          return _loginPage();
        }

        // Prevent a brief Home screen flash while registerWithEmail/loginWithEmail
        // signs out an unverified email/password account.
        final isPasswordOnly = !widget.hasPreResolved &&
            user.providerData.isNotEmpty &&
            user.providerData.every((p) => p.providerId == 'password');
        if (isPasswordOnly && !user.emailVerified) {
          _syncAdminGateBypass(false);
          return _loginPage();
        }

        _ensureUserStreams(user.uid);

        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _userDocStream,
          builder: (context, snapshot) {
            if (snapshot.hasData && snapshot.data?.data() != null) {
              _lastUserData = snapshot.data!.data();
              final docRole = _lastUserData?['role']?.toString().trim();
              if (docRole != null && docRole.isNotEmpty) {
                _cachedRole = docRole;
              }
            }

            final bool waitingLiveBan =
                !snapshot.hasData && _lastUserData == null;
            if (waitingLiveBan && !widget.hasPreResolved) {
              return const _BrandedAuthLoadingView(
                message: 'Memverifikasi sesi...',
              );
            }

            final userData = snapshot.data?.data() ?? _lastUserData;
            final isBanned = waitingLiveBan
                ? widget.preResolvedBanned
                : (userData?['isBanned'] == true);

            if (isBanned) {
              WidgetsBinding.instance.addPostFrameCallback((_) async {
                await _authService.signOut();
                if (!context.mounted) return;
                Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
                  MaterialPageRoute(builder: (_) => _loginPage()),
                  (route) => false,
                );
              });

              return const _BrandedAuthStatusView(
                icon: Icons.lock_outline_rounded,
                title: 'Akun Diblokir',
                subtitle: 'Akses akun Anda sedang ditangguhkan oleh admin.',
              );
            }

            final roleFromDoc = userData?['role']?.toString().trim();
            final effectiveRole = (roleFromDoc != null && roleFromDoc.isNotEmpty)
                ? roleFromDoc
                : (_cachedRole ?? widget.preResolvedRole);

            if (effectiveRole == null && !waitingLiveBan) {
              _ensureRoleFallback(user.uid);
            }

            _syncAdminGateBypass(effectiveRole == 'admin');
            if (effectiveRole == 'admin') {
              return const DashboardOverviewPage();
            }
            return const HomePage();
          },
        );
      },
    );
  }
}

class _BrandedAuthLoadingView extends StatefulWidget {
  final String message;

  const _BrandedAuthLoadingView({required this.message});

  @override
  State<_BrandedAuthLoadingView> createState() =>
      _BrandedAuthLoadingViewState();
}

class _BrandedAuthLoadingViewState extends State<_BrandedAuthLoadingView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FadeTransition(
              opacity: Tween<double>(begin: 0.45, end: 1.0).animate(
                CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
              ),
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: NimexxColors.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: NimexxColors.accentBorder),
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: NimexxColors.accentBright,
                  size: 34,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'NIMEXX',
              style: NimexxTypography.title().copyWith(letterSpacing: 3.0),
            ),
            const SizedBox(height: 8),
            Text(
              widget.message,
              style: NimexxTypography.caption(color: NimexxColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _BrandedAuthStatusView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _BrandedAuthStatusView({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 360),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: NimexxColors.surface,
              borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
              border: Border.all(color: NimexxColors.borderSubtle),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: NimexxColors.accentSoft,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(icon, color: NimexxColors.accentBright, size: 28),
                ),
                const SizedBox(height: 16),
                Text(title, style: NimexxTypography.title(), textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(
                  subtitle,
                  style: NimexxTypography.body(),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
