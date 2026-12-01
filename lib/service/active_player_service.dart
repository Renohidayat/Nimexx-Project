import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:video_player/video_player.dart';
import '../model/episode_detail.dart';
import 'device_cast_bridge.dart';
import 'history_service.dart';
import 'local_video_proxy.dart';

/// Singleton owner of the active [VideoPlayerController] across Navigator routes.
///
/// Keeping the controller here instead of inside a page State lets playback
/// continue seamlessly when `EpisodePage` pops into the floating YouTube-style
/// mini-player, and lets `EpisodePage` re-adopt the exact same controller on
/// expand without re-buffering.
class ActivePlayerService extends ChangeNotifier {
  ActivePlayerService._();
  static final ActivePlayerService instance = ActivePlayerService._();

  VideoPlayerController? _controller;
  EpisodeDetail? _episode;
  String _episodeId = '';
  String _episodeTitle = '';
  String _animeTitle = '';
  String _thumbUrl = '';
  String _animeEndpoint = '';
  StreamLink? _activeStream;
  String _qualityMode = 'auto';

  bool _isMinimized = false;
  bool _isAttachedToPage = false;
  bool _minimizeOnDispose = false;
  bool _notifyScheduled = false;

  void _safeNotify() {
    final binding = WidgetsBinding.instance;
    final phase = binding.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      _notifyScheduled = false;
      notifyListeners();
      return;
    }
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    binding.addPostFrameCallback((_) {
      _notifyScheduled = false;
      notifyListeners();
    });
  }

  DateTime _lastLocalSaveWall = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastCloudSyncWall = DateTime.fromMillisecondsSinceEpoch(0);
  Duration _lastKnownPosition = Duration.zero;
  Duration _lastKnownDuration = Duration.zero;

  VideoPlayerController? get controller => _controller;
  EpisodeDetail? get episode => _episode;
  String get episodeId => _episodeId;
  String get episodeTitle => _episodeTitle;
  String get animeTitle => _animeTitle;
  String get thumbUrl => _thumbUrl;
  String get animeEndpoint => _animeEndpoint;
  StreamLink? get activeStream => _activeStream;
  String get qualityMode => _qualityMode;

  bool get isMinimized => _isMinimized;
  bool get isAttachedToPage => _isAttachedToPage;

  bool get hasInitializedPlayer =>
      _controller != null && _controller!.value.isInitialized;

  bool get shouldShowFloatingMiniPlayer =>
      hasInitializedPlayer && _isMinimized && !_isAttachedToPage;

  Duration get lastKnownPosition => _lastKnownPosition;
  Duration get lastKnownDuration => _lastKnownDuration;

  bool canAdopt(String targetEpisodeId) {
    return hasInitializedPlayer && _episodeId == targetEpisodeId;
  }

  /// Registers a newly initialized [VideoPlayerController] for global management.
  Future<void> registerController({
    required VideoPlayerController controller,
    required EpisodeDetail episode,
    required String episodeId,
    required String episodeTitle,
    required String animeTitle,
    required String thumbUrl,
    required String animeEndpoint,
    required StreamLink activeStream,
    required String qualityMode,
    bool releaseProxy = false,
  }) async {
    final oldController = _controller;
    if (oldController != null && !identical(oldController, controller)) {
      oldController.removeListener(_onControllerTick);
      await _safeDisposeVideo(oldController);
    }
    if (releaseProxy) {
      LocalVideoProxy.instance.releaseAllSessions();
    }

    _controller = controller;
    _episode = episode;
    _episodeId = episodeId;
    _episodeTitle = episodeTitle;
    _animeTitle = animeTitle;
    _thumbUrl = thumbUrl;
    _animeEndpoint = animeEndpoint;
    _activeStream = activeStream;
    _qualityMode = qualityMode;
    _isMinimized = false;
    _isAttachedToPage = true;
    _minimizeOnDispose = false;
    _lastKnownPosition = controller.value.position;
    _lastKnownDuration = controller.value.duration;

    controller.removeListener(_onControllerTick);
    controller.addListener(_onControllerTick);
    unawaited(_syncAutoPipState());
    _safeNotify();
  }

  /// Marks the active session as currently attached inside an open `EpisodePage`.
  void attachToPage({
    EpisodeDetail? episode,
    String? episodeTitle,
    String? animeTitle,
    String? thumbUrl,
    String? animeEndpoint,
  }) {
    if (episode != null) _episode = episode;
    if (episodeTitle != null && episodeTitle.isNotEmpty) {
      _episodeTitle = episodeTitle;
    }
    if (animeTitle != null && animeTitle.isNotEmpty) {
      _animeTitle = animeTitle;
    }
    if (thumbUrl != null && thumbUrl.isNotEmpty) {
      _thumbUrl = thumbUrl;
    }
    if (animeEndpoint != null && animeEndpoint.isNotEmpty) {
      _animeEndpoint = animeEndpoint;
    }
    _isAttachedToPage = true;
    _isMinimized = false;
    _minimizeOnDispose = false;
    unawaited(_syncAutoPipState());
    _safeNotify();
  }

  /// Marks that popping the active `EpisodePage` should transition playback
  /// into the floating mini-player instead of disposing the controller.
  void prepareMinimizeOnDispose() {
    if (!hasInitializedPlayer) return;
    _minimizeOnDispose = true;
  }

  void cancelMinimizeOnDispose() {
    _minimizeOnDispose = false;
  }

  bool get shouldKeepOnDispose => _minimizeOnDispose || _isMinimized;

  /// Detaches from `EpisodePage` cleanly without tearing down [controller] when
  /// minimizing into the persistent mini-player.
  void detachToMiniPlayer() {
    _minimizeOnDispose = false;
    if (!hasInitializedPlayer) {
      _isAttachedToPage = false;
      _isMinimized = false;
      unawaited(_syncAutoPipState());
      _safeNotify();
      return;
    }
    _isAttachedToPage = false;
    _isMinimized = true;
    unawaited(_syncAutoPipState());
    _safeNotify();
  }

  void minimize() {
    _minimizeOnDispose = false;
    if (!hasInitializedPlayer) return;
    _isAttachedToPage = false;
    _isMinimized = true;
    unawaited(_syncAutoPipState());
    _safeNotify();
  }

  Future<void> togglePlayPause() async {
    final vc = _controller;
    if (vc == null || !vc.value.isInitialized) return;
    if (vc.value.isPlaying) {
      await vc.pause();
      persistNow(syncCloud: true);
    } else {
      await vc.play();
    }
    _safeNotify();
  }

  Future<void> seekRelative(Duration delta) async {
    final vc = _controller;
    if (vc == null || !vc.value.isInitialized) return;
    final dur = vc.value.duration;
    var target = vc.value.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (dur > Duration.zero && target > dur) target = dur;
    await vc.seekTo(target);
    _lastKnownPosition = target;
    _safeNotify();
  }

  Future<void> enterOsPictureInPicture() async {
    final vc = _controller;
    if (vc == null || !vc.value.isInitialized) return;
    int w = 16;
    int h = 9;
    final size = vc.value.size;
    if (size.width > 0 && size.height > 0) {
      w = size.width.round();
      h = size.height.round();
    }
    await DeviceCastBridge.instance.enterPipMode(
      aspectWidth: w,
      aspectHeight: h,
    );
  }

  void persistNow({bool syncCloud = false}) {
    if (_episodeId.isEmpty) return;
    final posMs = _lastKnownPosition.inMilliseconds;
    final durMs = _lastKnownDuration.inMilliseconds;
    if (posMs < 5000) return;

    try {
      HistoryService().savePlaybackPosition(
        episodeId: _episodeId,
        episodeTitle: _episodeTitle,
        animeTitle: _animeTitle,
        thumbUrl: _thumbUrl,
        animeEndpoint: _animeEndpoint,
        positionMs: posMs,
        durationMs: durMs,
        quality: _activeStream?.quality ?? '',
        syncCloud: syncCloud,
      );
    } catch (_) {}
  }

  /// Fully closes the mini-player or stops playback across the whole app.
  Future<void> stopAndDispose({bool releaseProxy = true}) async {
    persistNow(syncCloud: true);
    final vc = _controller;
    _controller = null;
    _episode = null;
    _episodeId = '';
    _episodeTitle = '';
    _animeTitle = '';
    _thumbUrl = '';
    _animeEndpoint = '';
    _activeStream = null;
    _isMinimized = false;
    _isAttachedToPage = false;
    _minimizeOnDispose = false;
    _lastAutoPipEnabled = false;
    _lastKnownPosition = Duration.zero;
    _lastKnownDuration = Duration.zero;

    // Notify listeners immediately so mini-player disappears without waiting
    // on async native video controller disposal.
    _safeNotify();

    if (vc != null) {
      vc.removeListener(_onControllerTick);
      await _safeDisposeVideo(vc);
    }
    if (releaseProxy) {
      LocalVideoProxy.instance.releaseAllSessions();
    }
    await DeviceCastBridge.instance.setAutoPip(enabled: false);
  }

  void _onControllerTick() {
    final vc = _controller;
    if (vc == null || !vc.value.isInitialized) return;
    final v = vc.value;

    if (v.position > Duration.zero) {
      _lastKnownPosition = v.position;
    }
    if (v.duration > Duration.zero) {
      _lastKnownDuration = v.duration;
    }

    final now = DateTime.now();
    if (v.isPlaying &&
        now.difference(_lastLocalSaveWall) >= const Duration(seconds: 4)) {
      _lastLocalSaveWall = now;
      final bool doCloudSync =
          now.difference(_lastCloudSyncWall) >= const Duration(seconds: 30);
      if (doCloudSync) _lastCloudSyncWall = now;
      persistNow(syncCloud: doCloudSync);
    } else if (!v.isPlaying &&
        _lastKnownPosition >= const Duration(seconds: 5) &&
        now.difference(_lastLocalSaveWall) >= const Duration(seconds: 2)) {
      _lastLocalSaveWall = now;
      persistNow(syncCloud: false);
    }
  }

  bool _lastAutoPipEnabled = false;
  Future<void> _syncAutoPipState() async {
    // OS PiP auto-enter stays permanently disabled so closing/leaving the app
    // never unexpectedly minimizes the entire app window.
    if (!_lastAutoPipEnabled) return;
    _lastAutoPipEnabled = false;
    await DeviceCastBridge.instance.setAutoPip(enabled: false);
  }

  Future<void> _safeDisposeVideo(VideoPlayerController vc) async {
    try {
      await vc.pause();
    } catch (_) {}
    try {
      await vc.dispose();
    } catch (_) {}
  }
}
