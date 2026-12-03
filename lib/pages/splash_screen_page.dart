import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../auth_wrapper.dart';
import '../service/auth_service.dart';
import '../service/remote_config_service.dart';
import '../theme/nimexx_theme.dart';

/// Nimexx video splash screen using `assets/videos/nimexx_splash.mp4`.
/// Pre-resolves Firebase session & role in parallel while the intro plays
/// so users transition smoothly without seeing extra loading spinners.
class SplashScreenPage extends StatefulWidget {
  const SplashScreenPage({super.key});

  @override
  State<SplashScreenPage> createState() => _SplashScreenPageState();
}

class _SplashScreenPageState extends State<SplashScreenPage> {
  VideoPlayerController? _controller;
  bool _isInitialized = false;
  bool _hasNavigated = false;
  bool _videoDone = false;
  bool _sessionDone = false;
  Timer? _fallbackTimer;

  User? _resolvedUser;
  bool _resolvedBanned = false;
  String? _resolvedRole;

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(NimexxTokens.systemOverlayStyle);
    _initVideo();
    _preResolveSession();

    // Safety cap so users never get stuck even on slow cold starts
    _fallbackTimer = Timer(const Duration(milliseconds: 3600), () {
      _videoDone = true;
      _navigateToNext(force: true);
    });
  }

  Future<void> _preResolveSession() async {
    try {
      final authService = AuthService();
      await Future.wait([
        RemoteConfigService.syncGateOnLaunch(
          timeout: const Duration(milliseconds: 1800),
        ),
        () async {
          User? user = FirebaseAuth.instance.currentUser;
          user ??= await authService.authState.first.timeout(
            const Duration(milliseconds: 1200),
            onTimeout: () => FirebaseAuth.instance.currentUser,
          );
          _resolvedUser = user;

          if (user != null) {
            final results = await Future.wait([
              authService
                  .userBanStatusStream(user.uid)
                  .first
                  .timeout(const Duration(milliseconds: 1400))
                  .then((snap) => snap.data()?['isBanned'] == true)
                  .catchError((_) => false),
              authService
                  .getUserRole(user.uid)
                  .timeout(const Duration(milliseconds: 1400), onTimeout: () => null)
                  .catchError((_) => null),
            ]);
            _resolvedBanned = results[0] as bool;
            _resolvedRole = results[1] as String?;
            RemoteConfigService.setAdminSession(_resolvedRole == 'admin');
          }
        }(),
      ]);
    } catch (_) {
      // AuthWrapper will still verify live state if pre-check failed
    } finally {
      _sessionDone = true;
      if (_videoDone) {
        _navigateToNext();
      }
    }
  }

  Future<void> _initVideo() async {
    try {
      _controller = VideoPlayerController.asset('assets/videos/nimexx_splash.mp4');
      await _controller!.initialize();
    } catch (_) {
      try {
        _controller = VideoPlayerController.asset('nimexx_splash.mp4');
        await _controller!.initialize();
      } catch (_) {
        _videoDone = true;
        _navigateToNext();
        return;
      }
    }

    if (!mounted) return;

    setState(() {
      _isInitialized = true;
    });

    await _controller!.setVolume(0);
    await _controller!.setLooping(false);
    await _controller!.play();

    _controller!.addListener(_onVideoTick);
  }

  void _onVideoTick() {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final dur = ctrl.value.duration;
    final pos = ctrl.value.position;
    if (dur > Duration.zero &&
        (pos >= dur - const Duration(milliseconds: 80) ||
            (!ctrl.value.isPlaying && pos > const Duration(milliseconds: 600)))) {
      _videoDone = true;
      _navigateToNext();
    }
  }

  void _navigateToNext({bool force = false}) {
    if (_hasNavigated || !mounted) return;
    if (!force && !_sessionDone) return;
    if (RemoteConfigService.gateNotifier.value.isBlocked &&
        !RemoteConfigService.isAdminSession) {
      return;
    }
    _hasNavigated = true;
    _fallbackTimer?.cancel();

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) => AuthWrapper(
          preResolvedUser: _resolvedUser,
          preResolvedBanned: _resolvedBanned,
          preResolvedRole: _resolvedRole,
          hasPreResolved: _sessionDone,
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final fade = CurvedAnimation(
            parent: animation,
            curve: NimexxTokens.curveStandard,
          );
          return FadeTransition(opacity: fade, child: child);
        },
        transitionDuration: NimexxTokens.animSlow,
      ),
    );
  }

  @override
  void dispose() {
    _fallbackTimer?.cancel();
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF040507),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: AnimatedOpacity(
              opacity: _isInitialized ? 1.0 : 0.0,
              duration: NimexxTokens.animFast,
              child: _isInitialized && _controller != null
                  ? AspectRatio(
                      aspectRatio: _controller!.value.aspectRatio,
                      child: VideoPlayer(_controller!),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          // Soft bottom vignette merging into Obsidian Canvas
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 120,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      NimexxColors.canvas.withValues(alpha: 0.85),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
