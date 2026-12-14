import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:video_player/video_player.dart';
import '../model/episode_detail.dart';
import 'device_cast_bridge.dart';
import 'device_platform_service.dart';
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
  bool _lastNotifiedPlaying = false;
  String _lastNotifiedEpId = '';

  Timer? _sleepTimer;
  Duration? _sleepRemaining;
  bool _sleepAfterEpisode = false;
  VoidCallback? onNextEpisodeCallback;

  Duration? get sleepRemaining => _sleepRemaining;
  bool get sleepAfterEpisode => _sleepAfterEpisode;
  bool get hasSleepTimer => _sleepRemaining != null || _sleepAfterEpisode;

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
    DevicePlatformService.instance.onMediaPlayPauseAction = () {
      unawaited(togglePlayPause());
    };
    DevicePlatformService.instance.onMediaNextAction = () {
      onNextEpisodeCallback?.call();
    };
    DevicePlatformService.instance.onMediaSeekAction = (target) {
      unawaited(seekToPosition(target));
    };
    unawaited(_syncAutoPipState());
    unawaited(_syncMediaNotification(force: true));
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
    await seekToPosition(vc.value.position + delta);
  }

  Future<void> seekToPosition(Duration target) async {
    final vc = _controller;
    if (vc == null || !vc.value.isInitialized) return;
    final dur = vc.value.duration;
    var clamped = target;
    if (clamped < Duration.zero) clamped = Duration.zero;
    if (dur > Duration.zero && clamped > dur) clamped = dur;
    await vc.seekTo(clamped);
    _lastKnownPosition = clamped;
    unawaited(_syncMediaNotification(force: true));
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

  /// Configures or cancels the player sleep timer.
  void setSleepTimerMinutes(int? minutes) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    if (minutes == null || minutes <= 0) {
      _sleepRemaining = null;
      _safeNotify();
      return;
    }
    _sleepAfterEpisode = false;
    _sleepRemaining = Duration(minutes: minutes);
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final rem = _sleepRemaining;
      if (rem == null || rem <= const Duration(seconds: 1)) {
        timer.cancel();
        _sleepTimer = null;
        _sleepRemaining = null;
        unawaited(_pauseForSleep());
      } else {
        _sleepRemaining = rem - const Duration(seconds: 1);
        _safeNotify();
      }
    });
    _safeNotify();
  }

  /// Toggles pausing automatically once the current episode completes.
  void setSleepAfterEpisode(bool enabled) {
    if (enabled) {
      _sleepTimer?.cancel();
      _sleepTimer = null;
      _sleepRemaining = null;
    }
    _sleepAfterEpisode = enabled;
    _safeNotify();
  }

  Future<void> _pauseForSleep() async {
    final vc = _controller;
    if (vc != null && vc.value.isInitialized && vc.value.isPlaying) {
      await vc.pause();
      persistNow(syncCloud: true);
    }
    _sleepAfterEpisode = false;
    _safeNotify();
  }

  Future<void> _syncMediaNotification({bool force = false}) async {
    final vc = _controller;
    if (vc == null || !vc.value.isInitialized) return;
    final playing = vc.value.isPlaying;
    if (!force &&
        playing == _lastNotifiedPlaying &&
        _episodeId == _lastNotifiedEpId) {
      return;
    }
    _lastNotifiedPlaying = playing;
    _lastNotifiedEpId = _episodeId;
    await DevicePlatformService.instance.updateMediaNotification(
      title: _animeTitle.isNotEmpty ? _animeTitle : 'Nimexx',
      subtitle: _episodeTitle.isNotEmpty ? _episodeTitle : 'Memutar video',
      isPlaying: playing,
      hasNext: onNextEpisodeCallback != null,
      positionMs: vc.value.position.inMilliseconds,
      durationMs: vc.value.duration.inMilliseconds,
    );
  }

  /// Fully closes the mini-player or stops playback across the whole app.
  Future<void> stopAndDispose({bool releaseProxy = true}) async {
    persistNow(syncCloud: true);
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepRemaining = null;
    _sleepAfterEpisode = false;
    onNextEpisodeCallback = null;
    DevicePlatformService.instance.onMediaPlayPauseAction = null;
    DevicePlatformService.instance.onMediaNextAction = null;
    DevicePlatformService.instance.onMediaSeekAction = null;
    _lastNotifiedPlaying = false;
    _lastNotifiedEpId = '';
    unawaited(DevicePlatformService.instance.clearMediaNotification());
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
      if (_sleepAfterEpisode &&
          v.position >= v.duration - const Duration(milliseconds: 500) &&
          v.isPlaying) {
        unawaited(_pauseForSleep());
      }
    }

    unawaited(_syncMediaNotification());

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
