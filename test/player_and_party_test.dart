import 'dart:async';
import 'dart:math' as math;
import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nimexx/service/intro_skip_service.dart';
import 'package:nimexx/service/mp4_intro_detector.dart';
import 'package:nimexx/service/watch_party_service.dart';
import 'package:nimexx/service/watch_party_voice_service.dart';
import 'package:nimexx/theme/nimexx_theme.dart';
import 'package:nimexx/widgets/episode/modern_video_player.dart';
import 'package:nimexx/widgets/episode/player_overlay_shell.dart';
import 'package:nimexx/widgets/episode/watch_party_fullscreen_overlay.dart';
import 'package:video_player/video_player.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _TestVideoPlatform extends VideoPlayerPlatform {
  final Map<int, StreamController<VideoEvent>> _events = {};
  final Set<int> _initSent = {};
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
    if (_initSent.add(playerId)) {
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
  Future<void> play(int playerId) async {}
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<Duration> getPosition(int playerId) async =>
      const Duration(seconds: 25);
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Colors.black);

  @override
  Future<void> dispose(int playerId) async {
    _initSent.remove(playerId);
    await _events.remove(playerId)?.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('IntroSkipService.extractEpisodeNumber handles real anime titles without false positives', () {
    expect(
      IntroSkipService.extractEpisodeNumber(
        episodeTitle: "Frieren: Beyond Journey's End Episode 28 Sub Indo",
      ),
      28,
    );
    expect(
      IntroSkipService.extractEpisodeNumber(
        episodeTitle: 'Solo Leveling Season 2 Ep 05 720p',
      ),
      5,
    );
    expect(
      IntroSkipService.extractEpisodeNumber(
        episodeTitle: 'One Piece - 1120 Sub Indo',
      ),
      1120,
    );
    expect(
      IntroSkipService.extractEpisodeNumber(
        episodeTitle: 'Anime Title Season 2 1080p',
        episodeLabel: '7 End',
      ),
      7,
    );
    expect(
      IntroSkipService.extractEpisodeNumber(
        episodeTitle: 'Kimi no Na wa Movie 1080p Sub Indo 2016',
      ),
      isNull,
    );
  });

  test('IntroSkipService.pickBestMalCandidate matches season and ignores MUSIC PVs', () {
    final candidates = <Map<String, dynamic>>[
      {
        'idMal': 52299,
        'format': 'TV',
        'title': {'romaji': 'Ore dake Level Up na Ken', 'english': 'Solo Leveling'},
      },
      {
        'idMal': 58567,
        'format': 'TV',
        'title': {
          'romaji': 'Ore dake Level Up na Ken: Arise from the Shadow',
          'english': 'Solo Leveling Season 2: Arise from the Shadow',
        },
      },
      {
        'idMal': 99999,
        'format': 'MUSIC',
        'title': {'english': 'Solo Leveling Season 2 OP'},
      },
    ];

    expect(
      IntroSkipService.pickBestMalCandidate(
        rawTitle: 'Solo Leveling Season 2',
        targetSeason: 2,
        candidates: candidates,
      ),
      58567,
    );

    // Must never inherit Season 1 timestamps when Season 2 is requested
    expect(
      IntroSkipService.pickBestMalCandidate(
        rawTitle: 'Black Clover Season 2',
        targetSeason: 2,
        candidates: [
          {
            'idMal': 34572,
            'format': 'TV',
            'title': {'romaji': 'Black Clover', 'english': 'Black Clover'},
          },
        ],
      ),
      isNull,
    );

    expect(
      IntroSkipService.pickBestAnimeSkipShowId(
        'Black Clover Season 2',
        const [
          {'id': 'bc-s1', 'name': 'Black Clover'},
        ],
      ),
      isNull,
    );
    expect(
      IntroSkipService.pickBestAnimeSkipShowId(
        'Black Clover Season 2',
        const [
          {'id': 'bc-s1', 'name': 'Black Clover'},
          {'id': 'bc-s2', 'name': 'Black Clover Season 2'},
        ],
      ),
      'bc-s2',
    );
    expect(
      IntroSkipService.pickBestAnimeSkipShowId(
        'Solo Leveling',
        const [
          {'id': 'sl-s2', 'name': 'Solo Leveling Season 2'},
        ],
      ),
      isNull,
    );
  });

  test('IntroSkipService.parseAniSkipResponse parses OP and ED and checks active bounds', () {
    final parsed = IntroSkipService.parseAniSkipResponse(
      {
        'found': true,
        'results': [
          {
            'skipType': 'op',
            'interval': {'startTime': 14.0, 'endTime': 104.0},
            'episodeLength': 1440.0,
          },
          {
            'skipType': 'ed',
            'interval': {'startTime': 1320.0, 'endTime': 1410.0},
            'episodeLength': 1440.0,
          },
        ],
      },
      malId: 52991,
      episodeNumber: 2,
    );

    expect(parsed.hasExactIntro, isTrue);
    expect(parsed.hasExactOutro, isTrue);
    expect(parsed.intro!.isActiveAt(const Duration(seconds: 5)), isFalse);
    expect(parsed.intro!.isActiveAt(const Duration(seconds: 20)), isTrue);
    expect(parsed.intro!.isActiveAt(const Duration(seconds: 105)), isFalse);
    expect(parsed.outro!.isActiveAt(const Duration(seconds: 1330)), isTrue);
  });

  test('IntroSkipService.parseAnimeSkipTimestamps parses Intro and Credits segments', () {
    final parsed = IntroSkipService.parseAnimeSkipTimestamps([
      {'at': 4.0, 'type': {'name': 'Recap'}},
      {'at': 91.0, 'type': {'name': 'New Intro'}},
      {'at': 181.0, 'type': {'name': 'Canon'}},
      {'at': 1320.0, 'type': {'name': 'Credits'}},
      {'at': 1410.0, 'type': {'name': 'Preview'}},
    ], malId: 52991, episodeNumber: 1);

    expect(parsed.hasExactIntro, isTrue);
    expect(parsed.hasExactOutro, isTrue);
    expect(parsed.intro!.start, const Duration(seconds: 91));
    expect(parsed.intro!.end, const Duration(seconds: 181));
    expect(parsed.outro!.start, const Duration(seconds: 1320));
    expect(parsed.outro!.end, const Duration(seconds: 1410));
  });

  test('Mp4IntroDetector.discoverSharedSegment finds shared OP across shifted even/odd episode offsets', () {
    final rngA = math.Random(101);
    final rngB = math.Random(202);
    final target = List<int>.generate(460, (_) => 15000 + rngA.nextInt(12000));
    final ref = List<int>.generate(460, (_) => 15000 + rngB.nextInt(12000));

    // Shared 88-second OP signature (placed at odd offset 261s in ref and even offset 66s in target)
    final opPattern = List<int>.generate(
      88,
      (k) => 22000 + ((k * 7919) % 25000) + ((k % 5 == 0) ? 14000 : 0),
    );
    for (int k = 0; k < opPattern.length; k++) {
      target[66 + k] = opPattern[k];
      ref[261 + k] = (opPattern[k] * 1.15).round(); // Also simulates different scale/quality!
    }

    final hit = Mp4IntroDetector.discoverSharedSegment(
      target,
      ref,
      searchStart: 0,
      searchEnd: 420,
    );
    expect(hit, isNotNull);
    expect(hit!.corr, greaterThanOrEqualTo(0.90));
    expect(hit.targetStartSec, inInclusiveRange(62, 70));
    expect(hit.targetEndSec, inInclusiveRange(150, 158));

    // Regression: ED located within 76s of EOF must never throw RangeError during refinement.
    final edRng1 = math.Random(303);
    final edRng2 = math.Random(404);
    final edTarget = List<int>.generate(1430, (_) => 20000 + edRng1.nextInt(26000));
    final edRef = List<int>.generate(1430, (_) => 20000 + edRng2.nextInt(26000));
    for (int k = 0; k < 76; k++) {
      final v = 22000 + ((k * 6131) % 24000) + ((k % 4 == 0) ? 13000 : 0);
      edTarget[1354 + k] = v;
      edRef[1350 + k] = (v * 1.12).round();
    }
    final edHit = Mp4IntroDetector.discoverSharedSegment(
      edTarget,
      edRef,
      searchStart: 1090,
      searchEnd: 1430,
    );
    expect(edHit, isNotNull);
    expect(edHit!.targetStartSec, inInclusiveRange(1350, 1358));
    expect(edHit.targetEndSec, lessThanOrEqualTo(1430));
  });

  test('Mp4IntroDetector jumps past 70MB mdat to tail moov via HTTP Range headers without HEAD', () async {
    Uint8List box(String type, List<int> payload) {
      final total = 8 + payload.length;
      final out = Uint8List(total);
      final bd = ByteData.sublistView(out);
      bd.setUint32(0, total);
      for (int i = 0; i < 4; i++) {
        out[4 + i] = type.codeUnitAt(i);
      }
      out.setRange(8, total, payload);
      return out;
    }

    final mdhdPayload = Uint8List(24);
    ByteData.sublistView(mdhdPayload).setUint32(12, 1000); // timescale = 1000
    final hdlrPayload = Uint8List(24);
    hdlrPayload.setRange(8, 12, 'vide'.codeUnits);
    final sttsPayload = Uint8List(16);
    final sttsBd = ByteData.sublistView(sttsPayload);
    sttsBd.setUint32(4, 1); // 1 entry
    sttsBd.setUint32(8, 160); // 160 samples
    sttsBd.setUint32(12, 1000); // 1s per sample
    final stszPayload = Uint8List(12 + 160 * 4);
    final stszBd = ByteData.sublistView(stszPayload);
    stszBd.setUint32(8, 160);
    for (int i = 0; i < 160; i++) {
      stszBd.setUint32(12 + i * 4, 12000 + i * 10);
    }

    final stbl = box('stbl', [...box('stts', sttsPayload), ...box('stsz', stszPayload)]);
    final minf = box('minf', stbl);
    final mdia = box('mdia', [...box('mdhd', mdhdPayload), ...box('hdlr', hdlrPayload), ...minf]);
    final moov = box('moov', box('trak', mdia));

    const ftypSize = 24;
    const mdatSize = 70000000;
    const moovOffset = ftypSize + mdatSize;
    final totalLen = moovOffset + moov.length;

    final headChunk = Uint8List(4096);
    headChunk.setRange(0, 8, [0, 0, 0, ftypSize, ...'ftyp'.codeUnits]);
    ByteData.sublistView(headChunk).setUint32(ftypSize, mdatSize);
    headChunk.setRange(ftypSize + 4, ftypSize + 8, 'mdat'.codeUnits);

    final requestedRanges = <String>[];
    final client = MockClient((req) async {
      expect(req.method, 'GET'); // Must NOT issue extra HEAD request
      final rangeHdr = req.headers['Range'] ?? '';
      requestedRanges.add(rangeHdr);
      final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(rangeHdr);
      final start = int.parse(m!.group(1)!);
      final end = math.min(int.parse(m.group(2)!), totalLen - 1);

      late Uint8List body;
      if (start == 0 && end < 4096) {
        body = Uint8List.sublistView(headChunk, start, end + 1);
      } else {
        expect(start, greaterThanOrEqualTo(moovOffset));
        body = Uint8List.sublistView(
          moov,
          start - moovOffset,
          end - moovOffset + 1,
        );
      }
      return http.Response.bytes(
        body,
        206,
        headers: {'content-range': 'bytes $start-$end/$totalLen'},
      );
    });

    final detector = Mp4IntroDetector(client: client);
    final bins = await detector.fetchVideo1sBins('https://cdn.example/video.mp4');
    expect(bins, isNotNull);
    expect(bins!.length, 160);
    expect(bins[0], 12000);
    expect(bins[66], 12660);
    expect(requestedRanges, [
      'bytes=0-4095',
      'bytes=$moovOffset-${moovOffset + 63}',
      'bytes=$moovOffset-${totalLen - 1}',
    ]);
  });

  test('WatchPartyVoiceService pairing helpers are deterministic and asymmetric', () {
    expect(WatchPartyVoiceService.buildCallDocId('aaa', 'zzz'), 'aaa__zzz');
    final aCaller = WatchPartyVoiceService.shouldBeCaller('userA', 'userB');
    final bCaller = WatchPartyVoiceService.shouldBeCaller('userB', 'userA');
    expect(aCaller, isTrue);
    expect(bCaller, isFalse);
  });

  test('WatchPartyVoiceService queues early offers and parses TURN servers safely', () {
    expect(
      WatchPartyVoiceService.classifyIncomingOffer(
        sessionId: 0,
        lastHandledSessionId: null,
        peerActive: true,
      ),
      'ignore',
    );
    expect(
      WatchPartyVoiceService.classifyIncomingOffer(
        sessionId: 100,
        lastHandledSessionId: null,
        peerActive: false,
      ),
      'queue',
    );
    expect(
      WatchPartyVoiceService.classifyIncomingOffer(
        sessionId: 100,
        lastHandledSessionId: 100,
        peerActive: true,
      ),
      'ignore',
    );
    expect(
      WatchPartyVoiceService.classifyIncomingOffer(
        sessionId: 105,
        lastHandledSessionId: 100,
        peerActive: true,
      ),
      'accept',
    );

    final servers = WatchPartyVoiceService.buildIceServers(
      turnUrl: 'turn:relay.example.com:3478, turns:relay.example.com:5349',
      turnUsername: 'demo',
      turnCredential: 'secret',
      remoteIceServers: [
        {
          'urls': ['turn:remote.example.com:3478'],
          'username': 'u1',
          'credential': 'p1',
        },
        {'urls': ''},
        'invalid',
      ],
    );
    expect(servers.length, 6); // 4 default STUN + env TURN + valid remote TURN
    expect(
      servers[4]['urls'],
      ['turn:relay.example.com:3478', 'turns:relay.example.com:5349'],
    );
    expect(servers[4]['username'], 'demo');
    expect(servers[5]['urls'], ['turn:remote.example.com:3478']);
  });

  test('WatchPartyVoiceService status labels reflect real WebRTC state', () {
    expect(
      WatchPartyVoiceService.formatVoiceStatus(
        isVoiceJoined: false,
        totalPeers: 1,
        otherPeers: 1,
        connectedPeers: 0,
        failedPeers: 0,
      ),
      'Open Voice (1 bergabung)',
    );
    expect(
      WatchPartyVoiceService.formatVoiceStatus(
        isVoiceJoined: true,
        totalPeers: 1,
        otherPeers: 0,
        connectedPeers: 0,
        failedPeers: 0,
      ),
      'Open Voice Aktif • Menunggu teman',
    );
    expect(
      WatchPartyVoiceService.formatVoiceStatus(
        isVoiceJoined: true,
        totalPeers: 2,
        otherPeers: 1,
        connectedPeers: 0,
        failedPeers: 0,
      ),
      'Menyambungkan suara...',
    );
    expect(
      WatchPartyVoiceService.formatVoiceStatus(
        isVoiceJoined: true,
        totalPeers: 2,
        otherPeers: 1,
        connectedPeers: 1,
        failedPeers: 0,
      ),
      'Voice Terhubung • 1/1 teman',
    );
    expect(
      WatchPartyVoiceService.formatVoiceStatus(
        isVoiceJoined: true,
        totalPeers: 2,
        otherPeers: 1,
        connectedPeers: 0,
        failedPeers: 1,
        compact: true,
      ),
      'Voice Gagal',
    );
  });

  testWidgets(
    'PlayerOverlayShell clears fullscreen icon in inline mode and exposes brightness, volume & Nobar chat in fullscreen',
    (tester) async {
      final originalPlatform = VideoPlayerPlatform.instance;
      VideoPlayerPlatform.instance = _TestVideoPlatform();

      double brightness = 0.72;
      double volume = 0.64;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('com.rennv.nimexxv2/platform_utils'),
        (call) async {
          if (call.method == 'getScreenBrightness') return brightness;
          if (call.method == 'setScreenBrightness') {
            brightness = (call.arguments['value'] as num).toDouble();
            return true;
          }
          if (call.method == 'getMediaVolume') return volume;
          if (call.method == 'setMediaVolume') {
            volume = (call.arguments['value'] as num).toDouble();
            return true;
          }
          return null;
        },
      );

      final vc = VideoPlayerController.networkUrl(
        Uri.parse('https://example.com/ep1.mp4'),
      );
      await tester.runAsync(() => vc.initialize());
      vc.value = vc.value.copyWith(position: const Duration(seconds: 25));

      final skipTimes = ValueNotifier<EpisodeSkipTimes?>(
        const EpisodeSkipTimes(
          malId: 52991,
          episodeNumber: 2,
          intro: SkipSegment(
            type: SkipSegmentType.intro,
            start: Duration(seconds: 66),
            end: Duration(seconds: 154),
          ),
        ),
      );
      final skipDismissed = ValueNotifier<bool>(false);
      final autoNext = ValueNotifier<int?>(null);

      try {
        // 0. Before intro starts (at 0:05) -> floating Skip Intro pill must NOT appear at 0:00!
        vc.value = vc.value.copyWith(position: const Duration(seconds: 5));
        await tester.pumpWidget(
          MaterialApp(
            theme: buildNimexxDarkTheme(),
            home: Scaffold(
              body: SizedBox(
                width: 360,
                height: 202,
                child: PlayerOverlayShell(
                  videoController: vc,
                  isFullScreen: false,
                  animeTitle: 'Black Clover Season 2',
                  animeEndpoint: 'blk-clver-s2-sub-indo',
                  episodeId: 'al-154261-10',
                  episodeTitle: 'Episode 10',
                  skipTimesListenable: skipTimes,
                  skipDismissedListenable: skipDismissed,
                  autoNextCountdownListenable: autoNext,
                  danmakuEnabled: false,
                  onCancelAutoNext: () {},
                  onDismissSkipPill: () => skipDismissed.value = true,
                  onSkipSegment: (_, __) async {},
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.textContaining('Lewati Intro'), findsNothing);

        // Even with null intro timestamps, floating Skip Intro must never falsely pop up at 0:00
        skipTimes.value = const EpisodeSkipTimes(
          malId: 61967,
          episodeNumber: 10,
          learnedIntroDurationSec: 88,
        );
        await tester.pump();
        expect(find.textContaining('Lewati Intro'), findsNothing);

        // 1. Once exact intro starts (at 72s) -> Skip Intro pill appears cleanly above Chewie's 72px bar
        skipTimes.value = const EpisodeSkipTimes(
          malId: 61967,
          episodeNumber: 10,
          intro: SkipSegment(
            type: SkipSegmentType.intro,
            start: Duration(seconds: 66),
            end: Duration(seconds: 154),
          ),
        );
        vc.value = vc.value.copyWith(position: const Duration(seconds: 72));
        await tester.pump();

        expect(find.text('Lewati Intro • 02:34'), findsOneWidget);
        final pillBox = tester.getRect(find.text('Lewati Intro • 02:34'));
        // Player bottom edge is at y = 202. Chewie bar top edge is 202 - 72 = 130.
        // Skip pill bottom must be strictly <= 125 (above Chewie's fullscreen icon).
        expect(pillBox.bottom, lessThanOrEqualTo(125.0));

        // 1b. Verify tapping Skip Intro invokes onSkipSegment cleanly (never skipped without tap)
        bool skippedTapped = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildNimexxDarkTheme(),
            home: Scaffold(
              body: SizedBox(
                width: 360,
                height: 202,
                child: PlayerOverlayShell(
                  videoController: vc,
                  isFullScreen: false,
                  animeTitle: 'Black Clover Season 2',
                  animeEndpoint: 'blk-clver-s2-sub-indo',
                  episodeId: 'al-154261-10',
                  episodeTitle: 'Episode 10',
                  skipTimesListenable: skipTimes,
                  skipDismissedListenable: skipDismissed,
                  autoNextCountdownListenable: autoNext,
                  danmakuEnabled: false,
                  onCancelAutoNext: () {},
                  onDismissSkipPill: () => skipDismissed.value = true,
                  onSkipSegment: (_, __) async => skippedTapped = true,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Lewati Intro • 02:34'), findsOneWidget);
        expect(find.text('Auto'), findsNothing);
        await tester.tap(find.text('Lewati Intro • 02:34'));
        await tester.pump();
        expect(skippedTapped, isTrue);

        // 2. Fullscreen mode: brightness, volume, and toggleable Watch Party Chat drawer render cleanly
        await tester.binding.setSurfaceSize(const Size(840, 390));
        await tester.pumpWidget(
          MaterialApp(
            theme: buildNimexxDarkTheme(),
            home: Scaffold(
              body: PlayerOverlayShell(
                videoController: vc,
                isFullScreen: true,
                animeTitle: 'Black Clover Season 2',
                animeEndpoint: 'blk-clver-s2-sub-indo',
                episodeId: 'al-154261-10',
                episodeTitle: 'Episode 10',
                skipTimesListenable: skipTimes,
                skipDismissedListenable: skipDismissed,
                autoNextCountdownListenable: autoNext,
                danmakuEnabled: false,
                onCancelAutoNext: () {},
                onDismissSkipPill: () => skipDismissed.value = true,
                onSkipSegment: (_, __) async {},
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('72%'), findsOneWidget);
        expect(find.text('64%'), findsOneWidget);
        expect(find.text('Nobar'), findsOneWidget);

        // Tap Brightness pill -> shows vertical Brightness slider panel
        await tester.tap(find.text('72%'));
        await tester.pump();
        expect(find.byType(Slider), findsOneWidget);
        expect(find.text('Auto'), findsOneWidget);

        // Tap Volume pill -> switches to Volume slider panel
        await tester.tap(find.text('64%'));
        await tester.pump();
        expect(find.byType(Slider), findsOneWidget);
        expect(find.text('Bisu'), findsOneWidget);

        // Tap Nobar -> shows Watch Party drawer, tap close -> hides drawer
        await tester.tap(find.text('Nobar'));
        await tester.pump();
        expect(find.text('Buat Room Nobar'), findsOneWidget);

        await tester.tap(find.byTooltip('Sembunyikan Chat Nobar'));
        await tester.pump();
        expect(find.text('Buat Room Nobar'), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
        await tester.binding.setSurfaceSize(null);
        await tester.runAsync(() => vc.dispose());
        skipTimes.dispose();
        skipDismissed.dispose();
        autoNext.dispose();
        VideoPlayerPlatform.instance = originalPlatform;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('com.rennv.nimexxv2/platform_utils'),
          null,
        );
      }
    },
  );

  testWidgets(
    'NimexxPlayerOptionsSheet & WatchPartyFullscreenDrawer never overflow on short 360px landscape keyboard viewports',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(840, 360));
      try {
        // 1. Options sheet with 6 items in 360px landscape height
        final sampleOptions = [
          for (final title in const [
            'Kecepatan Putar',
            'Kualitas Video',
            'Putar di TV / PC / Device Lain',
            'Mode Layar Mengambang (PiP)',
            'Lewati Intro (+88 dtk)',
            'Auto-Skip Intro: Nonaktif',
          ])
            OptionItem(onTap: (_) {}, iconData: Icons.tune, title: title),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: buildNimexxDarkTheme(),
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: NimexxPlayerOptionsSheet(options: sampleOptions),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('Batal'), findsOneWidget);

        // 2. Fullscreen Watch Party Drawer with active room & simulated 220px keyboard
        await tester.pumpWidget(
          MaterialApp(
            theme: buildNimexxDarkTheme(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(840, 360),
                viewInsets: EdgeInsets.only(bottom: 220),
              ),
              child: Scaffold(
                resizeToAvoidBottomInset: false,
                body: Align(
                  alignment: Alignment.centerRight,
                  child: WatchPartyFullscreenDrawer(
                    animeTitle: 'Black Clover Season 2',
                    animeEndpoint: 'black-clover-s2',
                    episodeId: '10',
                    episodeTitle: 'Episode 10',
                    testRoomOverride: const WatchPartyRoomState(
                      roomId: 'DM7MUL',
                      hostUid: 'u1',
                      hostName: 'M. Reno Hidayat',
                      animeTitle: 'Black Clover Season 2',
                      animeEndpoint: 'black-clover-s2',
                      episodeId: '10',
                      episodeTitle: 'Episode 10',
                      isPlaying: true,
                      positionSec: 497,
                      participants: ['u1'],
                    ),
                    onClose: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('Nobar • DM7MUL'), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
      } finally {
        await tester.binding.setSurfaceSize(null);
      }
    },
  );
}
