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

class AuthWrapper extends StatelessWidget {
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
    final authService = AuthService();

    return StreamBuilder<User?>(
      initialData: hasPreResolved ? preResolvedUser : FirebaseAuth.instance.currentUser,
      stream: authService.authState,
      builder: (context, userSnapshot) {
        if (userSnapshot.connectionState == ConnectionState.waiting &&
            !hasPreResolved &&
            userSnapshot.data == null) {
          return const _BrandedAuthLoadingView(message: 'Menyiapkan akun...');
        }

        if (userSnapshot.hasError) {
          return _BrandedAuthStatusView(
            icon: Icons.wifi_off_rounded,
            title: 'Gagal Memuat Akun',
            subtitle: 'Periksa koneksi internet Anda lalu coba lagi.',
          );
        }

        final user = userSnapshot.data;
        if (user == null) {
          _syncAdminGateBypass(false);
          return _loginPage();
        }

        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: authService.userBanStatusStream(user.uid),
          builder: (context, snapshot) {
            final bool waitingLiveBan = !snapshot.hasData;
            if (waitingLiveBan && !hasPreResolved) {
              return const _BrandedAuthLoadingView(message: 'Memverifikasi sesi...');
            }

            final userData = snapshot.data?.data();
            final isBanned = waitingLiveBan
                ? preResolvedBanned
                : (userData?['isBanned'] == true);

            if (isBanned) {
              WidgetsBinding.instance.addPostFrameCallback((_) async {
                await authService.signOut();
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

            if (waitingLiveBan && hasPreResolved) {
              _syncAdminGateBypass(preResolvedRole == 'admin');
              return preResolvedRole == 'admin'
                  ? const DashboardOverviewPage()
                  : const HomePage();
            }

            return FutureBuilder<String?>(
              initialData: hasPreResolved ? preResolvedRole : null,
              future: authService.getUserRole(user.uid),
              builder: (context, roleSnapshot) {
                if (!roleSnapshot.hasData &&
                    roleSnapshot.connectionState == ConnectionState.waiting &&
                    !hasPreResolved) {
                  return const _BrandedAuthLoadingView(
                    message: 'Memuat beranda...',
                  );
                }

                final role = roleSnapshot.data ?? preResolvedRole;
                _syncAdminGateBypass(role == 'admin');
                if (role == 'admin') {
                  return const DashboardOverviewPage();
                }
                return const HomePage();
              },
            );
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
