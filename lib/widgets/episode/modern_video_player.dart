// widgets/episode/modern_video_player.dart
import 'dart:async';
import 'package:chewie/chewie.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../../model/episode_detail.dart';
import '../../service/active_player_service.dart';
import '../../service/anime_service.dart';
import '../../service/cast_relay_service.dart';
import '../../service/history_service.dart';
import '../../service/local_video_proxy.dart';
import '../../service/telemetry_service.dart';
import 'cast_control_sheet.dart';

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
  final Map<String, List<StreamLink>> _onDemandStreams = {};
  int _autoDowngradeCount = 0;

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
  bool _isDisposed = false;

  @override
  void initState() {
    super.initState();
    if (ActivePlayerService.instance.canAdopt(widget.episodeId)) {
      _adoptGlobalController();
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
    _chewieController = _createChewieController(vc, autoPlay: false);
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
      _failedUrls.clear();
      _onDemandStreams.clear();
      _autoDowngradeCount = 0;
      _lastKnownPosition = Duration.zero;
      _lastKnownDuration = Duration.zero;
      _resumedFrom = null;
      if (ActivePlayerService.instance.canAdopt(widget.episodeId)) {
        _adoptGlobalController();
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
            return const ['360p', '480p', '720p', '1080p'];
          }
          if (conn == ConnectivityResult.wifi ||
              conn == ConnectivityResult.ethernet ||
              conn == ConnectivityResult.vpn) {
            return const ['480p', '360p', '720p', '1080p'];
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

  Future<void> _startNativeStream(
    StreamLink stream, {
    Duration? seekTo,
    bool markResumed = false,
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
        !(rawUri.scheme == 'http' || rawUri.scheme == 'https')) {
      _failedUrls.add(mediaUrl);
      await _failoverFrom(
        stream,
        seekTo,
        runToken,
        reason: 'URL stream tidak valid',
      );
      return;
    }

    Uri playUri = rawUri;
    bool viaProxy = false;
    if (stream.type != 'hls') {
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

    final controller = VideoPlayerController.networkUrl(
      playUri,
      formatHint: stream.type == 'hls' ? VideoFormat.hls : null,
      httpHeaders: viaProxy ? const {} : const {'User-Agent': _userAgent},
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: false),
    );
    _pendingController = controller;

    try {
      await controller.initialize().timeout(const Duration(seconds: 25));
    } catch (e) {
      if (identical(_pendingController, controller)) {
        _pendingController = null;
      }
      await _safeDisposeVideo(controller);
      if (_isDisposed || !mounted || runToken != _initToken) return;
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
        OptionItem(
          onTap: (ctx) {
            Navigator.of(ctx).pop();
            _skipIntro();
          },
          iconData: Icons.fast_forward_rounded,
          title: 'Lewati Intro (+85 dtk)',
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
      if (vc == null || !vc.value.isInitialized) return;

      final v = vc.value;
      if (v.hasError) {
        _stallCheckTimer?.cancel();
        final failed = _activeStream;
        if (failed != null) {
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
      LocalVideoProxy.instance.releaseAllSessions();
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

  Future<void> _skipIntro() async {
    final vc = _videoController;
    if (vc == null || !vc.value.isInitialized) return;
    final Duration total = vc.value.duration;
    final Duration target = vc.value.position + const Duration(seconds: 85);
    final Duration clamped =
        (total > Duration.zero && target > total) ? total : target;
    await vc.seekTo(clamped);
    _showTransientNotice('Lewati intro +85 dtk', seconds: 2);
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
                    'Otomatis pilih 480p (Wi-Fi) / 360p (seluler) & turun otomatis jika sinyal lemah',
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
        boxShadow: [
          BoxShadow(
            color: primaryOrange.withOpacity(0.14),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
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
          if (widget.thumbUrl.startsWith('http'))
            Opacity(
              opacity: 0.22,
              child: Image.network(
                widget.thumbUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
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

    return Stack(
      fit: StackFit.expand,
      children: [
        Chewie(
          key: ValueKey<int>(_playerViewId),
          controller: _chewieController!,
        ),
        ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: _videoController!,
          builder: (_, value, __) {
            if (!value.isBuffering || !value.isPlaying) {
              return const SizedBox.shrink();
            }
            return IgnorePointer(
              child: Container(
                color: Colors.black26,
                child: const Center(
                  child: SizedBox(
                    width: 30,
                    height: 30,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: primaryOrange,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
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

    return Container(
      color: surfaceColor,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          InkWell(
            onTap: _openQualitySelectorSheet,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: primaryOrange.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: primaryOrange.withValues(alpha: 0.45)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.high_quality, color: primaryOrange, size: 14),
                  const SizedBox(width: 5),
                  Text(
                    badgeText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Icon(Icons.keyboard_arrow_down, color: Colors.white70, size: 14),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _statusNotice != null
                ? Text(
                    _statusNotice!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  )
                : Text(
                    _activeStream?.driver ?? 'Player Nimexx',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.grey[400], fontSize: 11),
                  ),
          ),
          if (_resumedFrom != null)
            TextButton(
              onPressed: _restartFromBeginning,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Dari Awal',
                style: TextStyle(
                  color: primaryOrange,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            )
          else if (canSkip)
            InkWell(
              onTap: _skipIntro,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                ),
                child: const Text(
                  '+85d Intro',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          if (canSkip) ...[
            const SizedBox(width: 6),
            ListenableBuilder(
              listenable: CastRelayService.instance,
              builder: (_, __) {
                final castActive = CastRelayService.instance.state.isAnyCastActive;
                return Tooltip(
                  message: 'Putar di TV / PC / Device Lain',
                  child: InkWell(
                    onTap: _openCastSheet,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: castActive
                            ? primaryOrange.withValues(alpha: 0.22)
                            : Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: castActive
                              ? primaryOrange.withValues(alpha: 0.6)
                              : Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Icon(
                        castActive
                            ? Icons.cast_connected_rounded
                            : Icons.cast_rounded,
                        size: 15,
                        color: castActive ? primaryOrange : Colors.white70,
                      ),
                    ),
                  ),
                );
              },
            ),
            if (widget.onMinimizeRequested != null) ...[
              const SizedBox(width: 6),
              Tooltip(
                message: 'Perkecil ke Mini-Player',
                child: InkWell(
                  onTap: widget.onMinimizeRequested,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                    ),
                    child: const Icon(
                      Icons.picture_in_picture_alt_rounded,
                      size: 15,
                      color: Colors.white70,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
