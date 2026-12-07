import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:nimexx/admin/config/admin_remote_config_page.dart';
import 'package:nimexx/helper/stream_url_guard.dart';
import 'package:nimexx/model/episode_detail.dart';
import 'package:nimexx/model/ongoing_anime.dart';
import 'package:nimexx/model/release_schedule.dart';
import 'package:nimexx/pages/completed_anime_page.dart';
import 'package:nimexx/pages/explore_page.dart';
import 'package:nimexx/pages/genre_list_page.dart';
import 'package:nimexx/pages/history_page.dart';
import 'package:nimexx/pages/nimexx_award_page.dart';
import 'package:nimexx/pages/notifications_page.dart';
import 'package:nimexx/pages/ongoing_anime_page.dart';
import 'package:nimexx/pages/privacy_policy_page.dart';
import 'package:nimexx/pages/profile_page.dart';
import 'package:nimexx/pages/release_schedule_page.dart';
import 'package:nimexx/service/achievement_service.dart';
import 'package:nimexx/main.dart' show AdminRoleGuard;
import 'package:nimexx/service/active_player_service.dart';
import 'package:nimexx/service/analytics_service.dart';
import 'package:nimexx/service/anilist_discovery_service.dart';
import 'package:nimexx/service/anime_service.dart';
import 'package:nimexx/service/app_lock_service.dart';
import 'package:nimexx/service/artwork_recovery_service.dart';
import 'package:nimexx/service/banner_artwork_service.dart';
import 'package:nimexx/service/cast_relay_service.dart';
import 'package:nimexx/service/chat_service.dart';
import 'package:nimexx/service/download_service.dart';
import 'package:nimexx/service/favorite_service.dart';
import 'package:nimexx/service/history_service.dart';
import 'package:nimexx/service/messaging_service.dart';
import 'package:nimexx/service/recently_completed_service.dart';
import 'package:nimexx/service/scene_bookmark_service.dart';
import 'package:nimexx/service/schedule_reminder_service.dart';
import 'package:nimexx/service/user_moderation_service.dart';
import 'package:nimexx/service/watch_party_service.dart';
import 'package:nimexx/firebase_options.dart';
import 'package:nimexx/service/remote_config_service.dart';
import 'package:nimexx/theme/nimexx_theme.dart';
import 'package:nimexx/widgets/chat/chat_message_bubble.dart';
import 'package:nimexx/widgets/common/nimexx_components.dart';
import 'package:nimexx/widgets/common/nimexx_state_view.dart';
import 'package:nimexx/widgets/episode/cast_control_sheet.dart';
import 'package:nimexx/widgets/episode/danmaku_overlay.dart';
import 'package:nimexx/widgets/episode/floating_mini_player.dart';
import 'package:nimexx/widgets/episode/modern_episode_header.dart';
import 'package:nimexx/widgets/episode/modern_video_player.dart';
import 'package:nimexx/widgets/hero_banner.dart';
import 'package:nimexx/widgets/completed_anime_section.dart';
import 'package:nimexx/widgets/maintenance_dialog.dart';
import 'package:nimexx/widgets/sidebar_admin.dart';
import 'package:video_player/video_player.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (MethodCall call) async => Directory.systemTemp.path,
      );

  test('NimexxColors & NimexxTokens define Obsidian Cinema design system', () {
    expect(NimexxColors.canvas, const Color(0xFF0B0D13));
    expect(NimexxColors.surface, const Color(0xFF131620));
    expect(NimexxColors.surfaceElevated, const Color(0xFF1B202E));
    expect(NimexxColors.accent, const Color(0xFFD93829));
    expect(NimexxColors.accentBright, const Color(0xFFE54B3C));
    expect(NimexxColors.textPrimary, const Color(0xFFF4F5F7));
    expect(NimexxTokens.animFast.inMilliseconds, 180);
    expect(NimexxTokens.animNormal.inMilliseconds, 260);
    expect(NimexxTokens.animSlow.inMilliseconds, 340);
  });

  test('buildNimexxDarkTheme sets Obsidian canvas and Cinema Crimson tokens', () {
    final theme = buildNimexxDarkTheme();

    expect(theme.brightness, Brightness.dark);
    expect(theme.scaffoldBackgroundColor, NimexxColors.canvas);
    expect(theme.scaffoldBackgroundColor, const Color(0xFF0B0D13));
    expect(theme.colorScheme.surface, NimexxColors.surface);
    expect(theme.colorScheme.primary, NimexxColors.accent);
    expect(theme.colorScheme.onPrimary, Colors.white);
  });

  testWidgets('NimexxButton renders and handles taps cleanly', (tester) async {
    int taps = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildNimexxDarkTheme(),
        home: Scaffold(
          body: NimexxButton(
            label: 'Putar Episode',
            icon: Icons.play_arrow_rounded,
            onPressed: () => taps++,
          ),
        ),
      ),
    );

    expect(find.text('Putar Episode'), findsOneWidget);
    await tester.tap(find.text('Putar Episode'));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('NimexxPagination jumps between pages cleanly', (tester) async {
    int? jumpedTo;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildNimexxDarkTheme(),
        home: Scaffold(
          body: NimexxPagination(
            page: 2,
            max: 5,
            busy: false,
            onJump: (p) => jumpedTo = p,
          ),
        ),
      ),
    );

    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);

    await tester.tap(find.text('3'));
    await tester.pumpAndSettle();
    expect(jumpedTo, 3);
  });

  testWidgets('NimexxStateViews emptyView and errorView trigger callbacks', (
    tester,
  ) async {
    bool retried = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildNimexxDarkTheme(),
        home: Scaffold(
          body: NimexxStateViews.errorView(
            title: 'Koneksi Bermasalah',
            message: 'Gagal terhubung ke server.',
            onRetry: () => retried = true,
          ),
        ),
      ),
    );

    expect(find.text('Koneksi Bermasalah'), findsOneWidget);
    expect(find.text('Coba Lagi'), findsOneWidget);
    await tester.tap(find.text('Coba Lagi'));
    await tester.pumpAndSettle();
    expect(retried, isTrue);
  });

  testWidgets('PrivacyPolicyPage renders core sections on Obsidian canvas', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildNimexxDarkTheme(),
        home: const PrivacyPolicyPage(),
      ),
    );

    expect(find.text('Kebijakan Privasi'), findsOneWidget);
    expect(find.text('1. Ruang Lingkup'), findsOneWidget);
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('Hak Pengguna'), findsOneWidget);
    expect(
      find.textContaining('nimexx45@gmail.com', findRichText: true),
      findsOneWidget,
    );
  });

  test('RemoteConfigService SemVer, build gate, and URL sanitizer enforce old versions', () {
    expect(RemoteConfigService.compareVersions('1.0.0', '1.1.0'), lessThan(0));
    expect(RemoteConfigService.compareVersions('v1.0.9', 'v1.0.10'), lessThan(0));
    expect(RemoteConfigService.compareVersions('1.1.0+2', '1.1.0'), 0);

    // Maintenance ended, min_build_number raised to 2 -> old APK (1.0.0+1) is blocked
    final blockedOld = RemoteConfigService.evaluateGateState(
      maintenance: false,
      currentVersion: '1.0.0',
      currentBuildNumber: 1,
      minVersion: '1.1.0',
      minBuildNumber: 2,
      latestVersion: '1.1.0',
      forceUpdateFlag: true,
      updateLink: 'https://nimexx.example.com/download/nimexx-1.1.0.apk',
    );
    expect(blockedOld.mode, AppGateMode.forceUpdate);
    expect(blockedOld.isBlocked, isTrue);
    expect(
      blockedOld.downloadUrl,
      'https://nimexx.example.com/download/nimexx-1.1.0.apk',
    );

    // Updated APK (1.1.0+2) passes even if force_update flag remains true
    final allowedUpdated = RemoteConfigService.evaluateGateState(
      maintenance: false,
      currentVersion: '1.1.0',
      currentBuildNumber: 2,
      minVersion: '1.1.0',
      minBuildNumber: 2,
      latestVersion: '1.1.0',
      forceUpdateFlag: true,
      updateLink: 'https://nimexx.example.com/download/nimexx-1.1.0.apk',
    );
    expect(allowedUpdated.mode, AppGateMode.none);
    expect(allowedUpdated.isBlocked, isFalse);

    // Active maintenance takes precedence over version check
    final maintenanceOn = RemoteConfigService.evaluateGateState(
      maintenance: true,
      currentVersion: '1.1.0',
      currentBuildNumber: 2,
      minVersion: '1.1.0',
      minBuildNumber: 2,
      latestVersion: '1.1.0',
      forceUpdateFlag: false,
      updateLink: 'https://nimexx.example.com/download/nimexx-1.1.0.apk',
    );
    expect(maintenanceOn.mode, AppGateMode.maintenance);

    // Malicious / unsafe schemes are rejected back to official fallback
    expect(
      RemoteConfigService.sanitizeUpdateUrl('javascript:alert(1)'),
      RemoteConfigService.defaultUpdateLink,
    );
    expect(
      RemoteConfigService.sanitizeUpdateUrl('file:///sdcard/evil.apk'),
      RemoteConfigService.defaultUpdateLink,
    );
  });

  testWidgets('AppGateScreen renders Force Update gate and invokes download & recheck callbacks', (
    tester,
  ) async {
    String? openedUrl;
    bool checked = false;

    final gate = RemoteConfigService.evaluateGateState(
      maintenance: false,
      currentVersion: '1.0.0',
      currentBuildNumber: 1,
      minVersion: '1.1.0',
      minBuildNumber: 2,
      latestVersion: '1.1.0',
      forceUpdateFlag: true,
      updateLink: 'https://nimexx.app/update',
      newFeatures: const ['Keamanan sesi diperkuat', 'Player native lebih ringan'],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildNimexxDarkTheme(),
        home: AppGateScreen(
          gate: gate,
          onOpenUpdateUrl: (url) async => openedUrl = url,
          onCheckStatus: () async => checked = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pembaruan Wajib Tersedia'), findsOneWidget);
    expect(find.text('v1.0.0 (Build 1)'), findsOneWidget);
    expect(find.text('v1.1.0 (Build 2+)'), findsOneWidget);
    expect(find.text('Keamanan sesi diperkuat'), findsOneWidget);

    await tester.tap(find.text('Unduh & Update Aplikasi'));
    await tester.pumpAndSettle();
    expect(openedUrl, 'https://nimexx.app/update');

    await tester.tap(find.text('Cek Ulang'));
    await tester.pumpAndSettle();
    expect(checked, isTrue);
  });

  test('OngoingAnime.fromJson formats popular rank/views and validates proxyThumb', () {
    final popular = OngoingAnime.fromJson({
      'title': 'Dandadan',
      'slug': 'dandadan-sub-indo',
      'thumb': 'https://cdn.myanimelist.net/images/anime/1584/143719.jpg',
      'rank': 1,
      'views': '3,083 Views',
    });

    expect(popular.endpoint, 'dandadan-sub-indo');
    expect(popular.rank, 1);
    expect(popular.views, '3,083 Views');
    expect(popular.totalEpisode, '#1 Terpopuler • 3,083 Views');
    expect(
      popular.proxyThumb('https://ylnime-api.vercel.app/api/v1'),
      contains('/api/v1/proxy-image?url='),
    );

    final invalidThumb = OngoingAnime(
      title: 'Test',
      thumb: '/relative-cover.jpg',
      endpoint: 'test',
      totalEpisode: 'Ep 1',
      updatedOn: 'Hari ini',
    );
    expect(invalidThumb.proxyThumb('https://ylnime-api.vercel.app/api/v1'), '');
  });

  test('AnimeService.parsePopularFromHtml extracts & deduplicates Top Anime tabs', () {
    const sampleHtml = '''
      <div id="topAnimeTabsContent">
        <div id="top-today">
          <div class="card h-100">
            <img class="card-img-top" src="/assets/uploads/onepiece.jpg" alt="Cover">
            <span class="badge">#1</span>
            <h5 class="card-title">One Piece</h5>
            <small class="text-muted">4,120 Views</small>
            <a class="stretched-link" href="/?series=1piece-sub-indo">Watch</a>
          </div>
          <div class="card h-100">
            <img class="card-img-top" src="https://cdn.myanimelist.net/images/anime/2.jpg" alt="Cover">
            <span class="badge">#2</span>
            <h5 class="card-title">Solo Leveling</h5>
            <small class="text-muted">2,910 Views</small>
            <a class="stretched-link" href="/?series=solo-leveling-sub-indo">Watch</a>
          </div>
        </div>
        <div id="top-yesterday">
          <div class="card h-100">
            <img class="card-img-top" src="/assets/uploads/onepiece.jpg" alt="Cover">
            <span class="badge">#1</span>
            <h5 class="card-title">One Piece Duplicate</h5>
            <small class="text-muted">5,000 Views</small>
            <a class="stretched-link" href="/?series=1piece-sub-indo">Watch</a>
          </div>
          <div class="card h-100">
            <img class="card-img-top" src="/assets/uploads/frieren.jpg" alt="Cover">
            <span class="badge">#2</span>
            <h5 class="card-title">Sousou no Frieren</h5>
            <small class="text-muted">1,805 Views</small>
            <a class="stretched-link" href="/?series=frieren-sub-indo">Watch</a>
          </div>
        </div>
      </div>
    ''';

    final items = AnimeService.parsePopularFromHtml(sampleHtml);
    expect(items.length, 3);
    expect(items[0].title, 'One Piece');
    expect(items[0].endpoint, '1piece-sub-indo');
    expect(items[0].rank, 1);
    expect(items[0].views, '4,120 Views');
    expect(items[0].thumb, 'https://ylnime.com/assets/uploads/onepiece.jpg');
    expect(items[1].endpoint, 'solo-leveling-sub-indo');
    expect(items[2].endpoint, 'frieren-sub-indo');
  });

  group('Explore & Banner regression widgets mount cleanly without red-screen errors', () {
    setUp(() {
      HttpOverrides.global = _InstantMockHttpOverrides();
    });

    tearDown(() {
      HttpOverrides.global = null;
    });

    testWidgets('Explore pages mount without setState() returned Future error', (
      tester,
    ) async {
      for (final widget in [
        const OngoingAnimePage(embedded: true),
        const CompletedAnimePage(embedded: true),
        const GenreListPage(embedded: true),
        const ReleaseSchedulePage(embedded: true),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildNimexxDarkTheme(),
            home: Scaffold(body: widget),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Embedded ExplorePage hides duplicate top-bar Search button', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildNimexxDarkTheme(),
          home: const ExplorePage(embedded: true),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(tester.takeException(), isNull);
      expect(find.text('JELAJAH ANIME'), findsOneWidget);
      expect(find.byIcon(Icons.search_rounded), findsNothing);
    });

    testWidgets('HeroBanner renders popular anime badge without overflow on narrow screens', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildNimexxDarkTheme(),
          home: const Scaffold(
            body: Center(
              child: HeroBanner(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Terpopuler'), findsAtLeastNWidgets(1));

      // Dispose CarouselSlider auto-play timer cleanly before test invariants run.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });

  test('ActivePlayerService manages empty and minimize states safely', () async {
    final svc = ActivePlayerService.instance;
    await svc.stopAndDispose();

    expect(svc.hasInitializedPlayer, isFalse);
    expect(svc.canAdopt('ep-1'), isFalse);
    expect(svc.shouldShowFloatingMiniPlayer, isFalse);
    expect(svc.shouldKeepOnDispose, isFalse);
    svc.minimize();
    expect(svc.shouldShowFloatingMiniPlayer, isFalse);
  });

  testWidgets('ModernEpisodeHeader renders episode header cleanly without duplicate player icons', (
    tester,
  ) async {
    bool backPressed = false;

    final episode = EpisodeDetail(
      title: 'Episode 1',
      seriesTitle: 'Sousou no Frieren',
      baseUrl: 'https://ylnime.com',
      id: 'frieren-1',
      mirror360p: const [],
      mirror480p: const [],
      mirror720p: const [],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildNimexxDarkTheme(),
        home: Scaffold(
          body: ModernEpisodeHeader(
            episode: episode,
            onBackPressed: () => backPressed = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sousou no Frieren'), findsOneWidget);
    expect(find.text('Episode 1'), findsOneWidget);
    expect(find.text('STREAMING SEKARANG'), findsNothing);
    expect(find.byIcon(Icons.cast_connected_rounded), findsNothing);
    expect(find.byIcon(Icons.cast_rounded), findsNothing);
    expect(find.byIcon(Icons.picture_in_picture_alt_rounded), findsNothing);

    await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
    await tester.pumpAndSettle();

    expect(backPressed, isTrue);
  });

  testWidgets('PlayerControlToolbar fits narrow 320px width with all actions enabled without overflow', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildNimexxDarkTheme(),
        home: Scaffold(
          body: PlayerControlToolbar(
            badgeText: 'AUTO • 1080P',
            canSkip: true,
            hasDanmaku: true,
            danmakuEnabled: true,
            hasMinimize: true,
            onQualityTap: () {},
            onSkipIntroTap: () {},
            onCastTap: () {},
            onToggleDanmaku: () {},
            onBookmarkTap: () {},
            onSleepTimerTap: () {},
            onMinimizeTap: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('AUTO • 1080P'), findsOneWidget);
    expect(find.text('Intro +85s'), findsOneWidget);
    expect(find.byIcon(Icons.picture_in_picture_alt_rounded), findsOneWidget);
  });

  testWidgets('CastControlSheet renders Browser QR section, TV section, and OS Mirror option', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await CastRelayService.instance.startWebShare(
        const CastMediaPayload(
          episodeId: 'ep-ui-1',
          episodeTitle: 'Episode 1',
          animeTitle: 'Solo Leveling',
          thumbUrl: '',
          streamUrl: 'https://example.com/video.mp4',
          streamType: 'mp4',
          quality: '720p',
        ),
        hostOverride: '127.0.0.1',
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildNimexxDarkTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () {
                  unawaited(
                    showCastControlSheet(
                      context,
                      autoDiscover: false,
                      media: const CastMediaPayload(
                        episodeId: 'ep-ui-1',
                        episodeTitle: 'Episode 1',
                        animeTitle: 'Solo Leveling',
                        thumbUrl: '',
                        streamUrl: 'https://example.com/video.mp4',
                        streamType: 'mp4',
                        quality: '720p',
                      ),
                    ),
                  );
                },
                child: const Text('Buka Cast'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka Cast'));
    await tester.pumpAndSettle();

    expect(find.text('Sambung ke TV, PC & Device Lain'), findsOneWidget);
    expect(find.text('Tonton di Browser TV / Laptop / PC'), findsOneWidget);
    expect(find.text('Perangkat TV Wi-Fi (Chromecast / DLNA)'), findsOneWidget);
    expect(find.text('Mirror Layar OS Android (Miracast / Smart View)'), findsOneWidget);
    expect(find.textContaining('http://127.0.0.1:'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.runAsync(() => CastRelayService.instance.disconnectAll());
  });

  testWidgets('FloatingMiniPlayerOverlay minimizes, stays visible, expands, and closes without errors', (
    tester,
  ) async {
    HttpOverrides.global = _InstantMockHttpOverrides();
    final prevPlatform = VideoPlayerPlatform.instance;
    final fakePlatform = _FakeVideoPlayerPlatform();
    VideoPlayerPlatform.instance = fakePlatform;
    addTearDown(() async {
      HttpOverrides.global = null;
      VideoPlayerPlatform.instance = prevPlatform;
      await ActivePlayerService.instance.stopAndDispose();
    });

    final vc = VideoPlayerController.networkUrl(
      Uri.parse('https://example.com/demo.mp4'),
    );
    await tester.runAsync(() => vc.initialize());
    await tester.runAsync(() => vc.play());

    final episode = EpisodeDetail(
      title: 'Dandadan Episode 1',
      baseUrl: 'https://ylnime.com',
      id: 'dandadan-ep-1',
      seriesSlug: 'dandadan',
      mirror360p: const [],
      mirror480p: const [
        StreamLink(
          driver: 'ServerTest',
          link: 'https://example.com/demo.mp4',
          index: 0,
          quality: '480p',
          type: 'mp4',
          isDirect: true,
        ),
      ],
      mirror720p: const [],
    );

    await ActivePlayerService.instance.registerController(
      controller: vc,
      episode: episode,
      episodeId: 'dandadan-ep-1',
      episodeTitle: 'Episode 1',
      animeTitle: 'Dandadan',
      thumbUrl: '',
      animeEndpoint: 'dandadan',
      activeStream: episode.mirror480p.first,
      qualityMode: '480p',
    );

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: MessagingService.navigatorKey,
        theme: buildNimexxDarkTheme(),
        builder: (context, child) {
          return Stack(
            children: [
              child ?? const SizedBox.shrink(),
              const FloatingMiniPlayerOverlay(),
            ],
          );
        },
        home: const Scaffold(body: Center(child: Text('Beranda Nimexx'))),
      ),
    );
    await tester.pump();

    // Initially attached to page -> mini-player is hidden
    expect(find.text('Dandadan'), findsNothing);

    // Detach inside a post-frame / lifecycle callback (just like Pop + dispose)
    ActivePlayerService.instance.prepareMinimizeOnDispose();
    ActivePlayerService.instance.detachToMiniPlayer();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(tester.takeException(), isNull);
    expect(find.text('Dandadan'), findsOneWidget);
    expect(find.text('Episode 1'), findsOneWidget);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    expect(find.byIcon(Icons.open_in_full_rounded), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);

    // Toggle play/pause inside FloatingMiniPlayerOverlay (outside Overlay ancestor!)
    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

    // Long press an icon button to verify no Tooltip / Overlay assertion ever fires
    await tester.longPress(find.byIcon(Icons.play_arrow_rounded));
    await tester.pump();
    expect(tester.takeException(), isNull);

    // Tap Expand/Mini-Player -> calls attachToPage and pushes EpisodePage route
    await tester.tap(find.byIcon(Icons.open_in_full_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);
    expect(ActivePlayerService.instance.isMinimized, isFalse);

    // Close pushed EpisodePage via its Back button -> should cleanly show mini-player again!
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Dandadan'), findsOneWidget);

    // Tap Close button ('X') -> closes mini-player & disposes controller
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    expect(find.text('Dandadan'), findsNothing);

    await tester.runAsync(() => ActivePlayerService.instance.stopAndDispose());
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  test('BannerArtworkService cleans titles, parses AniList batches, and falls back to Kitsu', () async {
    expect(BannerArtworkService.cleanAnimeSearchTitle('Gintama (Fix)'), 'Gintama');
    expect(
      BannerArtworkService.cleanAnimeSearchTitle('One Piece (HD) Sub Indo'),
      'One Piece',
    );
    expect(
      BannerArtworkService.extractAnilistIdFromThumb(
        'https://ylnime.com/cover/series-1581-anilist-918-cover.png',
      ),
      918,
    );

    final parsed = BannerArtworkService.parseAniListBatchResponse(
      {
        'data': {
          'm0': {
            'id': 918,
            'title': {'romaji': 'Gintama'},
            'bannerImage': 'https://s4.anilist.co/file/anilistcdn/media/anime/banner/918.jpg',
            'coverImage': {'extraLarge': 'https://s4.anilist.co/cover/918.jpg'},
          },
          'm1': {
            'media': [
              {
                'id': 813,
                'title': {'romaji': 'Dragon Ball Z', 'english': 'Dragon Ball Z'},
                'bannerImage': 'https://s4.anilist.co/banner/dbz.jpg',
                'coverImage': {'extraLarge': 'https://s4.anilist.co/cover/dbz.jpg'},
              },
              {
                'id': 223,
                'title': {'romaji': 'Dragon Ball', 'english': 'Dragon Ball'},
                'bannerImage': 'https://s4.anilist.co/banner/db.jpg',
                'coverImage': {'extraLarge': 'https://s4.anilist.co/cover/db.jpg'},
              },
            ],
          },
        },
      },
      const [
        BannerLookupInput(
          key: 'gintama-fix',
          title: 'Gintama (Fix)',
          cleanedTitle: 'Gintama',
          anilistId: 918,
        ),
        BannerLookupInput(
          key: 'dragon-ball',
          title: 'Dragon Ball',
          cleanedTitle: 'Dragon Ball',
        ),
      ],
    );

    expect(parsed['gintama-fix']?.bannerImage,
        'https://s4.anilist.co/file/anilistcdn/media/anime/banner/918.jpg');
    expect(parsed['dragon-ball']?.id, 223);
    expect(parsed['dragon-ball']?.bannerImage, 'https://s4.anilist.co/banner/db.jpg');

    final fakeClient = _FakeArtworkHttpClient();
    final service = BannerArtworkService(client: fakeClient);
    final enriched = await service.enrichPopularBanners([
      OngoingAnime(
        title: 'Gintama (Fix)',
        thumb: 'https://ylnime.com/cover/series-1581-anilist-918-x.png',
        endpoint: 'test-gintama-unique-1',
        totalEpisode: '#1 Terpopuler',
        updatedOn: 'Terpopuler',
      ),
      OngoingAnime(
        title: 'Kitsu Fallback Anime',
        thumb: 'https://ylnime.com/cover/fallback.png',
        endpoint: 'test-kitsu-unique-2',
        totalEpisode: '#2 Terpopuler',
        updatedOn: 'Terpopuler',
      ),
    ]);

    expect(
      enriched[0].bestBannerUrl('https://ylnime-api.vercel.app/api/v1'),
      'https://s4.anilist.co/banner/gintama.jpg',
    );
    expect(
      enriched[1].bestBannerUrl('https://ylnime-api.vercel.app/api/v1'),
      'https://media.kitsu.app/anime/cover_images/42/original.jpg',
    );

    final parsedFromApiJson = OngoingAnime.fromJson({
      'title': 'Bleach',
      'slug': 'bleach',
      'thumb': 'https://ylnime.com/cover/bleach.jpg',
      'bannerImage': 'https://s4.anilist.co/banner/bleach.jpg',
    });
    expect(
      parsedFromApiJson.bestBannerUrl('https://ylnime-api.vercel.app/api/v1'),
      'https://s4.anilist.co/banner/bleach.jpg',
    );
    final noBannerAnime = OngoingAnime.fromJson({
      'title': 'Bleach',
      'slug': 'bleach',
      'thumb': 'https://ylnime.com/cover/bleach.jpg',
    });
    expect(
      noBannerAnime.bestBannerUrl('https://ylnime-api.vercel.app/api/v1'),
      'https://ylnime-api.vercel.app/api/v1/proxy-image?url=https%3A%2F%2Fylnime.com%2Fcover%2Fbleach.jpg',
    );
  });

  test('ActivePlayerService never auto-enables OS PiP and ignores enterOsPiP when idle', () async {
    final recordedCalls = <MethodCall>[];
    const castChannel = MethodChannel('com.rennv.nimexxv2/device_cast');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(castChannel, (MethodCall call) async {
      recordedCalls.add(call);
      if (call.method == 'isPipSupported') return true;
      return true;
    });

    final fakeVideoPlatform = _FakeVideoPlayerPlatform();
    VideoPlayerPlatform.instance = fakeVideoPlatform;

    try {
      await ActivePlayerService.instance.stopAndDispose();
      recordedCalls.clear();

      // Calling OS PiP while no video is active must be a safe no-op
      await ActivePlayerService.instance.enterOsPictureInPicture();
      expect(
        recordedCalls.where((c) => c.method == 'enterPipMode'),
        isEmpty,
      );

      final vc = VideoPlayerController.networkUrl(
        Uri.parse('https://example.com/pip_check.mp4'),
      );
      await vc.initialize();
      await vc.play();

      final episode = EpisodeDetail(
        title: 'Test Episode 1',
        baseUrl: 'https://ylnime.com',
        id: 'test-ep-1',
        seriesSlug: 'test-series',
        mirror360p: const [],
        mirror480p: const [
          StreamLink(
            driver: 'ServerTest',
            link: 'https://example.com/pip_check.mp4',
            index: 0,
            quality: '480p',
            type: 'mp4',
            isDirect: true,
          ),
        ],
        mirror720p: const [],
      );

      await ActivePlayerService.instance.registerController(
        controller: vc,
        episode: episode,
        episodeId: 'test-ep-1',
        episodeTitle: 'Test Episode 1',
        animeTitle: 'Test Series',
        thumbUrl: '',
        animeEndpoint: 'test-series',
        activeStream: episode.mirror480p.first,
        qualityMode: '480p',
      );

      // Verify OS auto-PiP is NEVER set to true during active playback
      final enabledAutoPipCalls = recordedCalls.where(
        (c) =>
            c.method == 'setAutoPip' &&
            c.arguments is Map &&
            (c.arguments as Map)['enabled'] == true,
      );
      expect(enabledAutoPipCalls, isEmpty);

      // Manual OS PiP works while initialized player is active
      await ActivePlayerService.instance.enterOsPictureInPicture();
      expect(
        recordedCalls.where((c) => c.method == 'enterPipMode').length,
        1,
      );

      await ActivePlayerService.instance.stopAndDispose();
      expect(ActivePlayerService.instance.hasInitializedPlayer, isFalse);
      final disabledAutoPipCalls = recordedCalls.where(
        (c) =>
            c.method == 'setAutoPip' &&
            c.arguments is Map &&
            (c.arguments as Map)['enabled'] == false,
      );
      expect(disabledAutoPipCalls, isNotEmpty);
    } finally {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(castChannel, null);
    }
  });

  test('StreamUrlGuard blocks SSRF redirects, strips cross-origin credentials, and escapes script JSON', () {
    final publicStart = Uri.parse('https://cdn.example.com/video.mp4');
    expect(
      StreamUrlGuard.isAllowedRedirectTarget(
        initialUri: publicStart,
        targetUri: Uri.parse('http://169.254.169.254/latest/meta-data'),
      ),
      isFalse,
    );
    expect(
      StreamUrlGuard.isAllowedRedirectTarget(
        initialUri: publicStart,
        targetUri: Uri.parse('http://127.0.0.1:8080/internal'),
      ),
      isFalse,
    );
    expect(
      StreamUrlGuard.isAllowedRedirectTarget(
        initialUri: publicStart,
        targetUri: Uri.parse('file:///etc/passwd'),
      ),
      isFalse,
    );
    expect(
      StreamUrlGuard.isAllowedRedirectTarget(
        initialUri: publicStart,
        targetUri: Uri.parse('https://cdn2.example.com/chunk.mp4'),
      ),
      isTrue,
    );

    final hopped = StreamUrlGuard.headersForHop(
      baseHeaders: const {
        'Authorization': 'Bearer secret',
        'Cookie': 'session=abc',
        'Referer': 'https://ylnime.com/',
      },
      previousUri: publicStart,
      nextUri: Uri.parse('https://other-cdn.example.net/v.mp4'),
    );
    expect(hopped.containsKey('Authorization'), isFalse);
    expect(hopped.containsKey('Cookie'), isFalse);
    expect(hopped['Referer'], 'https://ylnime.com/');

    expect(
      StreamUrlGuard.safeInlineScriptJson('</script><script>alert(1)'),
      '"\\u003c/script>\\u003cscript>alert(1)"',
    );
  });

  test('New Issue #11-#17 models & services behave safely offline', () {
    // OfflineEpisodeItem progress & serialization
    final dl = OfflineEpisodeItem.fromMap(const {
      'episodeId': 'ep-1',
      'episodeTitle': 'Episode 1',
      'animeTitle': 'Bleach',
      'quality': '720p',
      'bytesDownloaded': 50,
      'totalBytes': 100,
      'status': 'completed',
    });
    expect(dl.isCompleted, isTrue);
    expect(dl.progress, 0.5);

    // WatchParty code generation
    final roomCode = WatchPartyService.generateRoomCode();
    expect(roomCode.length, 6);
    expect(RegExp(r'^[A-Z0-9]{6}$').hasMatch(roomCode), isTrue);

    // AniListDiscoveryService mood & season mapping
    expect(AniListDiscoveryService.genresForMood('hype'), contains('Action'));
    expect(AniListDiscoveryService.currentSeason(DateTime(2026, 4, 15)), ('SPRING', 2026));

    // FavoriteService watchlist statuses
    expect(FavoriteService.watchlistLabel('watching'), 'Sedang Ditonton');
    expect(FavoriteService.watchlistLabel('plan_to_watch'), 'Rencana Tonton');

    // Achievement badges & streak evaluation
    final badges = AchievementService.instance.evaluateBadges(
      totalEpisodes: 12,
      totalFavorites: 10,
      totalComments: 6,
      streakDays: 3,
    );
    expect(badges.where((b) => b.unlocked).length, 4);

    // SceneBookmark formatting
    const bm = SceneBookmark(
      id: 'b1',
      animeEndpoint: 'one-piece',
      animeTitle: 'One Piece',
      episodeId: 'ep-1000',
      episodeTitle: 'Episode 1000',
      positionMs: 125000,
      label: 'Gear 5',
      createdAtMs: 1,
    );
    expect(bm.formattedTimestamp, '02:05');

    // Weekday mapping for schedule widget & reminders
    expect(ScheduleReminderService.indonesianWeekday(DateTime(2026, 12, 2)), 'Rabu');
    expect(AppLockService.instance.isLocked, isFalse);
  });

  test('AnalyticsService.aggregateSummary computes DAU, WAU, MAU, stickiness & ad impressions', () {
    expect(AnalyticsService.dateKeyFor(DateTime(2026, 12, 2)), '2026-12-02');

    final emptySummary = AnalyticsService.aggregateSummary(
      const [],
      now: DateTime(2026, 12, 2),
    );
    expect(emptySummary.dauToday, 0);
    expect(emptySummary.wau7Days, 0);
    expect(emptySummary.mau30Days, 0);
    expect(emptySummary.stickinessPercent, 0.0);
    expect(emptySummary.avgPlaysPerActiveUser, 0.0);
    expect(emptySummary.todayAdImpressions, 0);

    final summary = AnalyticsService.aggregateSummary(
      const [
        DailyTrafficPoint(
          dateKey: '2026-12-02',
          dau: 2,
          sessions: 5,
          videoPlays: 7,
          activeUids: ['u1', 'u2'],
        ),
        DailyTrafficPoint(
          dateKey: '2026-12-01',
          dau: 2,
          sessions: 4,
          videoPlays: 3,
          activeUids: ['u2', 'u3'],
        ),
        DailyTrafficPoint(
          dateKey: '2026-11-30',
          dau: 1,
          sessions: 2,
          videoPlays: 1,
          activeUids: ['u3'],
        ),
        DailyTrafficPoint(
          dateKey: '2026-11-29',
          dau: 1,
          sessions: 1,
          videoPlays: 1,
          activeUids: ['u1'],
        ),
        DailyTrafficPoint(
          dateKey: '2026-11-28',
          dau: 1,
          sessions: 1,
          videoPlays: 1,
          activeUids: ['u2'],
        ),
        DailyTrafficPoint(
          dateKey: '2026-11-27',
          dau: 1,
          sessions: 1,
          videoPlays: 1,
          activeUids: ['u3'],
        ),
        DailyTrafficPoint(
          dateKey: '2026-11-26',
          dau: 1,
          sessions: 1,
          videoPlays: 1,
          activeUids: ['u1'],
        ),
        DailyTrafficPoint(
          dateKey: '2026-11-20',
          dau: 2,
          sessions: 3,
          videoPlays: 4,
          activeUids: ['u4', 'u5'],
        ),
      ],
      now: DateTime(2026, 12, 2),
    );

    expect(summary.dailySeries.first.dateKey, '2026-11-20');
    expect(summary.dailySeries.last.dateKey, '2026-12-02');
    expect(summary.dauToday, 2);
    expect(summary.wau7Days, 3); // u1, u2, u3 in latest 7 days
    expect(summary.mau30Days, 5); // u1..u5 across all points
    expect(summary.todaySessions, 5);
    expect(summary.todayVideoPlays, 7);
    expect(summary.todayAdImpressions, 12);
    expect(summary.dailySeries.last.estimatedAdImpressions, 12);
    expect(summary.stickinessPercent, closeTo(40.0, 0.01));
    expect(summary.avgPlaysPerActiveUser, closeTo(3.5, 0.01));
  });

  test('MessagingService sanitizes endpoints and blocks global_chat notifications', () {
    expect(MessagingService.sanitizeEndpoint('/dandadan-sub-indo/'), 'dandadan-sub-indo');
    expect(
      MessagingService.sanitizeEndpoint('https://ylnime.com/?series=solo-leveling-s2'),
      'solo-leveling-s2',
    );
    expect(MessagingService.sanitizeEndpoint('bad slug with space'), '');
    expect(MessagingService.isAllowedNotificationType('private_chat'), isTrue);
    expect(MessagingService.isAllowedNotificationType('new_episode'), isTrue);
    expect(MessagingService.isAllowedNotificationType('reply'), isTrue);
    expect(MessagingService.isAllowedNotificationType('schedule_reminder'), isTrue);
    expect(MessagingService.isAllowedNotificationType('global_chat'), isFalse);
  });

  test('ChatService computes sorted room IDs and sums unread friend messages cleanly', () {
    expect(ChatService.roomIdFor('uid_b', 'uid_a'), 'uid_a_uid_b');
    expect(ChatService.roomIdFor('uid_a', 'uid_b'), 'uid_a_uid_b');
    final unread = ChatService.countUnreadForUser([
      {'unreadCounts': {'me': 3, 'peer': 1}},
      {'unreadCounts': {'me': 2}},
      {'unreadCounts': null},
    ], 'me');
    expect(unread, 5);
  });

  test('EpisodeDanmakuController sanitizes slashes and StreamLink excludes HLS from MP4 downloads', () {
    expect(EpisodeDanmakuController.safeDocId('anime/ep-1'), 'anime__ep-1');

    const mp4Stream = StreamLink(
      driver: 'Server 1',
      link: 'https://cdn.example.com/ep1.mp4',
      index: 0,
      quality: '720p',
      type: 'mp4',
      isDirect: true,
    );
    const hlsStream = StreamLink(
      driver: 'HLS Server',
      link: 'https://cdn.example.com/master.m3u8',
      index: 1,
      quality: '720p',
      type: 'hls',
      isDirect: true,
    );

    final episode = EpisodeDetail(
      title: 'Ep 1',
      baseUrl: 'https://ylnime-api.vercel.app',
      id: 'ep-1',
      mirror360p: const [],
      mirror480p: const [],
      mirror720p: [hlsStream, mp4Stream],
    );

    expect(mp4Stream.isDownloadable, isTrue);
    expect(hlsStream.isDownloadable, isFalse);
    expect(episode.orderedPlayableStreams(mp4Only: true), [mp4Stream]);
  });

  test('AniListDiscoveryService matches seasonal Romaji titles directly to YLnime catalog', () {
    expect(
      AniListDiscoveryService.normalizeTitleForMatch('Sousou no Frieren 2nd Season'),
      'sousou no frieren',
    );
    expect(
      AniListDiscoveryService.normalizeTitleForMatch('Dandadan Part 2 (Sub Indo)'),
      'dandadan',
    );

    final queries = AniListDiscoveryService.buildSearchQueries(
      'Kaguya-sama wa Kokurasetai: Ultra Romantic',
      ['Kaguya-sama: Love is War'],
    );
    expect(queries, contains('kaguya sama wa kokurasetai'));
    expect(queries, contains('kaguya sama'));

    final ylnimeCatalog = [
      (
        endpoint: 'frieren-beyond-journeys-end-sub-indo',
        title: 'Sousou no Frieren',
        thumb: 'https://ylnime.com/frieren.jpg',
      ),
      (
        endpoint: 'dandadan-sub-indo',
        title: 'Dandadan Season 2',
        thumb: 'https://ylnime.com/dandadan.jpg',
      ),
      (
        endpoint: 'one-piece-sub-indo',
        title: 'One Piece',
        thumb: 'https://ylnime.com/op.jpg',
      ),
    ];

    final frierenHit = AniListDiscoveryService.findBestCatalogMatch(
      ['Sousou no Frieren 2nd Season', "Frieren: Beyond Journey's End"],
      ylnimeCatalog,
    );
    expect(frierenHit, isNotNull);
    expect(frierenHit!.endpoint, 'frieren-beyond-journeys-end-sub-indo');

    final noHit = AniListDiscoveryService.findBestCatalogMatch(
      ['Completely Unknown Original OVA'],
      ylnimeCatalog,
    );
    expect(noHit, isNull);

    final card = DiscoveryAnimeCard.fromAniList({
      'id': 154587,
      'title': {'romaji': 'Sousou no Frieren 2nd Season'},
      'synonyms': ['Frieren S2'],
      'coverImage': {'extraLarge': 'https://s4.anilist.co/frieren.jpg'},
      'meanScore': 91,
      'season': 'WINTER',
      'seasonYear': 2026,
      'genres': ['Adventure', 'Fantasy'],
      'ylnimeEndpoint': frierenHit.endpoint,
      'ylnimeTitle': frierenHit.title,
    });
    expect(card.isPlayableOnYlnime, isTrue);
    expect(card.ylnimeEndpoint, 'frieren-beyond-journeys-end-sub-indo');
    final roundTrip = DiscoveryAnimeCard.fromAniList(card.toCacheMap());
    expect(roundTrip.ylnimeEndpoint, 'frieren-beyond-journeys-end-sub-indo');
    expect(roundTrip.score, 9.1);
  });

  test('DownloadService cancelDownload clears missing/active item without throwing', () async {
    await DownloadService.instance.cancelDownload('non-existent-ep');
    expect(DownloadService.instance.getItem('non-existent-ep'), isNull);
  });

  testWidgets('ChatMessageBubble renders Watch Party invite card with Join CTA and NimexxSectionHeader stays clean', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildNimexxDarkTheme(),
        home: Scaffold(
          body: Column(
            children: [
              const NimexxSectionHeader(
                title: 'Obrolan Global',
                badgeText: '12 Online',
              ),
              ChatMessageBubble(
                messageId: 'm-party-1',
                text: 'Yuk nonton bareng!',
                timestamp: DateTime(2026, 12, 2, 12, 0),
                isMe: false,
                senderName: 'Budi',
                tagData: const {
                  'type': 'watch_party',
                  'partyCode': 'NIME7K',
                  'seriesTitle': 'Dandadan',
                  'episodeTitle': 'Episode 5',
                },
                onSwipeReply: () {},
                onLongPress: () {},
                onReactEmoji: (_) {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('OBROLAN GLOBAL'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(NimexxSectionHeader),
        matching: find.byWidgetPredicate((w) {
          if (w is! Container) return false;
          final dec = w.decoration;
          return dec is BoxDecoration &&
              dec.color == NimexxColors.accentBright &&
              w.constraints?.minWidth == 4.0;
        }),
      ),
      findsOneWidget,
    );
    expect(find.text('12 Online'), findsOneWidget);
    expect(find.text('Nobar · Kode NIME7K'), findsOneWidget);
    expect(find.text('Dandadan'), findsOneWidget);
    expect(find.text('Gabung'), findsOneWidget);
  });

  test('ArtworkRecoveryService canonicalizes proxy URLs, migrates old hosts, and heals broken images', () async {
    expect(
      ArtworkRecoveryService.extractCanonicalSourceUrl(
        'https://old-api.vercel.app/api/v1/proxy-image?url=https%3A%2F%2Fcdn.myanimelist.net%2Fimages%2Fanime%2F1584%2F143719.jpg',
      ),
      'https://cdn.myanimelist.net/images/anime/1584/143719.jpg',
    );
    expect(
      ArtworkRecoveryService.extractCanonicalSourceUrl('/uploads/relative-old.jpg'),
      '',
    );

    expect(
      ArtworkRecoveryService.deriveSearchTitle(
        title: 'One Piece Episode 1120 (Sub Indo)',
        endpoint: 'one-piece-sub-indo',
      ),
      'One Piece',
    );
    expect(
      ArtworkRecoveryService.deriveSearchTitle(
        title: 'Anime',
        endpoint: 'sousou-no-frieren-sub-indo',
      ),
      'sousou no frieren',
    );

    final svc = ArtworkRecoveryService.forTesting(client: _FakeRecoveryHttpClient());

    // Old proxy URL from retired domain gets rewritten to current activeBaseUrl immediately
    final migrated = svc.resolveDisplayUrl(
      'https://legacy-nimexx.vercel.app/api/v1/proxy-image?url=https%3A%2F%2Fcdn.myanimelist.net%2Fimages%2Fanime%2F1.jpg',
      title: 'Dandadan',
      activeBaseUrl: 'https://ylnime-api.vercel.app/api/v1',
    );
    expect(
      migrated,
      'https://ylnime-api.vercel.app/api/v1/proxy-image?url=https%3A%2F%2Fcdn.myanimelist.net%2Fimages%2Fanime%2F1.jpg',
    );

    // Dead scraper URL (e.g. otakudesu.blog) recovers clean AniList cover & caches it
    final recovered = await svc.recoverCoverUrl(
      title: 'Sousou no Frieren (Sub Indo)',
      endpoint: 'frieren-sub-indo',
      brokenUrl: 'https://otakudesu.blog/wp-content/uploads/frieren.jpg',
      activeBaseUrl: 'https://ylnime-api.vercel.app/api/v1',
    );
    expect(recovered, 'https://s4.anilist.co/cover/frieren-hd.jpg');
    expect(
      svc.getCachedRecoveredUrl(
        title: 'Sousou no Frieren (Sub Indo)',
        endpoint: 'frieren-sub-indo',
      ),
      'https://s4.anilist.co/cover/frieren-hd.jpg',
    );

    // Seasonal cache keys automatically roll over across years and seasons
    expect(
      AniListDiscoveryService.currentSeason(DateTime(2026, 12, 2)),
      ('FALL', 2026),
    );
    expect(
      AniListDiscoveryService.currentSeason(DateTime(2027, 1, 1)),
      ('WINTER', 2027),
    );
    expect(
      AniListDiscoveryService.seasonalCacheKeyFor('FALL', 2026),
      isNot(AniListDiscoveryService.seasonalCacheKeyFor('WINTER', 2027)),
    );
  });

  testWidgets('NimexxAwardBannerCard & NimexxAwardPage render 7 interactive slides, persona & share bar', (
    tester,
  ) async {
    // Schedule rules: Year-End Event active Dec 1 - Jan 10, regular days hidden on Home
    expect(
      RemoteConfigService.isAwardEventSeason(
        now: DateTime(2026, 12, 2),
        modeOverride: 'auto',
      ),
      isTrue,
    );
    expect(
      RemoteConfigService.isAwardEventSeason(
        now: DateTime(2027, 1, 5),
        modeOverride: 'auto',
      ),
      isTrue,
    );
    expect(
      RemoteConfigService.resolveAwardEventYear(now: DateTime(2027, 1, 5)),
      2026,
    );
    expect(
      RemoteConfigService.isAwardEventSeason(
        now: DateTime(2026, 6, 15),
        modeOverride: 'auto',
      ),
      isFalse,
    );
    expect(
      RemoteConfigService.isAwardEventSeason(
        now: DateTime(2026, 6, 15),
        modeOverride: 'on',
      ),
      isTrue,
    );
    expect(
      RemoteConfigService.isAwardEventSeason(
        now: DateTime(2026, 12, 20),
        modeOverride: 'off',
      ),
      isFalse,
    );

    // Home Event Banner hidden off-season, visible & dismissible when active
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('home_banner_off'),
        theme: buildNimexxDarkTheme(),
        home: const Scaffold(
          body: NimexxAwardHomeBanner(forceShowEvent: false, yearOverride: 2026),
        ),
      ),
    );
    expect(find.text('NIMEXX AWARD 2026'), findsNothing);

    bool homeBannerOpened = false;
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('home_banner_on'),
        theme: buildNimexxDarkTheme(),
        home: Scaffold(
          body: NimexxAwardHomeBanner(
            forceShowEvent: true,
            yearOverride: 2026,
            onOpenOverride: () => homeBannerOpened = true,
          ),
        ),
      ),
    );
    expect(find.text('NIMEXX AWARD 2026'), findsOneWidget);
    await tester.tap(find.text('Buka'));
    await tester.pump();
    expect(homeBannerOpened, isTrue);
    await tester.tap(find.byTooltip('Tutup pengingat Award'));
    await tester.pump();
    expect(find.text('NIMEXX AWARD 2026'), findsNothing);

    // Profile card renders daily Live Recap mode off-season
    bool openedAward = false;
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('profile_banner_live'),
        theme: buildNimexxDarkTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: NimexxAwardBannerCard(
              year: 2026,
              isEventActive: false,
              onOpenAward: () => openedAward = true,
            ),
          ),
        ),
      ),
    );
    expect(find.text('REKAP LIVE 2026'), findsOneWidget);
    expect(find.text('Lihat Rekap Live'), findsOneWidget);

    // Profile card upgrades to Festive Year-End edition during December event
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('profile_banner_event'),
        theme: buildNimexxDarkTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: NimexxAwardBannerCard(
              year: 2026,
              isEventActive: true,
              onOpenAward: () => openedAward = true,
            ),
          ),
        ),
      ),
    );
    expect(find.text('EDISI AKHIR TAHUN 2026'), findsOneWidget);
    expect(find.text('Nimexx Award 2026 Sudah Hadir'), findsOneWidget);
    await tester.tap(find.text('Buka Nimexx Award 2026'));
    await tester.pumpAndSettle();
    expect(openedAward, isTrue);

    final data = NimexxAwardData(
      displayName: 'Reno',
      userLevel: 35,
      rankCode: 'C',
      totalEpisodes: 52,
      totalFavorites: 12,
      totalComments: 8,
      streakDays: 5,
      year: 2026,
      topFavorites: const [
        {
          'title': 'Dandadan',
          'endpoint': 'dandadan',
          'thumb': 'https://s4.anilist.co/cover/dandadan.jpg',
          'genres': ['Action', 'Comedy'],
          'currentEp': 10,
        },
        {
          'title': 'Frieren',
          'endpoint': 'frieren',
          'thumb': 'https://s4.anilist.co/cover/frieren.jpg',
          'genres': ['Adventure', 'Fantasy'],
          'currentEp': 4,
        },
      ],
      recentHistory: [
        {
          'animeTitle': 'Solo Leveling',
          'title': 'Episode 12',
          'animeEndpoint': 'solo',
          'thumb': 'https://s4.anilist.co/cover/solo-leveling.jpg',
          'genres': ['Action', 'Fantasy'],
          'watchedAtMs': DateTime(2026, 11, 20, 21, 30).millisecondsSinceEpoch,
        },
        {
          'animeTitle': 'Frieren',
          'title': 'Episode 5',
          'animeEndpoint': 'frieren',
          'thumb': 'https://s4.anilist.co/cover/frieren.jpg',
          'genres': ['Fantasy', 'Adventure'],
          'watchedAtMs': DateTime(2026, 10, 10, 14, 0).millisecondsSinceEpoch,
        },
      ],
    );
    expect(data.hoursWatched, '20.8');
    expect(data.uniqueSeriesCount, 3);
    expect(data.showcaseFavorites.length, 3);
    expect(data.topGenres.first.name, 'Fantasy');
    expect(data.dailyWatchMenu[1].count, 1);
    expect(data.dailyWatchMenu[2].count, 1);
    expect(data.viewingPersona.title, isNotEmpty);
    final shareText = data.buildShareSummaryText(
      shareUrl: RemoteConfigService.shareAwardUrl,
    );
    expect(shareText, contains('Nimexx Award 2026'));
    expect(shareText, contains('https://nimexx.web.app/award'));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildNimexxDarkTheme(),
        home: NimexxAwardPage(data: data, autoAdvance: false, enableAudio: false),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    // Slide 1: Opener + Sound toggle in header
    expect(find.text('Tahun luar biasa di Nimexx pun berlalu'), findsOneWidget);
    expect(find.text('RECAP'), findsOneWidget);
    expect(find.byTooltip('Bisukan Suara'), findsOneWidget);
    await tester.tap(find.byTooltip('Bisukan Suara'));
    await tester.pump();
    expect(find.byTooltip('Nyalakan Suara'), findsOneWidget);
    expect(find.text('Bagikan'), findsOneWidget);

    // Slide 2: Favorites
    await tester.tap(find.byTooltip('Slide Berikutnya'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('ANIME FAVORIT'), findsOneWidget);
    expect(find.text('DANDADAN'), findsOneWidget);

    // Slide 3: Perforated Ticket Pass + 3D tilt gesture
    await tester.tap(find.byTooltip('Slide Berikutnya'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('SERI PALING MENONJOL'), findsOneWidget);
    expect(find.text('Geser kartu untuk efek 3D'), findsOneWidget);
    await tester.drag(find.text('SERI PALING MENONJOL'), const Offset(40, -25));
    await tester.pump(const Duration(milliseconds: 100));

    // Slide 4: Crimson LED Stats + Daily Menu tickets
    await tester.tap(find.byTooltip('Slide Berikutnya'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('MENU HARIANMU'), findsOneWidget);
    expect(find.text('52 EPISODE'), findsOneWidget);
    expect(find.text('MALAM'), findsOneWidget);

    // Slide 5: Spiral Calendar + interactive tab tap
    await tester.tap(find.byTooltip('Slide Berikutnya'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('KALENDER TONTONANMU'), findsOneWidget);
    expect(find.text('MARATON FAVORIT'), findsOneWidget);
    await tester.tap(find.text('MARATON FAVORIT'));
    await tester.pump(const Duration(milliseconds: 300));

    // Slide 6: New Persona & Minat Utama (Interests) Slide
    await tester.tap(find.byTooltip('Slide Berikutnya'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('MINAT UTAMA'), findsOneWidget);
    expect(find.text(data.viewingPersona.title), findsOneWidget);
    expect(find.text('Fantasy'), findsOneWidget);

    // Slide 7: Light Print-Editorial Collectible Card
    await tester.tap(find.byTooltip('Slide Berikutnya'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('PENGHARGAAN NIMEXX'), findsOneWidget);
    expect(find.text('Maraton 10 Ep'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 6));
  });

  test('RemoteConfigService live admin overrides update state & admin bypass', () {
    RemoteConfigService.resetForTesting();
    try {
      expect(RemoteConfigService.hasLiveOverrides, isFalse);
      expect(RemoteConfigService.isAdminSession, isFalse);
      expect(RemoteConfigService.announcementNotifier.value.isVisible, isFalse);
      expect(RemoteConfigService.gateNotifier.value.isBlocked, isFalse);

      RemoteConfigService.applyLiveOverridesForTesting({
        'ylnime_api_base_url': 'https://custom-api.example.com',
        'maintenance': true,
        'maintenance_title': 'Server Upgrade',
        'maintenance_reason': 'Migrasi database selesai sebentar lagi.',
        'award_event_mode': 'on',
        'award_event_year': 2027,
        'share_award_url': 'https://nimexx.app/award',
        'announcement_enabled': true,
        'announcement_title': 'Info Rilis',
        'announcement_message': 'Kualitas 1080p kini aktif di semua server.',
      });

      expect(RemoteConfigService.hasLiveOverrides, isTrue);
      expect(
        RemoteConfigService.baseUrl,
        'https://custom-api.example.com/api/v1',
      );
      expect(RemoteConfigService.gateNotifier.value.isMaintenance, isTrue);
      expect(RemoteConfigService.gateNotifier.value.title, 'Server Upgrade');
      expect(RemoteConfigService.awardEventMode, 'on');
      expect(RemoteConfigService.awardEventYear, 2027);
      expect(RemoteConfigService.shareAwardUrl, 'https://nimexx.app/award');
      expect(RemoteConfigService.announcementNotifier.value.isVisible, isTrue);
      expect(RemoteConfigService.announcementNotifier.value.title, 'Info Rilis');

      RemoteConfigService.setAdminSession(true);
      expect(RemoteConfigService.isAdminSession, isTrue);
      // Gate remains accurate so Admin Panel status badges & preview work.
      expect(RemoteConfigService.gateNotifier.value.isMaintenance, isTrue);

      final snap = RemoteConfigService.currentEffectiveSnapshot;
      expect(snap['maintenance'], isTrue);
      expect(snap['award_event_mode'], 'on');
      expect(snap['announcement_enabled'], isTrue);
    } finally {
      RemoteConfigService.resetForTesting();
    }

    expect(RemoteConfigService.hasLiveOverrides, isFalse);
    expect(RemoteConfigService.isAdminSession, isFalse);
    expect(RemoteConfigService.announcementNotifier.value.isVisible, isFalse);
  });

  testWidgets(
    'AdminRemoteConfigPage renders responsive layout & runs API probe',
    (WidgetTester tester) async {
      RemoteConfigService.resetForTesting();
      RemoteConfigService.applyLiveOverridesForTesting({
        'ylnime_api_base_url': 'https://ylnime-api.vercel.app/api/v1',
        'maintenance': true,
        'award_event_mode': 'auto',
      });
      RemoteConfigService.setAdminSession(true);
      addTearDown(RemoteConfigService.resetForTesting);

      // 1. Mobile layout (< 900px) with 5-tab NavigationBar
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildNimexxDarkTheme(),
          home: AdminRemoteConfigPage(
            testHttpClient: _FakeAdminProbeHttpClient(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Ringkasan'), findsOneWidget);
      expect(find.text('Statistik'), findsOneWidget);
      expect(find.text('Moderasi'), findsOneWidget);
      expect(find.text('Pengguna'), findsOneWidget);
      expect(find.text('Kontrol'), findsOneWidget);
      expect(find.text('Kontrol App & Live Config'), findsOneWidget);
      expect(
        find.text('Sumber Aktif: Live Control Admin (Firestore)'),
        findsOneWidget,
      );
      expect(find.text('Simpan & Terapkan Live'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final probeButton = find.text('Tes Koneksi API');
      await tester.scrollUntilVisible(
        probeButton,
        280,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(probeButton),
        alignment: 0.5,
      );
      await tester.pump();
      await tester.tap(probeButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('HTTP 200'), findsOneWidget);

      final aktifTerus = find.text('Aktif Terus');
      await tester.scrollUntilVisible(
        aktifTerus,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(aktifTerus),
        alignment: 0.5,
      );
      await tester.pump();
      await tester.tap(aktifTerus);
      await tester.pump();
      expect(tester.takeException(), isNull);

      // 2. Desktop layout (>= 900px) with permanent AdminSidebar
      tester.view.physicalSize = const Size(1280, 820);
      await tester.pump();
      expect(find.byType(AdminSidebar), findsOneWidget);
      expect(find.text('Nimexx Studio'), findsOneWidget);
      expect(find.text('Maintenance Aktif (Bypass Admin)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'HistoryService merges local Hive cache, public_history, & legacy timestamp items',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('nimexx_hist_test_');
      try {
        Hive.init(tempDir.path);
        await Hive.openBox('api_cache');

        final svc = HistoryService();
        const uid = 'user_hist_1';

        await svc.saveLocalWatchHistoryEntry(
          uid: uid,
          episodeId: '/dandadan/ep-2/',
          episodeTitle: 'Episode 2',
          animeTitle: 'Dandadan',
          thumbUrl: 'https://cdn.myanimelist.net/images/anime/1.jpg',
          animeEndpoint: 'dandadan',
          watchedAtMs: 1700000200000,
        );

        final local = svc.getLocalWatchHistory(uid);
        expect(local.length, 1);
        expect(local.first['animeTitle'], 'Dandadan');

        // Legacy Firestore doc using `timestamp` (no `watchedAt`) + `public_history` item
        final merged = HistoryService.mergeWatchHistorySources(
          firestoreItems: [
            {
              'episodeId': 'legacy-ep-1',
              'title': 'Episode 1',
              'animeTitle': 'Frieren',
              'timestamp': '2026-01-01T10:00:00Z',
            },
            {
              'episodeId': '/dandadan/ep-2/',
              'title': 'Episode 2 Updated',
              'thumb': '',
            },
          ],
          publicItems: [
            {
              'episodeId': 'pub-ep-3',
              'title': 'Episode 3',
              'animeTitle': 'Bleach',
              'watchedAtMs': 1796000000000,
            },
          ],
          localItems: local,
        );

        expect(merged.length, 3);
        expect(merged.first['episodeId'], 'pub-ep-3');
        // Legacy doc without `watchedAt` is still preserved cleanly!
        final dandadan = merged.firstWhere(
          (e) => e['episodeId'] == '/dandadan/ep-2/',
        );
        expect(dandadan['title'], 'Episode 2 Updated');
        expect(
          dandadan['thumb'],
          'https://cdn.myanimelist.net/images/anime/1.jpg',
        );

        await svc.removeHistoryEntry(
          uid: uid,
          docId: '__dandadan__ep-2__',
          episodeId: '/dandadan/ep-2/',
        );
        expect(svc.getLocalWatchHistory(uid), isEmpty);

        await svc.saveLocalWatchHistoryEntry(
          uid: uid,
          episodeId: 'ep-99',
          episodeTitle: 'Episode 99',
          animeTitle: 'One Piece',
          thumbUrl: '',
          animeEndpoint: 'one-piece',
        );
        expect(svc.getLocalWatchHistory(uid).length, 1);
        await svc.clearAllHistory(uid);
        expect(svc.getLocalWatchHistory(uid), isEmpty);
      } finally {
        if (Hive.isBoxOpen('api_cache')) {
          await Hive.box('api_cache').close();
        }
        await Hive.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    },
  );

  testWidgets(
    'shrinkWrap listSkeleton in Slivers & HistoryPage/ProfilePage mount without exceptions',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildNimexxDarkTheme(),
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    children: [
                      NimexxStateViews.listSkeleton(count: 3, shrinkWrap: true),
                    ],
                  ),
                ),
                SliverToBoxAdapter(
                  child: NimexxStateViews.listSkeleton(count: 3, shrinkWrap: true),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildNimexxDarkTheme(),
          home: const HistoryPage(),
        ),
      );
      await tester.pump();
      expect(find.text('Login Diperlukan'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildNimexxDarkTheme(),
          home: const ProfilePage(),
        ),
      );
      await tester.pump();
      expect(find.text('Belum Masuk Akun'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final sched = ReleaseSchedule.fromJson({
        'title': 'Dandadan',
        'slug': 'dandadan-sub-indo',
        'day': 'Kamis',
        'date': '3 Desember 2026',
      });
      expect(sched.updatedDay, 'Kamis');
      expect(sched.endpoint, 'dandadan-sub-indo');

      await tester.pumpWidget(
        MaterialApp(
          theme: buildNimexxDarkTheme(),
          home: const NotificationPage(),
        ),
      );
      await tester.pump();
      expect(find.text('Perlu Masuk Akun'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'Batch 1 config: Android App ID & Manifest biometric permission are configured',
    () {
      expect(
        DefaultFirebaseOptions.android.appId,
        '1:853090632109:android:f08bfb0081933907556124',
      );
      final gradleKts =
          File('android/app/build.gradle.kts').readAsStringSync();
      expect(gradleKts, contains('applicationId = "id.nimexx.app"'));
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android.permission.USE_BIOMETRIC'));
    },
  );

  test(
    'UserModerationService blocks/unblocks target UIDs cleanly and notifies listeners',
    () {
      final svc = UserModerationService.instance;
      svc.resetForTesting();
      int notifyCount = 0;
      void listener() => notifyCount++;
      svc.addListener(listener);
      try {
        svc.setBlockedUidsForTesting(['  user_abc  ', '']);
        expect(svc.isBlocked('user_abc'), isTrue);
        expect(svc.isBlocked('user_other'), isFalse);
        expect(svc.isBlocked(''), isFalse);
        expect(svc.isBlocked(null), isFalse);
        expect(notifyCount, 1);

        svc.resetForTesting();
        expect(svc.isBlocked('user_abc'), isFalse);
        expect(notifyCount, 2);
      } finally {
        svc.removeListener(listener);
        svc.resetForTesting();
      }
    },
  );

  test(
    'DownloadService.deleteDownload cancels active transfer without saving paused state',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final tempDir = await Directory.systemTemp.createTemp('nimexx_dl_cancel_');
      try {
        Hive.init(tempDir.path);
        await Hive.openBox('api_cache');

        server.listen((HttpRequest req) async {
          req.response.statusCode = 200;
          req.response.headers.contentLength = 1024 * 1024;
          req.response.add(List<int>.filled(4096, 65));
          await req.response.flush();
          await Future<void>.delayed(const Duration(seconds: 3));
          try {
            await req.response.close();
          } catch (_) {}
        });

        const epId = 'cancel-test-ep-1';
        await DownloadService.instance.startDownload(
          episodeId: epId,
          episodeTitle: 'Episode 1',
          animeTitle: 'Test Anime',
          animeEndpoint: 'test-anime',
          thumbUrl: '',
          quality: '720p',
          sourceUrl: 'http://127.0.0.1:${server.port}/video.mp4',
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(DownloadService.instance.getItem(epId), isNotNull);

        await DownloadService.instance.deleteDownload(epId);
        await Future<void>.delayed(const Duration(milliseconds: 120));

        expect(DownloadService.instance.getItem(epId), isNull);
      } finally {
        await server.close(force: true);
        if (Hive.isBoxOpen('api_cache')) {
          await Hive.box('api_cache').close();
        }
        await Hive.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    },
  );

  testWidgets(
    'AdminRoleGuard blocks non-admin users and allows admin users',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildNimexxDarkTheme(),
          home: AdminRoleGuard(
            key: const ValueKey('non-admin'),
            roleChecker: () async => false,
            child: const Scaffold(body: Text('Secret Admin Panel')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Secret Admin Panel'), findsNothing);
      expect(find.text('Akses Admin Ditolak'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildNimexxDarkTheme(),
          home: AdminRoleGuard(
            key: const ValueKey('admin'),
            roleChecker: () async => true,
            child: const Scaffold(body: Text('Secret Admin Panel')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Secret Admin Panel'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'RecentlyCompletedService.mergeSources excludes older-year archives and deduplicates trailing slashes',
    () {
      OngoingAnime mk(String title, String ep, {String year = '2026'}) =>
          OngoingAnime(
            title: title,
            thumb: '',
            endpoint: ep,
            totalEpisode: 'Tamat · 12 Eps',
            updatedOn: year.isEmpty ? 'Baru Tamat' : 'Selesai $year',
          );

      final merged = RecentlyCompletedService.mergeSources(
        firestoreItems: [mk('Frieren S2', 'frieren-s2/')],
        apiItems: [
          mk('Frieren S2 Duplicate', 'frieren-s2'),
          mk('Old 2022 Series', 'komisan-2022', year: '2022'),
          mk('Old 2004 Classic', 'nanoha-2004', year: '2004'),
          mk('Still Airing', 'still-airing/'),
          mk('Nige Jouzu S2', 'nige-jouzu-s2'),
        ],
        anilistItems: [
          mk('Clevatess II', 'clevatess-s2'),
          mk('Hell Mode S2', 'hell-mode-s2'),
          mk('Seihantai S2', 'seihantai-s2'),
          mk('Nige Jouzu Dup', 'nige-jouzu-s2/'),
        ],
        catalogBackfill: [mk('Archive Filler', 'archive-filler', year: '2021')],
        ongoingNormalizedSlugs: {'still-airing'},
        referenceYear: 2026,
      );

      expect(
        merged.map((e) => e.endpoint).toList(),
        [
          'frieren-s2/',
          'nige-jouzu-s2',
          'clevatess-s2',
          'hell-mode-s2',
          'seihantai-s2',
        ],
      );

      // Season-number preference picks exact Season 2 over Season 1 when available
      final sequelHit = AniListDiscoveryService.findBestCatalogMatch(
        ['Hell Mode 2nd Season'],
        [
          (endpoint: 'hell-mode-s1', title: 'Hell Mode', thumb: ''),
          (endpoint: 'hell-mode-s2', title: 'Hell Mode Season 2', thumb: ''),
        ],
      );
      expect(sequelHit?.endpoint, 'hell-mode-s2');
    },
  );

  testWidgets(
    'RecentlyCompletedSection & CompletedAnimePage render Baru Tamat and filter chips without errors',
    (WidgetTester tester) async {
      await HttpOverrides.runZoned(
        () async {
          await tester.pumpWidget(
            MaterialApp(
              theme: buildNimexxDarkTheme(),
              home: const Scaffold(
                body: SingleChildScrollView(child: RecentlyCompletedSection()),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('BARU TAMAT'), findsOneWidget);
          expect(find.text('Eks Ongoing'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            MaterialApp(
              theme: buildNimexxDarkTheme(),
              home: const CompletedAnimePage(initialFilter: 0),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Baru Tamat (Eks Ongoing)'), findsOneWidget);
          expect(find.text('Semua Tamat'), findsOneWidget);
          expect(find.text('Movie'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
        createHttpClient: (_) => _InstantMockHttpClient(),
      );
    },
  );
}

class _FakeRecoveryHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    String body = '{}';
    if (request.url.host == 'graphql.anilist.co') {
      body = jsonEncode({
        'data': {
          'Page': {
            'media': [
              {
                'title': {
                  'romaji': 'Sousou no Frieren',
                  'english': "Frieren: Beyond Journey's End",
                },
                'synonyms': ['Frieren'],
                'coverImage': {
                  'extraLarge': 'https://s4.anilist.co/cover/frieren-hd.jpg',
                },
              },
            ],
          },
        },
      });
    }
    return http.StreamedResponse(Stream<List<int>>.value(utf8.encode(body)), 200);
  }
}

class _FakeArtworkHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final host = request.url.host;
    String body = '{}';
    if (host == 'graphql.anilist.co') {
      body = jsonEncode({
        'data': {
          'm0': {
            'id': 918,
            'title': {'romaji': 'Gintama'},
            'bannerImage': 'https://s4.anilist.co/banner/gintama.jpg',
            'coverImage': {'extraLarge': 'https://s4.anilist.co/cover/gintama.jpg'},
          },
          'm1': {
            'media': [
              {
                'id': 555,
                'title': {'romaji': 'Kitsu Fallback Anime'},
                'bannerImage': null,
                'coverImage': {'extraLarge': 'https://s4.anilist.co/cover/555.jpg'},
              },
            ],
          },
        },
      });
    } else if (host == 'kitsu.io') {
      body = jsonEncode({
        'data': [
          {
            'attributes': {
              'coverImage': {
                'original': 'https://media.kitsu.app/anime/cover_images/42/original.jpg',
              },
            },
          },
        ],
      });
    }
    final bytes = utf8.encode(body);
    return http.StreamedResponse(Stream<List<int>>.value(bytes), 200);
  }
}

class _FakeAdminProbeHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final payload = jsonEncode({'status': true, 'data': <dynamic>[]});
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(payload)),
      200,
    );
  }
}

class _FakeVideoPlayerPlatform extends VideoPlayerPlatform {
  final Map<int, StreamController<VideoEvent>> _events = {};
  final Set<int> _initializedSent = {};
  int _nextId = 1;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = _nextId++;
    _events[id] = StreamController<VideoEvent>.broadcast();
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    final ctrl = _events[playerId] ??= StreamController<VideoEvent>.broadcast();
    if (_initializedSent.add(playerId)) {
      scheduleMicrotask(() {
        if (!ctrl.isClosed) {
          ctrl.add(
            VideoEvent(
              eventType: VideoEventType.initialized,
              duration: const Duration(minutes: 24),
              size: const Size(1280, 720),
            ),
          );
        }
      });
    }
    return ctrl.stream;
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> play(int playerId) async {
    _events[playerId]?.add(
      VideoEvent(eventType: VideoEventType.isPlayingStateUpdate, isPlaying: true),
    );
  }

  @override
  Future<void> pause(int playerId) async {
    _events[playerId]?.add(
      VideoEvent(eventType: VideoEventType.isPlayingStateUpdate, isPlaying: false),
    );
  }

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<Duration> getPosition(int playerId) async => const Duration(seconds: 10);

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) {
    return ColoredBox(key: ValueKey('fake-video-${options.playerId}'), color: Colors.black);
  }

  @override
  Future<void> dispose(int playerId) async {
    _initializedSent.remove(playerId);
    await _events.remove(playerId)?.close();
  }
}

class _InstantMockHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _InstantMockHttpClient();
  }
}

class _PassthroughHttpOverrides extends HttpOverrides {}

class _InstantMockHttpClient implements HttpClient {
  late final HttpClient _passthroughClient = HttpOverrides.runWithHttpOverrides(
    HttpClient.new,
    _PassthroughHttpOverrides(),
  );

  bool _shouldMockHost(String host) {
    return host == 'ylnime-api.vercel.app' ||
        host == 'ylnime.com' ||
        host == 'graphql.anilist.co' ||
        host == 'api.aniskip.com' ||
        host == 'api.jikan.moe' ||
        host == 'kitsu.io';
  }

  @override
  bool autoUncompress = true;

  @override
  Duration? connectionTimeout;

  @override
  Duration idleTimeout = const Duration(seconds: 15);

  @override
  int? maxConnectionsPerHost;

  @override
  String? userAgent;

  @override
  Future<HttpClientRequest> open(
    String method,
    String host,
    int port,
    String path,
  ) async {
    if (!_shouldMockHost(host)) {
      return _passthroughClient.open(method, host, port, path);
    }
    return _InstantMockHttpClientRequest(
      Uri(scheme: 'https', host: host, port: port, path: path),
    );
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    if (!_shouldMockHost(url.host)) {
      return _passthroughClient.openUrl(method, url);
    }
    return _InstantMockHttpClientRequest(url);
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  void close({bool force = false}) {
    _passthroughClient.close(force: force);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _InstantMockHttpClientRequest implements HttpClientRequest {
  _InstantMockHttpClientRequest(this.uri);

  @override
  final Uri uri;

  @override
  final HttpHeaders headers = _InstantMockHttpHeaders();

  @override
  Encoding encoding = utf8;

  @override
  bool bufferOutput = true;

  @override
  int contentLength = -1;

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  bool persistentConnection = false;

  late final Future<HttpClientResponse> _responseFuture = _buildResponse();

  Future<HttpClientResponse> _buildResponse() async {
    final path = uri.path;
    String payload;
    if (uri.host == 'graphql.anilist.co') {
      payload = jsonEncode({
        'data': {
          'm0': {
            'media': [
              {
                'id': 1,
                'title': {'romaji': 'Dandadan'},
                'bannerImage': 'https://s4.anilist.co/banner/dandadan.jpg',
                'coverImage': {'extraLarge': 'https://s4.anilist.co/cover/dandadan.jpg'},
              },
            ],
          },
        },
      });
    } else if (uri.host == 'kitsu.io') {
      payload = jsonEncode({'data': <dynamic>[]});
    } else if (path.endsWith('/popular')) {
      payload = jsonEncode({
        'status': true,
        'message': 'success',
        'data': {
          'animeList': [
            {
              'title': 'Dandadan Most Popular Super Long Title For Narrow Banner Test',
              'slug': 'dandadan-sub-indo',
              'thumb': '',
              'rank': 1,
              'views': '132,167 Views • Mingguan Teratas',
            },
          ],
        },
      });
    } else if (path.endsWith('/ongoing') || path.endsWith('/completed')) {
      payload = jsonEncode({
        'status': true,
        'message': 'success',
        'data': {
          'animeList': <dynamic>[],
          'pagination': {'currentPage': 1, 'totalPages': 1, 'hasNextPage': false},
        },
      });
    } else if (path.endsWith('/schedule')) {
      payload = jsonEncode({
        'status': true,
        'message': 'success',
        'data': <String, dynamic>{},
      });
    } else {
      payload = jsonEncode({
        'status': true,
        'message': 'success',
        'data': <dynamic>[],
      });
    }
    return _InstantMockHttpClientResponse(utf8.encode(payload));
  }

  @override
  void add(List<int> data) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) => stream.drain<void>();

  @override
  Future<HttpClientResponse> close() => _responseFuture;

  @override
  Future<HttpClientResponse> get done => _responseFuture;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _InstantMockHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _InstantMockHttpClientResponse(this._bytes);

  final List<int> _bytes;

  @override
  int get statusCode => 200;

  @override
  String get reasonPhrase => 'OK';

  @override
  int get contentLength => _bytes.length;

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  List<RedirectInfo> get redirects => const <RedirectInfo>[];

  @override
  List<Cookie> get cookies => const <Cookie>[];

  @override
  final HttpHeaders headers = _InstantMockHttpHeaders();

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.value(_bytes).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _InstantMockHttpHeaders implements HttpHeaders {
  final Map<String, List<String>> _values = {};

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _values.putIfAbsent(name.toLowerCase(), () => []).add(value.toString());
  }

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = [value.toString()];
  }

  @override
  String? value(String name) => _values[name.toLowerCase()]?.first;

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _values.forEach(action);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
