// widgets/episode/modern_video_player.dart
import 'dart:async';
import 'package:chewie/chewie.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:video_player/video_player.dart';
import '../../helper/offline_video_factory.dart';
import '../../model/episode_detail.dart';
import '../../service/active_player_service.dart';
import '../../service/anime_service.dart';
import '../../service/cast_relay_service.dart';
import '../../service/device_platform_service.dart';
import '../../service/history_service.dart';
import '../../service/intro_skip_service.dart';
import '../../service/local_video_proxy.dart';
import '../../service/scene_bookmark_service.dart';
import '../../service/telemetry_service.dart';
import '../common/nimexx_anime_image.dart';
import 'cast_control_sheet.dart';
import 'player_overlay_shell.dart';

class ModernVideoPlayer extends StatefulWidget {
  final EpisodeDetail episode;
  final String episodeId;
  final String episodeTitle;
  final String animeTitle;
  final String thumbUrl;
  final String animeEndpoint;
  final StreamLink? selectedStream;
  final int selectionNonce;
  final ValueChanged<StreamLink>? onActiveStreamChanged;
  final VoidCallback? onMinimizeRequested;
  final bool hasNextEpisode;
  final VoidCallback? onNextEpisodeRequested;
  final VoidCallback? onPreloadNextEpisode;
  final VoidCallback? onBookmarkAdded;
  final Widget Function(BuildContext context, Duration position)? danmakuLayerBuilder;

  static const String compatRenderPrefKey = 'pref_video_compat_render_v1';

  static bool isCompatRenderEnabled() {
    if (!Hive.isBoxOpen('api_cache')) return false;
    return Hive.box('api_cache').get(compatRenderPrefKey) == true;
  }

  static Future<void> setCompatRenderEnabled(bool enabled) async {
    if (!Hive.isBoxOpen('api_cache')) return;
    await Hive.box('api_cache').put(compatRenderPrefKey, enabled);
  }

  @visibleForTesting
  static bool isHlsStream(StreamLink stream, String mediaUrl) =>
      stream.type.toLowerCase() == 'hls' ||
      mediaUrl.toLowerCase().contains('.m3u8');

  @visibleForTesting
  static bool hasValidVideoTrack(VideoPlayerValue value) =>
      value.isInitialized &&
      !value.hasError &&
      value.size.width > 0 &&
      value.size.height > 0;

  @visibleForTesting
  static VideoViewType resolvePreferredViewType({
    required bool compatMode,
    required bool forcedPlatformView,
  }) =>
      (compatMode || forcedPlatformView)
          ? VideoViewType.platformView
          : VideoViewType.textureView;

  const ModernVideoPlayer({
    super.key,
    required this.episode,
    required this.episodeId,
    required this.episodeTitle,
    required this.animeTitle,
    required this.thumbUrl,
    required this.animeEndpoint,
    this.selectedStream,
    this.selectionNonce = 0,
    this.onActiveStreamChanged,
    this.onMinimizeRequested,
    this.hasNextEpisode = false,
    this.onNextEpisodeRequested,
    this.onPreloadNextEpisode,
    this.onBookmarkAdded,
    this.danmakuLayerBuilder,
  });

  @override
  State<ModernVideoPlayer> createState() => _ModernVideoPlayerState();
}

class _ModernVideoPlayerState extends State<ModernVideoPlayer> {
  static const Color primaryOrange = Color(0xFFE54B3C);
  static const Color surfaceColor = Color(0xFF131620);
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  final HistoryService _historyService = HistoryService();

  VideoPlayerController? _videoController;
  VideoPlayerController? _pendingController;
  ChewieController? _chewieController;
  int _initToken = 0;
  int _playerViewId = 0;

  bool _isInitializing = true;
  String? _errorMessage;
  String? _statusNotice;
  StreamLink? _activeStream;
  String _qualityMode = 'auto';

  final Set<String> _failedUrls = {};
  final Set<String> _triedPlatformViewUrls = {};
  final Map<String, List<StreamLink>> _onDemandStreams = {};
  int _autoDowngradeCount = 0;
  VideoViewType _activeViewType = VideoViewType.textureView;
  DateTime? _videoStartedAt;
  bool _compatRenderMode = ModernVideoPlayer.isCompatRenderEnabled();

  DateTime? _bufferingStartedAt;
  final List<DateTime> _recentBufferEvents = [];
  bool _wasBuffering = false;
  Duration _lastKnownPosition = Duration.zero;
  Duration _lastKnownDuration = Duration.zero;
  DateTime _lastLocalSaveWall = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastCloudSyncWall = DateTime.fromMillisecondsSinceEpoch(0);
  Duration? _resumedFrom;

  Timer? _stallCheckTimer;
  Timer? _noticeTimer;
  Timer? _autoNextTimer;
  bool _isDisposed = false;

  // Player UX, Auto-Intro Detection & Auto-Next (#11 / #14 / #15)
  bool _preloadedNext = false;
  bool _autoNextCancelled = false;
  int _skipLookupNonce = 0;
  bool _danmakuEnabled = SceneBookmarkService.instance.isDanmakuEnabled;

  final ValueNotifier<EpisodeSkipTimes?> _skipTimesNotifier =
      ValueNotifier<EpisodeSkipTimes?>(null);
  final ValueNotifier<bool> _skipDismissedNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<int?> _autoNextCountdownNotifier =
      ValueNotifier<int?>(null);

  @override
  void initState() {
    super.initState();
    unawaited(_loadSkipTimes());
    if (ActivePlayerService.instance.canAdopt(widget.episodeId)) {
      _adoptGlobalController();
    } else if (widget.selectedStream != null) {
      _handleManualStreamSelection(widget.selectedStream!);
    } else {
      _bootInitialPlayback();
    }
  }

  void _adoptGlobalController() {
    final global = ActivePlayerService.instance;
    final vc = global.controller;
    if (vc == null || !vc.value.isInitialized) {
      _bootInitialPlayback();
      return;
    }

    _qualityMode = global.qualityMode;
    _activeStream = global.activeStream ?? widget.selectedStream;
    _videoController = vc;
    _pendingController = null;
    _activeViewType = vc.viewType;
    _videoStartedAt = DateTime.now();
    _chewieController = _createChewieController(
      vc,
      autoPlay: vc.value.isPlaying,
    );
    _playerViewId++;
    _isInitializing = false;
    _errorMessage = null;
    _lastKnownPosition = vc.value.position;
    _lastKnownDuration = vc.value.duration;

    global.attachToPage(
      episode: widget.episode,
      episodeTitle: widget.episodeTitle,
      animeTitle: widget.animeTitle,
      thumbUrl: widget.thumbUrl,
      animeEndpoint: widget.animeEndpoint,
    );

    vc.removeListener(_onVideoTick);
    vc.addListener(_onVideoTick);
    _startStallWatchdog(_initToken);

    if (_activeStream != null) {
      final adopted = _activeStream!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onActiveStreamChanged?.call(adopted);
      });
    }
  }

  CastMediaPayload _buildCastPayload(StreamLink stream) {
    return CastMediaPayload(
      episodeId: widget.episodeId,
      episodeTitle: widget.episodeTitle,
      animeTitle: widget.animeTitle,
      thumbUrl: widget.thumbUrl,
      streamUrl: stream.playableUrl,
      streamType: stream.type,
      quality: stream.quality.isNotEmpty ? stream.quality : _qualityMode,
      initialPositionSec: _lastKnownPosition.inSeconds,
    );
  }

  void _openCastSheet() {
    StreamLink? candidate = _activeStream;
    if (candidate == null || !candidate.isNativelyPlayable) {
      final list = widget.episode.orderedPlayableStreams();
      if (list.isNotEmpty) candidate = list.first;
    }
    if (candidate == null) {
      _showTransientNotice('Stream video belum siap untuk dibagikan.');
      return;
    }
    unawaited(
      showCastControlSheet(
        context,
        media: _buildCastPayload(candidate),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant ModernVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.episodeId != oldWidget.episodeId) {
      _autoNextTimer?.cancel();
      _autoNextTimer = null;
      _failedUrls.clear();
      _triedPlatformViewUrls.clear();
      _onDemandStreams.clear();
      _autoDowngradeCount = 0;
      _videoStartedAt = null;
      _lastKnownPosition = Duration.zero;
      _lastKnownDuration = Duration.zero;
      _resumedFrom = null;
      _preloadedNext = false;
      _autoNextCancelled = false;
      _skipTimesNotifier.value = null;
      _skipDismissedNotifier.value = false;
      _autoNextCountdownNotifier.value = null;
      unawaited(_loadSkipTimes());
      if (ActivePlayerService.instance.canAdopt(widget.episodeId)) {
        _adoptGlobalController();
      } else if (widget.selectedStream != null) {
        _handleManualStreamSelection(widget.selectedStream!);
      } else {
        _bootInitialPlayback();
      }
      return;
    }

    if (widget.selectedStream != null &&
        widget.selectionNonce != oldWidget.selectionNonce) {
      _handleManualStreamSelection(widget.selectedStream!);
    }
  }

  Future<void> _bootInitialPlayback({bool forceRefresh = false}) async {
    final token = ++_initToken;
    _qualityMode = _historyService.getPreferredQuality();

    if (mounted) {
      setState(() {
        _isInitializing = true;
        _errorMessage = null;
      });
    }

    final results = await Future.wait<dynamic>([
      _historyService.getSavedPlaybackPosition(widget.episodeId),
      _detectQualityOrder(_qualityMode),
    ]);

    if (_isDisposed || !mounted || token != _initToken) return;

    final PlaybackProgress? saved = results[0] as PlaybackProgress?;
    final List<String> qualityOrder = results[1] as List<String>;
    final Duration? resumeAt = (saved != null && saved.isResumable)
        ? Duration(milliseconds: saved.positionMs)
        : null;

    if (resumeAt != null) {
      _lastKnownPosition = resumeAt;
    }

    var candidates = widget.episode
        .orderedPlayableStreams(qualityOrder: qualityOrder)
        .where((s) => !_failedUrls.contains(s.playableUrl))
        .toList();

    if (candidates.isEmpty || forceRefresh) {
      final refreshed = await _refreshFullEpisodeStreams(
        forceRefresh: forceRefresh,
      );
      if (_isDisposed || !mounted || token != _initToken) return;
      if (refreshed != null) {
        candidates = refreshed
            .orderedPlayableStreams(qualityOrder: qualityOrder)
            .where((s) => !_failedUrls.contains(s.playableUrl))
            .toList();
      }
    }

    if (candidates.isNotEmpty) {
      await _startNativeStream(
        candidates.first,
        seekTo: resumeAt,
        markResumed: resumeAt != null,
        token: token,
      );
    } else {
      await _disposeControllers();
      if (_isDisposed || !mounted || token != _initToken) return;
      setState(() {
        _isInitializing = false;
        _errorMessage =
            'Stream video native belum tersedia untuk episode ini.';
      });
    }
  }

  Future<List<String>> _detectQualityOrder(String mode) async {
    switch (mode) {
      case '360p':
        return const ['360p', '480p', '720p', '1080p'];
      case '480p':
        return const ['480p', '360p', '720p', '1080p'];
      case '720p':
        return const ['720p', '480p', '360p', '1080p'];
      case '1080p':
        return const ['1080p', '720p', '480p', '360p'];
      case 'auto':
      default:
        try {
          final conn = await Connectivity()
              .checkConnectivity()
              .timeout(const Duration(milliseconds: 500));
          if (conn == ConnectivityResult.mobile ||
              conn == ConnectivityResult.bluetooth) {
            return SceneBookmarkService.instance.isDataSaverEnabled
                ? const ['360p', '480p', '720p', '1080p']
                : const ['480p', '360p', '720p', '1080p'];
          }
          if (conn == ConnectivityResult.wifi ||
              conn == ConnectivityResult.ethernet ||
              conn == ConnectivityResult.vpn) {
            return const ['720p', '1080p', '480p', '360p'];
          }
        } catch (_) {}
        return const ['480p', '360p', '720p', '1080p'];
    }
  }

  Future<void> _handleManualStreamSelection(StreamLink link) async {
    final token = ++_initToken;
    _failedUrls.remove(link.playableUrl);

    StreamLink? chosen = link.isNativelyPlayable ? link : null;
    final String requestedQ = link.quality.toLowerCase().trim();

    if (chosen == null && requestedQ.isNotEmpty) {
      if (mounted) {
        setState(() {
          _isInitializing = true;
          _errorMessage = null;
        });
      }
      final resolved = await _resolveStreamsForQuality(requestedQ);
      if (_isDisposed || !mounted || token != _initToken) return;
      chosen = resolved.cast<StreamLink?>().firstWhere(
            (s) =>
                s != null &&
                s.isNativelyPlayable &&
                !_failedUrls.contains(s.playableUrl),
            orElse: () => null,
          );
    }

    if (chosen == null) {
      if (mounted) {
        setState(() => _isInitializing = false);
        _showTransientNotice(
          'Resolusi ini belum tersedia di server native.',
          seconds: 4,
        );
      }
      return;
    }

    final actualQ =
        chosen.quality.isNotEmpty ? chosen.quality.toLowerCase() : requestedQ;
    if (actualQ.isNotEmpty) {
      _qualityMode = actualQ;
      _historyService.setPreferredQuality(actualQ);
    }
    if (requestedQ.isNotEmpty && actualQ.isNotEmpty && actualQ != requestedQ) {
      _showTransientNotice(
        '${requestedQ.toUpperCase()} tidak tersedia di sumber — memutar ${actualQ.toUpperCase()}',
        seconds: 4,
      );
    }

    final Duration? keepPos =
        _lastKnownPosition > const Duration(seconds: 3)
            ? _lastKnownPosition
            : null;

    await _startNativeStream(
      chosen,
      seekTo: keepPos,
      markResumed: false,
      token: token,
    );
  }

  bool _canFallbackToPlatformView(String mediaUrl) =>
      !kIsWeb &&
      _activeViewType == VideoViewType.textureView &&
      !_triedPlatformViewUrls.contains(mediaUrl);

  String _compatViewLabel() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      return 'AVPlayerLayer';
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'SurfaceView';
    }
    return 'PlatformView';
  }

  Future<void> _retryWithPlatformView(
    StreamLink stream,
    Duration? seekTo, {
    required String reason,
  }) async {
    _triedPlatformViewUrls.add(stream.playableUrl);
    TelemetryService.recordPlayerQoE(
      event: 'video_fallback_platform_view',
      episodeId: widget.episodeId,
      quality: stream.quality,
      driver: stream.driver,
      detail: reason,
    );
    _showTransientNotice('Mencoba mode render kompatibel...', seconds: 3);
    await _startNativeStream(
      stream,
      seekTo: (seekTo != null && seekTo > Duration.zero) ? seekTo : null,
      forcePlatformView: true,
      token: ++_initToken,
    );
  }

  Future<void> _toggleCompatRenderMode() async {
    final bool next = !_compatRenderMode;
    await ModernVideoPlayer.setCompatRenderEnabled(next);
    if (_isDisposed || !mounted) return;
    setState(() {
      _compatRenderMode = next;
    });
    _showTransientNotice(
      next
          ? 'Mode Render Kompatibel aktif (${_compatViewLabel()})'
          : 'Mode Render Otomatis aktif',
      seconds: 3,
    );
    final current = _activeStream;
    if (current != null) {
      _triedPlatformViewUrls.clear();
      await _startNativeStream(
        current,
        seekTo: _lastKnownPosition > Duration.zero ? _lastKnownPosition : null,
        token: ++_initToken,
      );
    }
  }

  Future<void> _startNativeStream(
    StreamLink stream, {
    Duration? seekTo,
    bool markResumed = false,
    bool forcePlatformView = false,
    int? token,
  }) async {
    final int runToken = token ?? ++_initToken;
    final Stopwatch startupTimer = Stopwatch()..start();

    _stallCheckTimer?.cancel();
    _bufferingStartedAt = null;
    _recentBufferEvents.clear();
    _wasBuffering = false;

    if (mounted) {
      setState(() {
        _isInitializing = true;
        _errorMessage = null;
        _activeStream = stream;
      });
    }
    widget.onActiveStreamChanged?.call(stream);

    await _disposeControllers(forceStopGlobal: true);
    if (_isDisposed || !mounted || runToken != _initToken) return;

    final String mediaUrl = stream.playableUrl;
    final rawUri = Uri.tryParse(mediaUrl);
    if (rawUri == null ||
        !(rawUri.scheme == 'http' ||
            rawUri.scheme == 'https' ||
            rawUri.scheme == 'file')) {
      _failedUrls.add(mediaUrl);
      await _failoverFrom(
        stream,
        seekTo,
        runToken,
        reason: 'URL stream tidak valid',
      );
      return;
    }

    final VideoViewType targetViewType =
        ModernVideoPlayer.resolvePreferredViewType(
      compatMode: _compatRenderMode,
      forcedPlatformView:
          forcePlatformView || _triedPlatformViewUrls.contains(mediaUrl),
    );
    final bool isHls = ModernVideoPlayer.isHlsStream(stream, mediaUrl);

    late final VideoPlayerController controller;
    bool viaProxy = false;
    if (rawUri.scheme == 'file') {
      controller = createFileVideoController(
        rawUri,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        viewType: targetViewType,
      );
    } else {
      Uri playUri = rawUri;
      if (!isHls) {
        final proxied = await LocalVideoProxy.instance.prepareStreamUrl(
          mediaUrl,
          headers: const {'User-Agent': _userAgent},
        );
        if (_isDisposed || !mounted || runToken != _initToken) return;
        if (proxied != null) {
          playUri = proxied;
          viaProxy = true;
        }
      }

      controller = VideoPlayerController.networkUrl(
        playUri,
        formatHint: isHls ? VideoFormat.hls : null,
        httpHeaders: viaProxy ? const {} : const {'User-Agent': _userAgent},
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        viewType: targetViewType,
      );
    }
    _activeViewType = targetViewType;
    _videoStartedAt = DateTime.now();
    _pendingController = controller;

    try {
      await controller.initialize().timeout(const Duration(seconds: 25));
    } catch (e) {
      if (identical(_pendingController, controller)) {
        _pendingController = null;
      }
      await _safeDisposeVideo(controller);
      if (_isDisposed || !mounted || runToken != _initToken) return;
      if (e is! TimeoutException && _canFallbackToPlatformView(mediaUrl)) {
        await _retryWithPlatformView(
          stream,
          seekTo,
          reason: 'init_error: $e',
        );
        return;
      }
      _failedUrls.add(mediaUrl);
      TelemetryService.recordPlayerQoE(
        event: 'video_init_fail',
        episodeId: widget.episodeId,
        quality: stream.quality,
        driver: stream.driver,
        startupLatencyMs: startupTimer.elapsedMilliseconds,
        viaProxy: viaProxy,
        detail: e.toString(),
      );
      await _failoverFrom(
        stream,
        seekTo,
        runToken,
        reason: 'Server ${stream.driver} lambat, mencoba cadangan...',
      );
      return;
    }

    if (identical(_pendingController, controller)) {
      _pendingController = null;
    }
    if (_isDisposed || !mounted || runToken != _initToken) {
      await _safeDisposeVideo(controller);
      return;
    }

    if (seekTo != null && seekTo > Duration.zero) {
      final Duration dur = controller.value.duration;
      final Duration clampedSeek = (dur > Duration.zero && seekTo >= dur)
          ? Duration.zero
          : seekTo;
      if (clampedSeek > Duration.zero) {
        try {
          await controller.seekTo(clampedSeek);
        } catch (_) {}
      }
    }

    await ActivePlayerService.instance.registerController(
      controller: controller,
      episode: widget.episode,
      episodeId: widget.episodeId,
      episodeTitle: widget.episodeTitle,
      animeTitle: widget.animeTitle,
      thumbUrl: widget.thumbUrl,
      animeEndpoint: widget.animeEndpoint,
      activeStream: stream,
      qualityMode: _qualityMode,
    );
    if (_isDisposed || !mounted || runToken != _initToken) {
      await ActivePlayerService.instance.stopAndDispose();
      return;
    }

    final chewie = _createChewieController(controller, autoPlay: true);

    _videoController = controller;
    _chewieController = chewie;
    _videoStartedAt = DateTime.now();
    _playerViewId++;
    controller.addListener(_onVideoTick);
    _startStallWatchdog(runToken);

    unawaited(
      CastRelayService.instance.updateMediaIfActive(_buildCastPayload(stream)),
    );

    TelemetryService.recordPlayerQoE(
      event: 'video_start',
      episodeId: widget.episodeId,
      quality: stream.quality,
      driver: stream.driver,
      startupLatencyMs: startupTimer.elapsedMilliseconds,
      viaProxy: viaProxy,
    );

    if (mounted) {
      setState(() {
        _isInitializing = false;
        _resumedFrom = markResumed ? seekTo : null;
      });
    }

    if (markResumed && seekTo != null) {
      _showTransientNotice(
        'Melanjutkan dari ${_formatDuration(seekTo)}',
        seconds: 5,
      );
    }
  }

  ChewieController _createChewieController(
    VideoPlayerController controller, {
    required bool autoPlay,
  }) {
    return ChewieController(
      videoPlayerController: controller,
      aspectRatio: controller.value.aspectRatio > 0
          ? controller.value.aspectRatio
          : 16 / 9,
      autoInitialize: false,
      autoPlay: autoPlay,
      looping: false,
      allowedScreenSleep: false,
      allowFullScreen: true,
      allowMuting: true,
      allowPlaybackSpeedChanging: true,
      playbackSpeeds: const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0],
      optionsTranslation: OptionsTranslation(
        playbackSpeedButtonText: 'Kecepatan Putar',
        subtitlesButtonText: 'Subtitle',
        cancelButtonText: 'Batal',
      ),
      optionsBuilder: (optCtx, options) async {
        await showModalBottomSheet<void>(
          context: optCtx,
          isScrollControlled: true,
          useRootNavigator: true,
          backgroundColor: surfaceColor,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          ),
          builder: (_) => NimexxPlayerOptionsSheet(options: options),
        );
      },
      additionalOptions: (optContext) => [
        OptionItem(
          onTap: (ctx) async {
            Navigator.of(ctx).pop();
            if (_chewieController?.isFullScreen == true) {
              _chewieController?.exitFullScreen();
              await Future<void>.delayed(const Duration(milliseconds: 250));
            }
            if (mounted) _openQualitySelectorSheet();
          },
          iconData: Icons.high_quality,
          title: 'Kualitas Video',
          subtitle: _activeStream?.quality.isNotEmpty == true
              ? _activeStream!.quality.toUpperCase()
              : _qualityMode.toUpperCase(),
        ),
        OptionItem(
          onTap: (ctx) async {
            Navigator.of(ctx).pop();
            if (_chewieController?.isFullScreen == true) {
              _chewieController?.exitFullScreen();
              await Future<void>.delayed(const Duration(milliseconds: 250));
            }
            if (mounted) _openCastSheet();
          },
          iconData: Icons.cast_rounded,
          title: 'Putar di TV / PC / Device Lain',
        ),
        if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS)
          OptionItem(
            onTap: (ctx) async {
              Navigator.of(ctx).pop();
              if (_chewieController?.isFullScreen == true) {
                _chewieController?.exitFullScreen();
                await Future<void>.delayed(const Duration(milliseconds: 250));
              }
              unawaited(ActivePlayerService.instance.enterOsPictureInPicture());
            },
            iconData: Icons.picture_in_picture_rounded,
            title: 'Mode Layar Mengambang (PiP)',
          ),
        if (!kIsWeb)
          OptionItem(
            onTap: (ctx) async {
              Navigator.of(ctx).pop();
              if (_chewieController?.isFullScreen == true) {
                _chewieController?.exitFullScreen();
                await Future<void>.delayed(const Duration(milliseconds: 250));
              }
              if (mounted) await _toggleCompatRenderMode();
            },
            iconData: Icons.layers_rounded,
            title: 'Mode Render Kompatibel',
            subtitle: _compatRenderMode
                ? 'Aktif (${_compatViewLabel()})'
                : 'Otomatis (Gunakan jika layar hitam)',
          ),
        OptionItem(
          onTap: (ctx) {
            Navigator.of(ctx).pop();
            _skipIntro();
          },
          iconData: Icons.fast_forward_rounded,
          title: _skipTimesNotifier.value?.hasExactIntro == true
              ? 'Lewati Intro (${_formatDuration(_skipTimesNotifier.value!.intro!.end)})'
              : 'Lewati Intro (+${_skipTimesNotifier.value?.learnedIntroDurationSec ?? 85} dtk)',
        ),
      ],
      materialProgressColors: ChewieProgressColors(
        playedColor: primaryOrange,
        handleColor: primaryOrange,
        bufferedColor: Colors.white38,
        backgroundColor: Colors.white12,
      ),
      deviceOrientationsOnEnterFullScreen: const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ],
      deviceOrientationsAfterFullScreen: const [DeviceOrientation.portraitUp],
      routePageBuilder:
          (ctx, animation, secondaryAnimation, controllerProvider) {
        return AnimatedBuilder(
          animation: animation,
          builder: (_, __) {
            return Scaffold(
              resizeToAvoidBottomInset: false,
              backgroundColor: Colors.black,
              body: PlayerOverlayShell(
                videoController: controller,
                isFullScreen: true,
                animeTitle: widget.animeTitle,
                animeEndpoint: widget.animeEndpoint,
                episodeId: widget.episodeId,
                episodeTitle: widget.episodeTitle,
                skipTimesListenable: _skipTimesNotifier,
                skipDismissedListenable: _skipDismissedNotifier,
                autoNextCountdownListenable: _autoNextCountdownNotifier,
                danmakuEnabled: _danmakuEnabled,
                danmakuLayerBuilder: widget.danmakuLayerBuilder,
                onCancelAutoNext: _cancelAutoNext,
                onNextEpisodeNow: () {
                  _autoNextTimer?.cancel();
                  widget.onNextEpisodeRequested?.call();
                },
                onDismissSkipPill: () => _skipDismissedNotifier.value = true,
                onSkipSegment: _skipSegmentOrFallback,
                child: controllerProvider,
              ),
            );
          },
        );
      },
      bufferingBuilder: (_) => const Center(
        child: CircularProgressIndicator(color: primaryOrange),
      ),
      errorBuilder: (context, msg) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.white70, size: 32),
            const SizedBox(height: 8),
            const Text(
              'Pemutaran terganggu',
              style: TextStyle(color: Colors.white, fontSize: 13),
            ),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              onPressed: () {
                _failedUrls.clear();
                _triedPlatformViewUrls.clear();
                _bootInitialPlayback(forceRefresh: true);
              },
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Muat Ulang'),
              style: ElevatedButton.styleFrom(backgroundColor: primaryOrange),
            ),
          ],
        ),
      ),
    );
  }

  void _startStallWatchdog(int token) {
    _stallCheckTimer?.cancel();
    _stallCheckTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_isDisposed || !mounted || token != _initToken) return;
      final vc = _videoController;
      if (vc == null) return;

      final v = vc.value;
      if (v.hasError) {
        _stallCheckTimer?.cancel();
        final failed = _activeStream;
        if (failed != null) {
          if (_canFallbackToPlatformView(failed.playableUrl)) {
            unawaited(
              _retryWithPlatformView(
                failed,
                _lastKnownPosition,
                reason: v.errorDescription ?? 'playback_error',
              ),
            );
            return;
          }
          _failedUrls.add(failed.playableUrl);
          _failoverFrom(
            failed,
            _lastKnownPosition,
            token,
            reason: 'Stream bermasalah, beralih ke cadangan...',
          );
        }
        return;
      }
      if (!v.isInitialized) return;

      if (!ModernVideoPlayer.hasValidVideoTrack(v) &&
          _videoStartedAt != null &&
          DateTime.now().difference(_videoStartedAt!) >=
              const Duration(seconds: 4)) {
        _stallCheckTimer?.cancel();
        final failed = _activeStream;
        if (failed != null) {
          if (_canFallbackToPlatformView(failed.playableUrl)) {
            unawaited(
              _retryWithPlatformView(
                failed,
                _lastKnownPosition,
                reason: 'zero_size_${v.size.width}x${v.size.height}',
              ),
            );
            return;
          }
          TelemetryService.recordPlayerQoE(
            event: 'video_zero_size',
            episodeId: widget.episodeId,
            quality: failed.quality,
            driver: failed.driver,
            detail: 'size=${v.size.width}x${v.size.height} viewType=$_activeViewType',
          );
          _failedUrls.add(failed.playableUrl);
          _failoverFrom(
            failed,
            _lastKnownPosition,
            token,
            reason:
                'Gambar tidak tampil di perangkat ini, mencoba server/kualitas lain...',
          );
        }
        return;
      }

      if (v.isPlaying && v.isBuffering) {
        final started = _bufferingStartedAt;
        if (started != null &&
            DateTime.now().difference(started) >= const Duration(seconds: 7)) {
          _handleWeakSignalStall(token);
        }
      }
    });
  }

  void _onVideoTick() {
    final vc = _videoController;
    if (_isDisposed || vc == null || !vc.value.isInitialized) return;
    final v = vc.value;

    if (v.position > Duration.zero) {
      _lastKnownPosition = v.position;
    }
    if (v.duration > Duration.zero) {
      _lastKnownDuration = v.duration;

      // Preload next episode at 75% progress (#11)
      if (!_preloadedNext &&
          widget.onPreloadNextEpisode != null &&
          v.duration.inSeconds > 20 &&
          v.position.inMilliseconds >= (v.duration.inMilliseconds * 0.75)) {
        _preloadedNext = true;
        widget.onPreloadNextEpisode!.call();
      }

      // Auto-Next Episode Countdown inside final 6 seconds (#11)
      final remaining = v.duration - v.position;
      if (remaining > const Duration(seconds: 7) && _autoNextTimer != null) {
        _autoNextTimer?.cancel();
        _autoNextTimer = null;
        _autoNextCountdownNotifier.value = null;
      } else if (widget.hasNextEpisode &&
          widget.onNextEpisodeRequested != null &&
          SceneBookmarkService.instance.isAutoNextEnabled &&
          !_autoNextCancelled &&
          v.duration.inSeconds > 15 &&
          remaining <= const Duration(seconds: 6) &&
          _autoNextTimer == null) {
        _startAutoNextCountdown();
      }
    }

    if (v.isPlaying && v.isBuffering) {
      if (!_wasBuffering) {
        _wasBuffering = true;
        _bufferingStartedAt = DateTime.now();
        final now = DateTime.now();
        _recentBufferEvents.add(now);
        _recentBufferEvents.removeWhere(
          (t) => now.difference(t) > const Duration(seconds: 25),
        );
        if (_recentBufferEvents.length >= 3) {
          _handleWeakSignalStall(_initToken);
        }
      }
    } else {
      _wasBuffering = false;
      _bufferingStartedAt = null;
    }

    final now = DateTime.now();
    if (v.isPlaying &&
        now.difference(_lastLocalSaveWall) >= const Duration(seconds: 4)) {
      _lastLocalSaveWall = now;
      final bool doCloudSync =
          now.difference(_lastCloudSyncWall) >= const Duration(seconds: 30);
      if (doCloudSync) _lastCloudSyncWall = now;
      _persistProgress(syncCloud: doCloudSync);
    } else if (!v.isPlaying &&
        _lastKnownPosition >= const Duration(seconds: 5) &&
        now.difference(_lastLocalSaveWall) >= const Duration(seconds: 2)) {
      _lastLocalSaveWall = now;
      _persistProgress(syncCloud: false);
    }
  }

  Future<void> _handleWeakSignalStall(int token) async {
    if (_isDisposed || !mounted || token != _initToken) return;
    if (_qualityMode != 'auto' || _autoDowngradeCount >= 2) return;

    final current = _activeStream;
    if (current == null) return;

    final nextStream = await _findBackupOrLighterStreamAsync(
      current,
      preferSameQualityFirst: false,
    );
    if (_isDisposed || !mounted || token != _initToken) return;
    if (nextStream == null) return;

    _autoDowngradeCount++;
    _failedUrls.add(current.playableUrl);
    TelemetryService.recordPlayerQoE(
      event: 'auto_downgrade',
      episodeId: widget.episodeId,
      quality: '${current.quality}->${nextStream.quality}',
      driver: nextStream.driver,
    );
    _showTransientNotice(
      'Sinyal lemah — beralih ke ${nextStream.quality.toUpperCase()} (${nextStream.driver})',
      seconds: 4,
    );
    await _startNativeStream(
      nextStream,
      seekTo: _lastKnownPosition > const Duration(seconds: 2)
          ? _lastKnownPosition
          : null,
      token: ++_initToken,
    );
  }

  Future<void> _failoverFrom(
    StreamLink failed,
    Duration? preservePos,
    int token, {
    required String reason,
  }) async {
    if (_isDisposed || !mounted || token != _initToken) return;

    final nextStream = await _findBackupOrLighterStreamAsync(
      failed,
      preferSameQualityFirst: true,
    );
    if (_isDisposed || !mounted || token != _initToken) return;
    if (nextStream != null) {
      _showTransientNotice(reason, seconds: 4);
      await _startNativeStream(
        nextStream,
        seekTo: preservePos,
        token: token,
      );
      return;
    }

    await _disposeControllers();
    if (_isDisposed || !mounted || token != _initToken) return;
    setState(() {
      _isInitializing = false;
      _errorMessage =
          'Gagal memutar video pada resolusi ini. Periksa koneksi atau coba resolusi lain.';
    });
  }

  Future<EpisodeDetail?> _refreshFullEpisodeStreams({
    bool forceRefresh = false,
  }) async {
    try {
      final fetched = await AnimeService().fetchEpisodeDetail(
        widget.episodeId,
        animeEndpoint: widget.animeEndpoint,
        animeTitle: widget.animeTitle,
        forceRefresh: forceRefresh,
      );
      for (final q in const ['360p', '480p', '720p', '1080p']) {
        final list = fetched
            .streamsForQuality(q)
            .where((s) => s.isNativelyPlayable)
            .toList();
        if (list.isNotEmpty) {
          _onDemandStreams[q] = list;
        }
      }
      return fetched;
    } catch (_) {
      return null;
    }
  }

  Future<List<StreamLink>> _resolveStreamsForQuality(String quality) async {
    final q = quality.toLowerCase().trim();
    if (q.isNotEmpty) {
      final existing = (_onDemandStreams[q] ?? widget.episode.streamsForQuality(q))
          .where((s) => s.isNativelyPlayable)
          .toList();
      if (existing.isNotEmpty) {
        _onDemandStreams[q] = existing;
        return existing;
      }

      if (_onDemandStreams.containsKey(q)) {
        return _onDemandStreams[q]!;
      }
    }

    try {
      final fetched = await AnimeService().fetchEpisodeDetail(
        widget.episodeId,
        animeEndpoint: widget.animeEndpoint,
        animeTitle: widget.animeTitle,
        reso: q.isNotEmpty ? q : null,
      );
      if (q.isNotEmpty) {
        final exact = fetched
            .streamsForQuality(q)
            .where((s) => s.isNativelyPlayable)
            .toList();
        if (exact.isNotEmpty) {
          _onDemandStreams[q] = exact;
          return exact;
        }
      }
      // Handles YLnime silent fallback (e.g. 1080p requested -> 720p served)
      final fallback = fetched.orderedPlayableStreams();
      if (q.isNotEmpty) {
        _onDemandStreams[q] = fallback;
      }
      return fallback;
    } catch (_) {
      return const [];
    }
  }

  List<StreamLink> _poolForQuality(String q) {
    final cached = _onDemandStreams[q];
    if (cached != null && cached.isNotEmpty) return cached;
    return widget.episode.streamsForQuality(q);
  }

  Future<StreamLink?> _findBackupOrLighterStreamAsync(
    StreamLink current, {
    required bool preferSameQualityFirst,
  }) async {
    final q = current.quality.toLowerCase();
    final List<String> lighterOrder;
    if (q == '1080p') {
      lighterOrder = const ['720p', '480p', '360p'];
    } else if (q == '720p') {
      lighterOrder = const ['480p', '360p'];
    } else if (q == '480p') {
      lighterOrder = const ['360p', '720p'];
    } else {
      lighterOrder = const ['480p', '720p'];
    }

    StreamLink? findInSameQuality() {
      for (final s in _poolForQuality(q)) {
        if (s.isNativelyPlayable &&
            s.playableUrl != current.playableUrl &&
            !_failedUrls.contains(s.playableUrl)) {
          return s;
        }
      }
      return null;
    }

    if (preferSameQualityFirst) {
      final sameBackup = findInSameQuality();
      if (sameBackup != null) return sameBackup;
    }

    for (final candidateQ in lighterOrder) {
      final pool = _poolForQuality(candidateQ);
      for (final s in pool) {
        if (s.isNativelyPlayable && !_failedUrls.contains(s.playableUrl)) {
          return s;
        }
      }
      if (!_onDemandStreams.containsKey(candidateQ)) {
        final resolved = await _resolveStreamsForQuality(candidateQ);
        for (final s in resolved) {
          if (s.isNativelyPlayable && !_failedUrls.contains(s.playableUrl)) {
            return s;
          }
        }
      }
    }

    return preferSameQualityFirst ? null : findInSameQuality();
  }

  void _persistProgress({required bool syncCloud}) {
    final posMs = _lastKnownPosition.inMilliseconds;
    final durMs = _lastKnownDuration.inMilliseconds;
    if (posMs < 5000) return;
    _historyService.savePlaybackPosition(
      episodeId: widget.episodeId,
      episodeTitle: widget.episodeTitle,
      animeTitle: widget.animeTitle,
      thumbUrl: widget.thumbUrl,
      animeEndpoint: widget.animeEndpoint,
      positionMs: posMs,
      durationMs: durMs,
      quality: _activeStream?.quality ?? '',
      syncCloud: syncCloud,
    );
  }

  Future<void> _disposeControllers({bool forceStopGlobal = false}) async {
    final vc = _videoController;
    final pending = _pendingController;
    final cc = _chewieController;
    _videoController = null;
    _pendingController = null;
    _chewieController = null;
    if (vc != null) {
      vc.removeListener(_onVideoTick);
    }
    cc?.dispose();

    final global = ActivePlayerService.instance;
    final bool ownedByGlobal = vc != null && identical(global.controller, vc);

    if (!forceStopGlobal && ownedByGlobal && global.shouldKeepOnDispose) {
      global.detachToMiniPlayer();
    } else if (ownedByGlobal) {
      await global.stopAndDispose(releaseProxy: true);
    } else {
      if (vc != null) {
        await _safeDisposeVideo(vc);
      }
    }

    if (pending != null && !identical(pending, vc)) {
      await _safeDisposeVideo(pending);
    }
  }

  Future<void> _safeDisposeVideo(VideoPlayerController vc) async {
    try {
      await vc.pause();
    } catch (_) {}
    try {
      await vc.dispose();
    } catch (_) {}
  }

  void _showTransientNotice(String msg, {int seconds = 3}) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    setState(() => _statusNotice = msg);
    _noticeTimer = Timer(Duration(seconds: seconds), () {
      if (mounted) {
        setState(() {
          _statusNotice = null;
          _resumedFrom = null;
        });
      }
    });
  }

  Future<void> _restartFromBeginning() async {
    final vc = _videoController;
    if (vc == null || !vc.value.isInitialized) return;
    await vc.seekTo(Duration.zero);
    await vc.play();
    if (mounted) {
      setState(() {
        _resumedFrom = null;
        _statusNotice = null;
      });
    }
  }

  Future<void> _loadSkipTimes() async {
    final nonce = ++_skipLookupNonce;
    final slug = widget.animeEndpoint.trim().isNotEmpty
        ? widget.animeEndpoint.trim()
        : widget.episode.seriesSlug.trim();

    final result = await IntroSkipService.instance.getSkipTimes(
      animeTitle: widget.animeTitle.trim().isNotEmpty
          ? widget.animeTitle
          : widget.episode.seriesTitle,
      seriesSlug: slug,
      episodeTitle: widget.episodeTitle.trim().isNotEmpty
          ? widget.episodeTitle
          : widget.episode.title,
      episodeLabel: widget.episode.episodeLabel,
      episodeId: widget.episodeId,
      episodeDetail: widget.episode,
      onProgress: (partial) {
        if (!_isDisposed && mounted && nonce == _skipLookupNonce) {
          _skipTimesNotifier.value = partial;
        }
      },
    );

    if (_isDisposed || !mounted || nonce != _skipLookupNonce) return;
    _skipTimesNotifier.value = result;
  }

  Future<void> _skipSegmentOrFallback(
    SkipSegment? exactSegment,
    int fallbackDeltaSec,
  ) async {
    final vc = _videoController;
    if (vc == null || !vc.value.isInitialized) return;
    final Duration total = vc.value.duration;

    if (exactSegment != null) {
      final Duration target = exactSegment.end;
      final Duration clamped =
          (total > Duration.zero && target > total) ? total : target;
      await vc.seekTo(clamped);
      _skipDismissedNotifier.value = true;
      final kind = exactSegment.type == SkipSegmentType.outro ? 'outro' : 'intro';
      _showTransientNotice(
        'Lewati $kind → ${_formatDuration(clamped)}',
        seconds: 2,
      );
      return;
    }

    final Duration delta = Duration(seconds: fallbackDeltaSec);
    final Duration target = vc.value.position + delta;
    final Duration clamped =
        (total > Duration.zero && target > total) ? total : target;
    await vc.seekTo(clamped);
    _skipDismissedNotifier.value = true;
    _showTransientNotice('Lewati intro +$fallbackDeltaSec dtk', seconds: 2);
  }

  Future<void> _skipIntro() async {
    final skip = _skipTimesNotifier.value;
    final vc = _videoController;
    final pos = vc?.value.position ?? Duration.zero;
    final exact = (skip?.hasExactIntro == true &&
            pos < skip!.intro!.end - const Duration(seconds: 2))
        ? skip.intro
        : null;
    await _skipSegmentOrFallback(
      exact,
      skip?.learnedIntroDurationSec ?? 85,
    );
  }

  void _startAutoNextCountdown() {
    _autoNextTimer?.cancel();
    if (_isDisposed) return;
    _autoNextCountdownNotifier.value = 5;
    _autoNextTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_isDisposed || !mounted || _autoNextCancelled) {
        timer.cancel();
        return;
      }
      final current = _autoNextCountdownNotifier.value ?? 0;
      if (current <= 1) {
        timer.cancel();
        _autoNextTimer = null;
        _autoNextCountdownNotifier.value = null;
        widget.onNextEpisodeRequested?.call();
      } else {
        _autoNextCountdownNotifier.value = current - 1;
      }
    });
  }

  void _cancelAutoNext() {
    _autoNextTimer?.cancel();
    _autoNextTimer = null;
    if (mounted) {
      setState(() => _autoNextCancelled = true);
    }
    _autoNextCountdownNotifier.value = null;
  }

  void _openSleepTimerSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        final activeSvc = ActivePlayerService.instance;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Text(
                    'Sleep Timer Pemutar',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                for (final mins in const [15, 30, 60])
                  ListTile(
                    leading: const Icon(Icons.timer_outlined, color: primaryOrange),
                    title: Text(
                      '$mins Menit',
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      activeSvc.setSleepTimerMinutes(mins);
                      _showTransientNotice('Sleep timer $mins menit aktif');
                    },
                  ),
                ListTile(
                  leading: Icon(
                    Icons.bedtime_rounded,
                    color: activeSvc.sleepAfterEpisode ? primaryOrange : Colors.white70,
                  ),
                  title: const Text(
                    'Hentikan setelah episode ini selesai',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  trailing: activeSvc.sleepAfterEpisode
                      ? const Icon(Icons.check, color: primaryOrange)
                      : null,
                  onTap: () {
                    Navigator.pop(ctx);
                    activeSvc.setSleepAfterEpisode(true);
                    _showTransientNotice('Berhenti otomatis setelah episode selesai');
                  },
                ),
                if (activeSvc.hasSleepTimer)
                  ListTile(
                    leading: const Icon(Icons.cancel_outlined, color: Colors.redAccent),
                    title: const Text(
                      'Matikan Sleep Timer',
                      style: TextStyle(color: Colors.redAccent, fontSize: 14),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      activeSvc.setSleepTimerMinutes(null);
                      activeSvc.setSleepAfterEpisode(false);
                      _showTransientNotice('Sleep timer dimatikan');
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _promptSaveSceneBookmark() async {
    final vc = _videoController;
    if (vc == null || !vc.value.isInitialized) return;
    final pos = vc.value.position;
    final ctrl = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surfaceColor,
        title: const Text(
          'Simpan Momen Episode',
          style: TextStyle(color: Colors.white, fontSize: 16),
        ),
        content: TextField(
          controller: ctrl,
          style: const TextStyle(color: Colors.white, fontSize: 13),
          decoration: InputDecoration(
            hintText: 'Catatan opsional (misal: Adegan pertarungan epik)',
            hintStyle: TextStyle(color: Colors.grey[500], fontSize: 12),
            filled: true,
            fillColor: Colors.black26,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal', style: TextStyle(color: Colors.white70)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: primaryOrange),
            child: Text('Simpan (${_formatDuration(pos)})'),
          ),
        ],
      ),
    );
    if (saved == true) {
      await SceneBookmarkService.instance.addBookmark(
        animeEndpoint: widget.animeEndpoint,
        animeTitle: widget.animeTitle,
        episodeId: widget.episodeId,
        episodeTitle: widget.episodeTitle,
        position: pos,
        label: ctrl.text,
      );
      widget.onBookmarkAdded?.call();
      _showTransientNotice('Momen ${_formatDuration(pos)} tersimpan!');
    }
  }

  List<String> _availableQualities() {
    final result = <String>[];
    for (final q in const ['1080p', '720p', '480p', '360p']) {
      if (_poolForQuality(q).any((s) => s.isNativelyPlayable)) {
        result.add(q);
      }
    }
    return result;
  }

  void _openQualitySelectorSheet() {
    final qualities = _availableQualities();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Text(
                    'Pilih Resolusi Video',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                ListTile(
                  leading: Icon(
                    Icons.auto_awesome,
                    color: _qualityMode == 'auto' ? primaryOrange : Colors.grey,
                  ),
                  title: const Text(
                    'Auto (Adaptif Sinyal)',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  subtitle: Text(
                    'Otomatis pilih 720p (Wi-Fi) / 360p (seluler) & turun otomatis jika sinyal lemah',
                    style: TextStyle(color: Colors.grey[400], fontSize: 11),
                  ),
                  trailing: _qualityMode == 'auto'
                      ? const Icon(Icons.check, color: primaryOrange)
                      : null,
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _historyService.setPreferredQuality('auto');
                    _qualityMode = 'auto';
                    _autoDowngradeCount = 0;
                    _failedUrls.clear();
                    _triedPlatformViewUrls.clear();
                    final order = await _detectQualityOrder('auto');
                    final list = widget.episode.orderedPlayableStreams(
                      qualityOrder: order,
                    );
                    if (list.isNotEmpty) {
                      _startNativeStream(
                        list.first,
                        seekTo: _lastKnownPosition > const Duration(seconds: 3)
                            ? _lastKnownPosition
                            : null,
                      );
                    }
                  },
                ),
                StatefulBuilder(
                  builder: (_, setModalState) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SwitchListTile(
                          dense: true,
                          activeColor: primaryOrange,
                          title: const Text(
                            'Mode Hemat Kuota (Data Seluler 360p)',
                            style: TextStyle(color: Colors.white, fontSize: 13),
                          ),
                          value: SceneBookmarkService.instance.isDataSaverEnabled,
                          onChanged: (val) async {
                            await SceneBookmarkService.instance
                                .setDataSaverEnabled(val);
                            setModalState(() {});
                          },
                        ),
                        if (widget.hasNextEpisode)
                          SwitchListTile(
                            dense: true,
                            activeColor: primaryOrange,
                            title: const Text(
                              'Auto-Next Episode (5 detik)',
                              style: TextStyle(color: Colors.white, fontSize: 13),
                            ),
                            value: SceneBookmarkService.instance.isAutoNextEnabled,
                            onChanged: (val) async {
                              await SceneBookmarkService.instance
                                  .setAutoNextEnabled(val);
                              setModalState(() {});
                            },
                          ),
                      ],
                    );
                  },
                ),
                for (final q in qualities)
                  ListTile(
                    leading: Icon(
                      Icons.hd_outlined,
                      color: _qualityMode == q ? primaryOrange : Colors.grey,
                    ),
                    title: Text(
                      '${q.toUpperCase()} ${_qualityLabel(q)}',
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    trailing: _qualityMode == q
                        ? const Icon(Icons.check, color: primaryOrange)
                        : null,
                    onTap: () async {
                      Navigator.pop(ctx);
                      final list = _poolForQuality(q)
                          .where((s) => s.isNativelyPlayable)
                          .toList();
                      if (list.isNotEmpty) {
                        _failedUrls.clear();
                        _triedPlatformViewUrls.clear();
                        await _handleManualStreamSelection(list.first);
                      }
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _qualityLabel(String q) {
    switch (q) {
      case '360p':
        return '(Hemat Kuota)';
      case '480p':
        return '(Ringan & Jernih)';
      case '720p':
        return '(HD)';
      case '1080p':
        return '(Full HD)';
      default:
        return '';
    }
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (d.inHours > 0) {
      return '${d.inHours}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  @override
  void dispose() {
    _isDisposed = true;
    _stallCheckTimer?.cancel();
    _noticeTimer?.cancel();
    _autoNextTimer?.cancel();
    _skipTimesNotifier.dispose();
    _skipDismissedNotifier.dispose();
    _autoNextCountdownNotifier.dispose();
    unawaited(DevicePlatformService.instance.resetScreenBrightness());
    try {
      _persistProgress(syncCloud: true);
    } catch (_) {}
    _disposeControllers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: _buildViewport(),
          ),
          _buildControlStrip(),
        ],
      ),
    );
  }

  Widget _buildViewport() {
    if (_errorMessage != null) {
      return Container(
        color: Colors.black,
        padding: const EdgeInsets.all(16),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off, color: Colors.white70, size: 32),
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: () {
                      _failedUrls.clear();
                      _triedPlatformViewUrls.clear();
                      _bootInitialPlayback(forceRefresh: true);
                    },
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('Coba Lagi'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryOrange,
                      foregroundColor: Colors.white,
                    ),
                  ),
                  if (_availableQualities().length > 1)
                    OutlinedButton.icon(
                      onPressed: _openQualitySelectorSheet,
                      icon: const Icon(Icons.high_quality, size: 16),
                      label: const Text('Ganti Resolusi'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white24),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (_isInitializing ||
        _chewieController == null ||
        _videoController == null ||
        !_videoController!.value.isInitialized) {
      return Stack(
        fit: StackFit.expand,
        children: [
          if (widget.thumbUrl.isNotEmpty || widget.animeTitle.isNotEmpty)
            Opacity(
              opacity: 0.22,
              child: NimexxAnimeImage(
                imageUrl: widget.thumbUrl,
                title: widget.animeTitle,
                endpoint: widget.animeEndpoint,
                fit: BoxFit.cover,
                placeholder: const SizedBox.shrink(),
                fallback: const SizedBox.shrink(),
              ),
            ),
          Container(
            color: Colors.black.withValues(alpha: 0.55),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 30,
                    height: 30,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.8,
                      color: primaryOrange,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _activeStream != null
                        ? 'Menyiapkan ${_activeStream!.quality.toUpperCase()}...'
                        : 'Menyiapkan video...',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return PlayerOverlayShell(
      videoController: _videoController!,
      isFullScreen: false,
      animeTitle: widget.animeTitle,
      animeEndpoint: widget.animeEndpoint,
      episodeId: widget.episodeId,
      episodeTitle: widget.episodeTitle,
      skipTimesListenable: _skipTimesNotifier,
      skipDismissedListenable: _skipDismissedNotifier,
      autoNextCountdownListenable: _autoNextCountdownNotifier,
      danmakuEnabled: _danmakuEnabled,
      danmakuLayerBuilder: widget.danmakuLayerBuilder,
      onCancelAutoNext: _cancelAutoNext,
      onNextEpisodeNow: () {
        _autoNextTimer?.cancel();
        widget.onNextEpisodeRequested?.call();
      },
      onDismissSkipPill: () => _skipDismissedNotifier.value = true,
      onSkipSegment: _skipSegmentOrFallback,
      child: Chewie(
        key: ValueKey<int>(_playerViewId),
        controller: _chewieController!,
      ),
    );
  }

  Widget _buildControlStrip() {
    final activeQuality =
        (_activeStream?.quality ?? '').isNotEmpty
            ? _activeStream!.quality.toUpperCase()
            : 'HD';
    final badgeText =
        _qualityMode == 'auto' ? 'AUTO • $activeQuality' : activeQuality;
    final bool canSkip = _videoController?.value.isInitialized == true;

    return ValueListenableBuilder<EpisodeSkipTimes?>(
      valueListenable: _skipTimesNotifier,
      builder: (_, skip, __) {
        final String skipLabel = skip?.hasExactIntro == true
            ? 'Skip OP'
            : 'Intro +${skip?.learnedIntroDurationSec ?? 85}s';
        return PlayerControlToolbar(
          badgeText: badgeText,
          statusNotice: _statusNotice ?? _activeStream?.driver,
          canSkip: canSkip,
          skipIntroLabel: skipLabel,
          resumedFrom: _resumedFrom,
          castRelayListenable: CastRelayService.instance,
          isCastActive: () => CastRelayService.instance.state.isAnyCastActive,
          hasDanmaku: widget.danmakuLayerBuilder != null,
          danmakuEnabled: _danmakuEnabled,
          activePlayerListenable: ActivePlayerService.instance,
          hasSleepTimer: () => ActivePlayerService.instance.hasSleepTimer,
          hasMinimize: widget.onMinimizeRequested != null,
          onQualityTap: _openQualitySelectorSheet,
          onRestartTap: _restartFromBeginning,
          onSkipIntroTap: _skipIntro,
          onCastTap: _openCastSheet,
          onToggleDanmaku: () async {
            final next = !_danmakuEnabled;
            await SceneBookmarkService.instance.setDanmakuEnabled(next);
            if (mounted) setState(() => _danmakuEnabled = next);
          },
          onBookmarkTap: _promptSaveSceneBookmark,
          onSleepTimerTap: _openSleepTimerSheet,
          onMinimizeTap: widget.onMinimizeRequested,
        );
      },
    );
  }
}

/// Overflow-safe control toolbar below the video player with fixed quality badge
/// and horizontally scrollable secondary controls on narrow screens.
class PlayerControlToolbar extends StatelessWidget {
  final String badgeText;
  final String? statusNotice;
  final bool canSkip;
  final String skipIntroLabel;
  final Duration? resumedFrom;
  final Listenable? castRelayListenable;
  final bool Function()? isCastActive;
  final bool hasDanmaku;
  final bool danmakuEnabled;
  final Listenable? activePlayerListenable;
  final bool Function()? hasSleepTimer;
  final bool hasMinimize;
  final VoidCallback onQualityTap;
  final VoidCallback? onRestartTap;
  final VoidCallback? onSkipIntroTap;
  final VoidCallback? onCastTap;
  final VoidCallback? onToggleDanmaku;
  final VoidCallback? onBookmarkTap;
  final VoidCallback? onSleepTimerTap;
  final VoidCallback? onMinimizeTap;

  const PlayerControlToolbar({
    super.key,
    required this.badgeText,
    this.statusNotice,
    required this.canSkip,
    this.skipIntroLabel = 'Intro +85s',
    this.resumedFrom,
    this.castRelayListenable,
    this.isCastActive,
    this.hasDanmaku = false,
    this.danmakuEnabled = false,
    this.activePlayerListenable,
    this.hasSleepTimer,
    this.hasMinimize = false,
    required this.onQualityTap,
    this.onRestartTap,
    this.onSkipIntroTap,
    this.onCastTap,
    this.onToggleDanmaku,
    this.onBookmarkTap,
    this.onSleepTimerTap,
    this.onMinimizeTap,
  });

  static const Color _primaryOrange = Color(0xFFE54B3C);
  static const Color _surfaceColor = Color(0xFF131620);

  Widget _iconAction({
    required String tooltip,
    required IconData icon,
    required VoidCallback? onTap,
    bool active = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: active
                ? _primaryOrange.withValues(alpha: 0.22)
                : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active
                  ? _primaryOrange.withValues(alpha: 0.6)
                  : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Icon(
            icon,
            size: 15,
            color: active ? _primaryOrange : Colors.white70,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trimmedNotice = (statusNotice ?? '').trim();
    return Container(
      color: _surfaceColor,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          InkWell(
            onTap: onQualityTap,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: _primaryOrange.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _primaryOrange.withValues(alpha: 0.45)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.high_quality, color: _primaryOrange, size: 14),
                  const SizedBox(width: 4),
                  Text(
                    badgeText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(Icons.keyboard_arrow_down, color: Colors.white70, size: 14),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!canSkip)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 160),
                          child: Text(
                            trimmedNotice.isNotEmpty
                                ? trimmedNotice
                                : 'Player Nimexx',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: Colors.grey[400], fontSize: 11),
                          ),
                        ),
                      ),
                    if (resumedFrom != null)
                      TextButton(
                        onPressed: onRestartTap,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text(
                          'Dari Awal',
                          style: TextStyle(
                            color: _primaryOrange,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      )
                    else if (canSkip)
                      InkWell(
                        onTap: onSkipIntroTap,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                          child: Text(
                            skipIntroLabel,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    if (canSkip) ...[
                      const SizedBox(width: 5),
                      if (castRelayListenable != null)
                        ListenableBuilder(
                          listenable: castRelayListenable!,
                          builder: (_, __) {
                            final castActive = isCastActive?.call() ?? false;
                            return _iconAction(
                              tooltip: 'Putar di TV / PC / Device Lain',
                              icon: castActive
                                  ? Icons.cast_connected_rounded
                                  : Icons.cast_rounded,
                              active: castActive,
                              onTap: onCastTap,
                            );
                          },
                        )
                      else
                        _iconAction(
                          tooltip: 'Putar di TV / PC / Device Lain',
                          icon: Icons.cast_rounded,
                          onTap: onCastTap,
                        ),
                      if (hasDanmaku) ...[
                        const SizedBox(width: 5),
                        _iconAction(
                          tooltip: danmakuEnabled
                              ? 'Sembunyikan Danmaku'
                              : 'Tampilkan Danmaku',
                          icon: Icons.subtitles_rounded,
                          active: danmakuEnabled,
                          onTap: onToggleDanmaku,
                        ),
                      ],
                      const SizedBox(width: 5),
                      _iconAction(
                        tooltip: 'Simpan Momen Adegan',
                        icon: Icons.bookmark_add_outlined,
                        onTap: onBookmarkTap,
                      ),
                      const SizedBox(width: 5),
                      if (activePlayerListenable != null)
                        ListenableBuilder(
                          listenable: activePlayerListenable!,
                          builder: (_, __) {
                            final sleepOn = hasSleepTimer?.call() ?? false;
                            return _iconAction(
                              tooltip: 'Sleep Timer',
                              icon: Icons.bedtime_rounded,
                              active: sleepOn,
                              onTap: onSleepTimerTap,
                            );
                          },
                        )
                      else
                        _iconAction(
                          tooltip: 'Sleep Timer',
                          icon: Icons.bedtime_rounded,
                          onTap: onSleepTimerTap,
                        ),
                      if (hasMinimize) ...[
                        const SizedBox(width: 5),
                        _iconAction(
                          tooltip: 'Perkecil ke Mini-Player',
                          icon: Icons.picture_in_picture_alt_rounded,
                          onTap: onMinimizeTap,
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Overflow-safe dark bottom sheet replacing Chewie's fixed Column dialog
/// so 6+ options remain scrollable cleanly in short landscape fullscreen viewports.
class NimexxPlayerOptionsSheet extends StatelessWidget {
  final List<OptionItem> options;

  const NimexxPlayerOptionsSheet({
    super.key,
    required this.options,
  });

  static const Color _primaryOrange = Color(0xFFE54B3C);

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.86;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.only(top: 6),
                itemCount: options.length,
                itemBuilder: (itemCtx, i) {
                  final opt = options[i];
                  return ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    onTap: () => opt.onTap(itemCtx),
                    leading: Icon(opt.iconData, color: _primaryOrange, size: 20),
                    title: Text(
                      opt.title,
                      style: const TextStyle(color: Colors.white, fontSize: 13.5),
                    ),
                    subtitle: opt.subtitle != null
                        ? Text(
                            opt.subtitle!,
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 11.5,
                            ),
                          )
                        : null,
                  );
                },
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              onTap: () => Navigator.of(context).pop(),
              leading:
                  const Icon(Icons.close_rounded, color: Colors.white60, size: 20),
              title: const Text(
                'Batal',
                style: TextStyle(color: Colors.white70, fontSize: 13.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
