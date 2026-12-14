import 'dart:async';
import 'dart:ui';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'admin/admin_home.dart';
import 'admin/comments/comments_management_page.dart';
import 'admin/config/admin_remote_config_page.dart';
import 'admin/dashboard/dashboard_overview_page.dart';
import 'admin/statistics/statistics_page.dart';
import 'admin/users/manajemen_users_page.dart';
import 'auth_wrapper.dart';
import 'firebase_options.dart';
import 'pages/anime_list_page.dart';
import 'pages/chat_history_page.dart';
import 'pages/collection_page.dart';
import 'pages/completed_anime_page.dart';
import 'pages/edit_profile_page.dart';
import 'pages/episode_page.dart';
import 'pages/explore_page.dart';
import 'pages/favorite_page.dart';
import 'pages/friend_list_page.dart';
import 'pages/genre_list_page.dart';
import 'pages/global_chat_page.dart';
import 'pages/history_page.dart';
import 'pages/home_page.dart';
import 'pages/leaderboard_page.dart';
import 'pages/login_android_page.dart';
import 'pages/login_web_page.dart';
import 'pages/notifications_page.dart';
import 'pages/ongoing_anime_page.dart';
import 'pages/privacy_policy_page.dart';
import 'pages/profile_page.dart';
import 'pages/watch_party_page.dart';
import 'service/analytics_service.dart';
import 'service/app_lock_service.dart';
import 'service/favorite_service.dart';
import 'service/schedule_reminder_service.dart';
import 'pages/public_profile_page.dart';
import 'pages/release_schedule_page.dart';
import 'pages/search_page.dart';
import 'pages/splash_screen_page.dart';
import 'service/active_player_service.dart';
import 'service/device_cast_bridge.dart';
import 'service/messaging_service.dart';
import 'service/remote_config_service.dart';
import 'service/telemetry_service.dart';
import 'theme/nimexx_theme.dart';
import 'widgets/episode/floating_mini_player.dart';
import 'widgets/maintenance_dialog.dart';
import 'package:video_player/video_player.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSize = 80;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 64 << 20;
  DeviceCastBridge.instance.init();

  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    TelemetryService.recordError(
      details.exception,
      details.stack,
      context: 'flutter_framework',
      fatal: true,
    );
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    TelemetryService.recordError(
      error,
      stack,
      context: 'platform_dispatcher',
      fatal: true,
    );
    return true;
  };

  await Hive.initFlutter();
  await Hive.openBox('api_cache');

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  if (!kIsWeb) {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }
  await RemoteConfigService.init(waitForFetch: false);

  timeago.setLocaleMessages('id', timeago.IdMessages());
  await initializeDateFormatting('id_ID', null);

  runApp(const MyApp());

  unawaited(RemoteConfigService.syncGateOnLaunch());
  unawaited(_initPostLaunchServices());
}

Future<void> _initPostLaunchServices() async {
  await _setFirebasePersistence();
  unawaited(AnalyticsService.instance.trackDailyActive());
  try {
    await MessagingService.init();
  } catch (e, st) {
    unawaited(
      TelemetryService.recordError(e, st, context: 'messaging_init'),
    );
  }
  FavoriteService.onFavoritesChanged = () {
    ScheduleReminderService.instance.scheduleDebouncedSync();
  };
  unawaited(ScheduleReminderService.instance.syncTodayWidgetAndReminders());
}

Future<void> _setFirebasePersistence() async {
  try {
    await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
  } catch (e) {
    debugPrint('Set persistence error: $e');
  }
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(RemoteConfigService.refreshInBackground());
      unawaited(MessagingService.syncUserFcmToken());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      AppLockService.instance.lockSession();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Nimexx',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: buildNimexxDarkTheme(),
      navigatorKey: MessagingService.navigatorKey,
      initialRoute: '/',
      builder: (context, child) {
        return ValueListenableBuilder<AppGateState>(
          valueListenable: RemoteConfigService.gateNotifier,
          builder: (context, gate, _) {
            if (gate.isBlocked && !RemoteConfigService.isAdminSession) {
              unawaited(ActivePlayerService.instance.controller?.pause());
              return ScaffoldMessenger(
                child: AppGateScreen(gate: gate),
              );
            }
            return ValueListenableBuilder<bool>(
              valueListenable: DeviceCastBridge.instance.isInPipModeNotifier,
              builder: (context, inOsPip, _) {
                final vc = ActivePlayerService.instance.controller;
                if (inOsPip) {
                  if (vc != null && vc.value.isInitialized) {
                    return Scaffold(
                      backgroundColor: Colors.black,
                      body: Center(
                        child: AspectRatio(
                          aspectRatio: vc.value.aspectRatio > 0
                              ? vc.value.aspectRatio
                              : 16 / 9,
                          child: VideoPlayer(vc),
                        ),
                      ),
                    );
                  }
                  // Never shrink the entire Home/navigation tree inside OS PiP when idle.
                  return const Scaffold(
                    backgroundColor: Colors.black,
                    body: SizedBox.shrink(),
                  );
                }
                return AppLockGate(
                  child: Stack(
                    children: [
                      child ?? const SizedBox.shrink(),
                      const FloatingMiniPlayerOverlay(),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
      onGenerateRoute: (settings) {
        final isLoggedIn = FirebaseAuth.instance.currentUser != null;

        final Widget errorPage = Scaffold(
          backgroundColor: NimexxColors.canvas,
          appBar: AppBar(title: const Text('Halaman Tidak Ditemukan')),
          body: const Center(
            child: Text('Halaman yang diminta tidak tersedia.'),
          ),
        );

        switch (settings.name) {
          case '/':
            return MaterialPageRoute(builder: (_) => const SplashScreenPage());
          case '/auth':
            return MaterialPageRoute(builder: (_) => const AuthWrapper());
          case '/login':
            return MaterialPageRoute(
              builder: (_) => const WelcomeAndLoginAndroidPage(),
            );
          case '/login_web':
            return MaterialPageRoute(
              builder: (_) => const WelcomeToLoginPage(),
            );
          case '/home':
            return _guardedRoute(const HomePage(), isLoggedIn);
          case '/explore':
            return _guardedRoute(const ExplorePage(), isLoggedIn);
          case '/collection':
            return _guardedRoute(const CollectionPage(), isLoggedIn);
          case '/admin':
            return _adminGuardedRoute(const AdminHome(), isLoggedIn);
          case '/admin/dashboard':
            return _adminGuardedRoute(
              const DashboardOverviewPage(),
              isLoggedIn,
            );
          case '/admin/comments':
            return _adminGuardedRoute(
              const CommentsManagementPage(),
              isLoggedIn,
            );
          case '/admin/statistics':
            return _adminGuardedRoute(const StatisticsPage(), isLoggedIn);
          case '/admin/users':
            return _adminGuardedRoute(const ManajemenUsersPage(), isLoggedIn);
          case '/admin/config':
            return _adminGuardedRoute(
              const AdminRemoteConfigPage(),
              isLoggedIn,
            );
          case '/list':
            return _guardedRoute(const AnimeListPage(), isLoggedIn);
          case '/schedule':
            return _guardedRoute(const ReleaseSchedulePage(), isLoggedIn);
          case '/ongoing':
            return _guardedRoute(const OngoingAnimePage(), isLoggedIn);
          case '/completed':
            return _guardedRoute(const CompletedAnimePage(), isLoggedIn);
          case '/genre':
            return _guardedRoute(const GenreListPage(), isLoggedIn);
          case '/search':
            return _guardedRoute(const SearchPage(), isLoggedIn);
          case '/profile':
            return _guardedRoute(const ProfilePage(), isLoggedIn);
          case '/edit_profile':
            return _guardedRoute(const EditProfilePage(), isLoggedIn);
          case '/public_profile':
            final userId = settings.arguments as String?;
            if (userId == null) {
              return MaterialPageRoute(builder: (_) => errorPage);
            }
            return _guardedRoute(PublicProfilePage(userId: userId), isLoggedIn);
          case '/history':
            return _guardedRoute(const HistoryPage(), isLoggedIn);
          case '/favorites':
            return _guardedRoute(const FavoritePage(), isLoggedIn);
          case '/notifications':
            return _guardedRoute(const NotificationPage(), isLoggedIn);
          case '/leaderboard':
            return _guardedRoute(const LeaderboardPage(), isLoggedIn);
          case '/global_chat':
            return _guardedRoute(const GlobalChatPage(), isLoggedIn);
          case '/chat_history':
            return _guardedRoute(const ChatHistoryPage(), isLoggedIn);
          case '/friends':
            return _guardedRoute(const FriendListPage(), isLoggedIn);
          case '/watch_party':
            return _guardedRoute(const WatchPartyPage(), isLoggedIn);
          case '/privacy':
            return MaterialPageRoute(
              builder: (_) => const PrivacyPolicyPage(),
            );
          case '/episode':
            final args = settings.arguments;
            if (args is! Map<String, dynamic> ||
                !args.containsKey('endpoint')) {
              return MaterialPageRoute(builder: (_) => errorPage);
            }
            return MaterialPageRoute(
              builder: (_) => EpisodePage(
                endpoint: args['endpoint'],
                episodeTitle: args['episodeTitle'] ?? '',
                animeTitle: args['animeTitle'] ?? '',
                thumbUrl: args['thumbUrl'] ?? '',
                highlightCommentId: args['highlightCommentId'],
                animeEndpoint: args['animeEndpoint'],
              ),
            );
          default:
            return MaterialPageRoute(builder: (_) => errorPage);
        }
      },
    );
  }

  MaterialPageRoute _guardedRoute(Widget page, bool isLoggedIn) {
    return MaterialPageRoute(
      builder: (_) => isLoggedIn
          ? page
          : (kIsWeb
              ? const WelcomeToLoginPage()
              : const WelcomeAndLoginAndroidPage()),
    );
  }

  MaterialPageRoute _adminGuardedRoute(Widget page, bool isLoggedIn) {
    if (!isLoggedIn) {
      return _guardedRoute(page, false);
    }
    return MaterialPageRoute(builder: (_) => AdminRoleGuard(child: page));
  }
}

class AdminRoleGuard extends StatefulWidget {
  final Widget child;
  final Future<bool> Function()? roleChecker;

  const AdminRoleGuard({super.key, required this.child, this.roleChecker});

  @override
  State<AdminRoleGuard> createState() => _AdminRoleGuardState();
}

class _AdminRoleGuardState extends State<AdminRoleGuard> {
  late final Future<bool> _isAdminFuture;

  @override
  void initState() {
    super.initState();
    _isAdminFuture = widget.roleChecker != null
        ? widget.roleChecker!()
        : _checkAdminRole();
  }

  Future<bool> _checkAdminRole() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      final isAdmin = doc.data()?['role']?.toString().trim() == 'admin';
      RemoteConfigService.setAdminSession(isAdmin);
      return isAdmin;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isAdminFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            backgroundColor: NimexxColors.canvas,
            body: Center(
              child: CircularProgressIndicator(color: NimexxColors.accentBright),
            ),
          );
        }
        if (snapshot.data == true) {
          return widget.child;
        }
        return Scaffold(
          backgroundColor: NimexxColors.canvas,
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.lock_outline_rounded,
                    color: NimexxColors.danger,
                    size: 48,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Akses Admin Ditolak',
                    style: TextStyle(
                      color: NimexxColors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Halaman ini hanya tersedia untuk administrator terdaftar.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: NimexxColors.textSecondary),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton(
                    onPressed: () => Navigator.pushNamedAndRemoveUntil(
                      context,
                      '/home',
                      (_) => false,
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: NimexxColors.accent,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Kembali ke Beranda'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
