import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nimexx/helper/offline_video_factory.dart';
import 'package:nimexx/model/episode_detail.dart';
import 'package:nimexx/widgets/episode/modern_video_player.dart';
import 'package:video_player/video_player.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _RecordingVideoPlatform extends VideoPlayerPlatform {
  final List<VideoCreationOptions> createdOptions = [];
  final List<VideoViewOptions> builtViewOptions = [];
  final Map<int, StreamController<VideoEvent>> _events = {};
  int _nextId = 1;

  /// First [zeroSizeCount] players initialize with [Size.zero] (black screen).
  int zeroSizeCount;

  _RecordingVideoPlatform({
    this.zeroSizeCount = 0,
  });

  void emitError(int playerId, PlatformException error) {
    final ctrl = _events[playerId];
    if (ctrl != null && !ctrl.isClosed) {
      ctrl.addError(error);
    }
  }

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = _nextId++;
    createdOptions.add(options);
    _events[id] = StreamController<VideoEvent>.broadcast();
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    final ctrl = _events[playerId] ??= StreamController<VideoEvent>.broadcast();
    scheduleMicrotask(() {
      if (ctrl.isClosed) return;
      final bool isZero = playerId <= zeroSizeCount;
      ctrl.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(minutes: 24),
          size: isZero ? Size.zero : const Size(1280, 720),
        ),
      );
    });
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
      const Duration(seconds: 5);
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) {
    builtViewOptions.add(options);
    return const ColoredBox(color: Colors.black);
  }

  @override
  Future<void> dispose(int playerId) async {
    unawaited(_events.remove(playerId)?.close());
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ModernVideoPlayer black-screen helpers', () {
    test('isHlsStream detects explicit hls type and .m3u8 URLs regardless of label', () {
      const explicitHls = StreamLink(
        driver: 'hls-cdn',
        link: 'https://cdn.example.com/stream/playlist',
        index: 0,
        quality: '720p',
        type: 'hls',
        isDirect: true,
      );
      const mislabeledHls = StreamLink(
        driver: 'backup',
        link: 'https://cdn.example.com/video/master.M3U8?token=abc',
        index: 1,
        quality: '720p',
        type: 'mp4',
        isDirect: true,
      );
      const mp4Stream = StreamLink(
        driver: 'direct',
        link: 'https://cdn.example.com/video/ep1.mp4',
        index: 2,
        quality: '720p',
        type: 'mp4',
        isDirect: true,
      );
      const pixeldrain = StreamLink(
        driver: 'pixeldrain',
        link: 'https://pixeldrain.com/u/abc123',
        index: 3,
        quality: '720p',
        type: 'pixeldrain',
        isDirect: false,
      );

      expect(
        ModernVideoPlayer.isHlsStream(explicitHls, explicitHls.playableUrl),
        isTrue,
      );
      expect(
        ModernVideoPlayer.isHlsStream(mislabeledHls, mislabeledHls.playableUrl),
        isTrue,
      );
      expect(
        ModernVideoPlayer.isHlsStream(mp4Stream, mp4Stream.playableUrl),
        isFalse,
      );
      expect(
        ModernVideoPlayer.isHlsStream(pixeldrain, pixeldrain.playableUrl),
        isFalse,
      );
    });

    test('hasValidVideoTrack rejects uninitialized, error, and zero-dimension frames', () {
      const uninit = VideoPlayerValue.uninitialized();
      const errored = VideoPlayerValue(
        duration: Duration(minutes: 2),
        size: Size(1280, 720),
        isInitialized: true,
        errorDescription: 'decoder failed',
      );
      const zeroSize = VideoPlayerValue(
        duration: Duration(minutes: 2),
        size: Size.zero,
        isInitialized: true,
      );
      const zeroWidth = VideoPlayerValue(
        duration: Duration(minutes: 2),
        size: Size(0, 720),
        isInitialized: true,
      );
      const zeroHeight = VideoPlayerValue(
        duration: Duration(minutes: 2),
        size: Size(1280, 0),
        isInitialized: true,
      );
      const valid = VideoPlayerValue(
        duration: Duration(minutes: 2),
        size: Size(1280, 720),
        isInitialized: true,
      );

      expect(ModernVideoPlayer.hasValidVideoTrack(uninit), isFalse);
      expect(ModernVideoPlayer.hasValidVideoTrack(errored), isFalse);
      expect(ModernVideoPlayer.hasValidVideoTrack(zeroSize), isFalse);
      expect(ModernVideoPlayer.hasValidVideoTrack(zeroWidth), isFalse);
      expect(ModernVideoPlayer.hasValidVideoTrack(zeroHeight), isFalse);
      expect(ModernVideoPlayer.hasValidVideoTrack(valid), isTrue);
    });

    test('resolvePreferredViewType selects platformView when compat or forced', () {
      expect(
        ModernVideoPlayer.resolvePreferredViewType(
          compatMode: false,
          forcedPlatformView: false,
        ),
        VideoViewType.textureView,
      );
      expect(
        ModernVideoPlayer.resolvePreferredViewType(
          compatMode: true,
          forcedPlatformView: false,
        ),
        VideoViewType.platformView,
      );
      expect(
        ModernVideoPlayer.resolvePreferredViewType(
          compatMode: false,
          forcedPlatformView: true,
        ),
        VideoViewType.platformView,
      );
      expect(
        ModernVideoPlayer.resolvePreferredViewType(
          compatMode: true,
          forcedPlatformView: true,
        ),
        VideoViewType.platformView,
      );
    });

    test('compatRenderMode persists in Hive api_cache box and fails safe when closed', () async {
      await Hive.close();
      expect(ModernVideoPlayer.isCompatRenderEnabled(), isFalse);
      await ModernVideoPlayer.setCompatRenderEnabled(true);
      expect(ModernVideoPlayer.isCompatRenderEnabled(), isFalse);

      final tmpDir = await Directory.systemTemp.createTemp('nimexx_video_test_');
      try {
        Hive.init(tmpDir.path);
        await Hive.openBox('api_cache');

        expect(ModernVideoPlayer.isCompatRenderEnabled(), isFalse);
        await ModernVideoPlayer.setCompatRenderEnabled(true);
        expect(ModernVideoPlayer.isCompatRenderEnabled(), isTrue);
        expect(
          Hive.box('api_cache').get(ModernVideoPlayer.compatRenderPrefKey),
          isTrue,
        );

        await ModernVideoPlayer.setCompatRenderEnabled(false);
        expect(ModernVideoPlayer.isCompatRenderEnabled(), isFalse);
      } finally {
        await Hive.close();
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      }
    });

    test('createFileVideoController forwards requested VideoViewType', () async {
      final defaultCtrl = createFileVideoController(
        Uri.file('/tmp/sample.mp4'),
      );
      final platformCtrl = createFileVideoController(
        Uri.file('/tmp/sample.mp4'),
        viewType: VideoViewType.platformView,
      );

      expect(defaultCtrl.viewType, VideoViewType.textureView);
      expect(platformCtrl.viewType, VideoViewType.platformView);
      await defaultCtrl.dispose();
      await platformCtrl.dispose();
    });
  });

  group('ModernVideoPlayer platformView fallback integration', () {
    late VideoPlayerPlatform originalPlatform;

    setUp(() async {
      originalPlatform = VideoPlayerPlatform.instance;
      await Hive.openBox('api_cache', bytes: Uint8List(0));
    });

    tearDown(() async {
      VideoPlayerPlatform.instance = originalPlatform;
      if (Hive.isBoxOpen('api_cache')) {
        await Hive.box('api_cache').close();
      }
    });

    EpisodeDetail buildEpisode(StreamLink stream) {
      return EpisodeDetail(
        title: 'Episode 1',
        baseUrl: 'https://cdn.example.com',
        id: 'ep-test',
        mirror360p: const [],
        mirror480p: const [],
        mirror720p: [stream],
      );
    }

    testWidgets('mislabeled .m3u8 stream bypasses proxy and sets HLS formatHint', (tester) async {
      final platform = _RecordingVideoPlatform();
      VideoPlayerPlatform.instance = platform;
      const mislabeledHls = StreamLink(
        driver: 'cdn',
        link: 'https://cdn.example.com/hls/master.m3u8',
        index: 0,
        quality: '720p',
        type: 'mp4',
        isDirect: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ModernVideoPlayer(
              episode: buildEpisode(mislabeledHls),
              episodeId: 'ep-hls-1',
              episodeTitle: 'Episode 1',
              animeTitle: 'Test Anime',
              thumbUrl: '',
              animeEndpoint: 'test-anime',
              selectedStream: mislabeledHls,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(platform.createdOptions, isNotEmpty);
      expect(platform.createdOptions.first.dataSource.formatHint, VideoFormat.hls);
      expect(
        platform.createdOptions.first.dataSource.uri,
        'https://cdn.example.com/hls/master.m3u8',
      );
      expect(platform.createdOptions.first.viewType, VideoViewType.textureView);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('compatRenderMode starts playback directly on platformView', (tester) async {
      await ModernVideoPlayer.setCompatRenderEnabled(true);
      final platform = _RecordingVideoPlatform();
      VideoPlayerPlatform.instance = platform;
      const hls = StreamLink(
        driver: 'cdn',
        link: 'https://cdn.example.com/hls/stream.m3u8',
        index: 0,
        quality: '720p',
        type: 'hls',
        isDirect: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ModernVideoPlayer(
              episode: buildEpisode(hls),
              episodeId: 'ep-compat-1',
              episodeTitle: 'Episode 1',
              animeTitle: 'Test Anime',
              thumbUrl: '',
              animeEndpoint: 'test-anime',
              selectedStream: hls,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(platform.createdOptions, isNotEmpty);
      expect(platform.createdOptions.first.viewType, VideoViewType.platformView);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('zero-size video track retries same stream with platformView', (tester) async {
      final platform = _RecordingVideoPlatform(zeroSizeCount: 1);
      VideoPlayerPlatform.instance = platform;
      const hls = StreamLink(
        driver: 'cdn',
        link: 'https://cdn.example.com/hls/black.m3u8',
        index: 0,
        quality: '720p',
        type: 'hls',
        isDirect: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ModernVideoPlayer(
              episode: buildEpisode(hls),
              episodeId: 'ep-zero-1',
              episodeTitle: 'Episode 1',
              animeTitle: 'Test Anime',
              thumbUrl: '',
              animeEndpoint: 'test-anime',
              selectedStream: hls,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(platform.createdOptions.length, 1);
      expect(platform.createdOptions.first.viewType, VideoViewType.textureView);

      // Advance past the 4s zero-size watchdog window using real elapsed wait
      // because the watchdog uses DateTime.now() alongside Timer.periodic.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 4200));
      });
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(platform.createdOptions.length, greaterThanOrEqualTo(2));
      expect(platform.createdOptions[1].viewType, VideoViewType.platformView);
      expect(
        platform.createdOptions[1].dataSource.uri,
        'https://cdn.example.com/hls/black.m3u8',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('playback error retries same stream with platformView', (tester) async {
      final platform = _RecordingVideoPlatform();
      VideoPlayerPlatform.instance = platform;
      const hls = StreamLink(
        driver: 'cdn',
        link: 'https://cdn.example.com/hls/err.m3u8',
        index: 0,
        quality: '720p',
        type: 'hls',
        isDirect: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ModernVideoPlayer(
              episode: buildEpisode(hls),
              episodeId: 'ep-err-1',
              episodeTitle: 'Episode 1',
              animeTitle: 'Test Anime',
              thumbUrl: '',
              animeEndpoint: 'test-anime',
              selectedStream: hls,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(platform.createdOptions.length, 1);
      expect(platform.createdOptions.first.viewType, VideoViewType.textureView);

      platform.emitError(
        1,
        PlatformException(code: 'MEDIA_ERR_DECODE', message: 'decode failed'),
      );
      for (int i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(platform.createdOptions.length, greaterThanOrEqualTo(2));
      expect(platform.createdOptions.first.viewType, VideoViewType.textureView);
      expect(platform.createdOptions[1].viewType, VideoViewType.platformView);
      expect(
        platform.createdOptions[1].dataSource.uri,
        'https://cdn.example.com/hls/err.m3u8',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
