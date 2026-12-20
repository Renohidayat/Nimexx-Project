import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../../service/device_platform_service.dart';
import '../../service/intro_skip_service.dart';
import '../../service/watch_party_service.dart';
import '../../service/watch_party_voice_service.dart';
import 'watch_party_fullscreen_overlay.dart';

/// Unified interactive overlay mounted on both inline and fullscreen Chewie routes.
/// Provides gesture brightness/volume, interactive fullscreen sliders, automatic
/// Skip Intro/Outro positioning that never overlaps Chewie's fullscreen icon,
/// Danmaku, and toggleable Fullscreen Watch Party Chat + Open Voice.
class PlayerOverlayShell extends StatefulWidget {
  final Widget child;
  final VideoPlayerController videoController;
  final bool isFullScreen;
  final String animeTitle;
  final String animeEndpoint;
  final String episodeId;
  final String episodeTitle;
  final ValueListenable<EpisodeSkipTimes?> skipTimesListenable;
  final ValueListenable<bool> skipDismissedListenable;
  final ValueListenable<int?> autoNextCountdownListenable;
  final bool danmakuEnabled;
  final Widget Function(BuildContext context, Duration position)?
      danmakuLayerBuilder;
  final VoidCallback onCancelAutoNext;
  final VoidCallback? onNextEpisodeNow;
  final VoidCallback onDismissSkipPill;
  final Future<void> Function(SkipSegment? exactSegment, int fallbackDeltaSec)
      onSkipSegment;

  const PlayerOverlayShell({
    super.key,
    required this.child,
    required this.videoController,
    required this.isFullScreen,
    required this.animeTitle,
    required this.animeEndpoint,
    required this.episodeId,
    required this.episodeTitle,
    required this.skipTimesListenable,
    required this.skipDismissedListenable,
    required this.autoNextCountdownListenable,
    required this.danmakuEnabled,
    this.danmakuLayerBuilder,
    required this.onCancelAutoNext,
    this.onNextEpisodeNow,
    required this.onDismissSkipPill,
    required this.onSkipSegment,
  });

  @override
  State<PlayerOverlayShell> createState() => _PlayerOverlayShellState();
}

class _PlayerOverlayShellState extends State<PlayerOverlayShell> {
  static const Color _primaryOrange = Color(0xFFE54B3C);

  double _brightness = 0.5;
  double _volume = 0.5;
  double _lastSentBrightness = -1.0;
  double _lastSentVolume = -1.0;
  bool _draggingLeftSide = false;

  bool _isBoosted2x = false;
  double _speedBeforeBoost = 1.0;

  Timer? _hudTimer;
  IconData? _hudIcon;
  String? _hudLabel;
  double? _hudProgress;

  // Fullscreen UI states
  Timer? _fsBarTimer;
  bool _fsBarVisible = true;
  bool _brightnessSliderOpen = false;
  bool _volumeSliderOpen = false;
  bool _chatDrawerOpen = false;
  bool _fsCornerHiddenByUser = false;
  bool _screenLocked = false;
  int _seenMessageCount = 0;

  @override
  void initState() {
    super.initState();
    _seenMessageCount = WatchPartyService.instance.messages.length;
    unawaited(_syncHardwareLevels());
    if (widget.isFullScreen) {
      _scheduleFsBarHide();
    }
  }

  @override
  void didUpdateWidget(covariant PlayerOverlayShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isFullScreen && !oldWidget.isFullScreen) {
      unawaited(_syncHardwareLevels());
      _scheduleFsBarHide();
    }
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    _fsBarTimer?.cancel();
    super.dispose();
  }

  Future<void> _syncHardwareLevels() async {
    final results = await Future.wait<double>([
      DevicePlatformService.instance.getScreenBrightness(),
      DevicePlatformService.instance.getMediaVolume(),
    ]);
    if (!mounted) return;
    setState(() {
      _brightness = results[0];
      _volume = results[1];
    });
  }

  void _scheduleFsBarHide() {
    _fsBarTimer?.cancel();
    if (!widget.isFullScreen) return;
    _fsBarTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      if (_brightnessSliderOpen || _volumeSliderOpen) return;
      setState(() => _fsBarVisible = false);
    });
  }

  void _onUserInteraction() {
    if (!widget.isFullScreen || _screenLocked) return;
    if (!_fsBarVisible || _fsCornerHiddenByUser) {
      setState(() {
        _fsBarVisible = true;
        _fsCornerHiddenByUser = false;
      });
    }
    _scheduleFsBarHide();
  }

  void _showGestureHud(IconData icon, String label, {double? progress}) {
    _hudTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _hudIcon = icon;
      _hudLabel = label;
      _hudProgress = progress;
    });
    _hudTimer = Timer(const Duration(milliseconds: 950), () {
      if (mounted) {
        setState(() {
          _hudIcon = null;
          _hudLabel = null;
          _hudProgress = null;
        });
      }
    });
  }

  Future<void> _applyBrightness(double value, {bool force = false}) async {
    final clamped = value.clamp(0.03, 1.0);
    setState(() => _brightness = clamped);
    if (force || (_lastSentBrightness - clamped).abs() >= 0.015) {
      _lastSentBrightness = clamped;
      unawaited(DevicePlatformService.instance.setScreenBrightness(clamped));
    }
    _showGestureHud(
      Icons.brightness_6_rounded,
      'Cerah ${(clamped * 100).round()}%',
      progress: clamped,
    );
  }

  Future<void> _applyVolume(double value, {bool force = false}) async {
    final clamped = value.clamp(0.0, 1.0);
    setState(() => _volume = clamped);
    if (force || (_lastSentVolume - clamped).abs() >= 0.02 || clamped == 0.0) {
      _lastSentVolume = clamped;
      unawaited(DevicePlatformService.instance.setMediaVolume(clamped));
    }
    _showGestureHud(
      clamped <= 0.02 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
      'Volume ${(clamped * 100).round()}%',
      progress: clamped,
    );
  }

  Future<void> _handleDoubleTapSeek(
    TapDownDetails details,
    double boxWidth,
  ) async {
    if (_screenLocked) return;
    final vc = widget.videoController;
    if (!vc.value.isInitialized) return;
    final bool isRight = details.localPosition.dx >= boxWidth / 2;
    final delta = Duration(seconds: isRight ? 10 : -10);
    var target = vc.value.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    final dur = vc.value.duration;
    if (dur > Duration.zero && target > dur) target = dur;
    await vc.seekTo(target);
    _showGestureHud(
      isRight ? Icons.forward_10_rounded : Icons.replay_10_rounded,
      isRight ? '+10 detik' : '-10 detik',
    );
  }

  Future<void> _startHold2xSpeed() async {
    if (_screenLocked) return;
    final vc = widget.videoController;
    if (!vc.value.isInitialized || _isBoosted2x) return;
    _speedBeforeBoost = vc.value.playbackSpeed;
    await vc.setPlaybackSpeed(2.0);
    if (mounted) setState(() => _isBoosted2x = true);
  }

  Future<void> _endHold2xSpeed() async {
    if (!_isBoosted2x) return;
    final vc = widget.videoController;
    if (vc.value.isInitialized) {
      await vc.setPlaybackSpeed(_speedBeforeBoost);
    }
    if (mounted) setState(() => _isBoosted2x = false);
  }

  String _formatShort(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final boxWidth = constraints.maxWidth > 0 ? constraints.maxWidth : 360.0;
        final boxHeight =
            constraints.maxHeight > 0 ? constraints.maxHeight : 202.0;
        TapDownDetails? lastTapDown;
        bool dragIgnored = false;
        final drawerWidth =
            math.min(340.0, math.max(255.0, boxWidth * 0.42));

        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _onUserInteraction(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Interactive video canvas only: kept separate from UI buttons so
              // overlay controls respond instantaneously without waiting 300ms
              // for double-tap disambiguation.
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onDoubleTapDown: (details) => lastTapDown = details,
                onDoubleTap: () {
                  if (!_screenLocked && lastTapDown != null) {
                    unawaited(_handleDoubleTapSeek(lastTapDown!, boxWidth));
                  }
                },
                onLongPressStart: (_) => unawaited(_startHold2xSpeed()),
                onLongPressEnd: (_) => unawaited(_endHold2xSpeed()),
                onLongPressCancel: () => unawaited(_endHold2xSpeed()),
                onVerticalDragStart: (details) async {
                  // Avoid interfering with lock mode or bottom seekbar scrubbing
                  if (_screenLocked ||
                      details.localPosition.dy > boxHeight - 72.0) {
                    dragIgnored = true;
                    return;
                  }
                  dragIgnored = false;
                  _draggingLeftSide = details.localPosition.dx < boxWidth / 2;
                  if (_draggingLeftSide) {
                    _brightness = await DevicePlatformService.instance
                        .getScreenBrightness();
                  } else {
                    _volume =
                        await DevicePlatformService.instance.getMediaVolume();
                  }
                },
                onVerticalDragUpdate: (details) {
                  if (dragIgnored || _screenLocked) return;
                  final sweepPx = math.max(150.0, boxHeight * 0.65);
                  final delta = -(details.delta.dy / sweepPx);
                  if (_draggingLeftSide) {
                    unawaited(_applyBrightness(_brightness + delta));
                  } else {
                    unawaited(_applyVolume(_volume + delta));
                  }
                },
                onVerticalDragEnd: (_) {
                  if (dragIgnored || _screenLocked) return;
                  if (_draggingLeftSide) {
                    unawaited(_applyBrightness(_brightness, force: true));
                  } else {
                    unawaited(_applyVolume(_volume, force: true));
                  }
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    IgnorePointer(
                      ignoring: _screenLocked,
                      child: widget.child,
                    ),
                    if (widget.danmakuEnabled &&
                        widget.danmakuLayerBuilder != null)
                      ValueListenableBuilder<VideoPlayerValue>(
                        valueListenable: widget.videoController,
                        builder: (ctx, value, _) {
                          return IgnorePointer(
                            child: widget.danmakuLayerBuilder!(
                              ctx,
                              value.position,
                            ),
                          );
                        },
                      ),
                    ValueListenableBuilder<VideoPlayerValue>(
                      valueListenable: widget.videoController,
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
                                  color: _primaryOrange,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              _buildInlineOrFullscreenPartyLayer(boxWidth),
              if (_isBoosted2x)
                Positioned(
                  top: widget.isFullScreen ? 52 : 12,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: _primaryOrange.withValues(alpha: 0.7),
                          ),
                        ),
                        child: const Text(
                          '⚡ Kecepatan 2.0x',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_hudLabel != null && _hudIcon != null)
                Center(
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_hudIcon, color: _primaryOrange, size: 22),
                          const SizedBox(height: 6),
                          Text(
                            _hudLabel!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (_hudProgress != null) ...[
                            const SizedBox(height: 6),
                            SizedBox(
                              width: 88,
                              child: LinearProgressIndicator(
                                value: _hudProgress,
                                minHeight: 4,
                                backgroundColor: Colors.white24,
                                color: _primaryOrange,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              _buildSkipAndAutoNextPills(
                rightOffset: widget.isFullScreen && _chatDrawerOpen
                    ? drawerWidth + 14
                    : 12,
              ),
              if (widget.isFullScreen && !_screenLocked) ...[
                _buildFullScreenTopUtilityBar(
                  context,
                  rightOffset: _chatDrawerOpen ? drawerWidth + 8 : 52,
                ),
                if (_brightnessSliderOpen)
                  _buildLeftBrightnessPanel(boxHeight: boxHeight),
                if (_volumeSliderOpen)
                  _buildRightVolumePanel(
                    rightOffset: _chatDrawerOpen ? drawerWidth + 14 : 16,
                    boxHeight: boxHeight,
                  ),
                if (_chatDrawerOpen)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: 0,
                    child: WatchPartyFullscreenDrawer(
                      animeTitle: widget.animeTitle,
                      animeEndpoint: widget.animeEndpoint,
                      episodeId: widget.episodeId,
                      episodeTitle: widget.episodeTitle,
                      onClose: () {
                        setState(() {
                          _chatDrawerOpen = false;
                          _seenMessageCount =
                              WatchPartyService.instance.messages.length;
                        });
                        _scheduleFsBarHide();
                      },
                    ),
                  ),
              ],
              if (widget.isFullScreen && _screenLocked) _buildLockedPill(),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInlineOrFullscreenPartyLayer(double boxWidth) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        WatchPartyService.instance,
        WatchPartyVoiceService.instance,
      ]),
      builder: (ctx, _) {
        final party = WatchPartyService.instance.room;
        final msgs = WatchPartyService.instance.messages;
        final voice = WatchPartyVoiceService.instance;

        if (_chatDrawerOpen) {
          _seenMessageCount = msgs.length;
        }
        final unreadCount = party == null
            ? 0
            : math.max(0, msgs.length - _seenMessageCount);

        if (widget.isFullScreen) {
          // Subtle floating corner pill when fullscreen HUD faded so Nobar
          // Chat & Voice remain 1-tap toggleable (and hideable with 1 tap).
          if (party != null &&
              !_chatDrawerOpen &&
              !_fsBarVisible &&
              !_fsCornerHiddenByUser &&
              !_screenLocked) {
            return Positioned(
              top: 12,
              left: 14,
              child: SafeArea(
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.56),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: () {
                            setState(() {
                              _chatDrawerOpen = true;
                              _seenMessageCount = msgs.length;
                            });
                          },
                          borderRadius: BorderRadius.circular(999),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.chat_bubble_rounded,
                                color: _primaryOrange,
                                size: 14,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                unreadCount > 0
                                    ? 'Chat ($unreadCount)'
                                    : 'Nobar ${party.roomId}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () async {
                            if (voice.isVoiceJoined) {
                              await voice.toggleMicMute();
                            } else {
                              final ok =
                                  await voice.joinVoice(roomId: party.roomId);
                              if (!ok &&
                                  ctx.mounted &&
                                  voice.lastError != null &&
                                  voice.lastError!.isNotEmpty) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(
                                    content: Text(voice.lastError!),
                                    duration: const Duration(seconds: 4),
                                  ),
                                );
                              }
                            }
                          },
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: voice.isVoiceJoined
                                  ? (voice.hasFailedPeer
                                      ? Colors.redAccent.withValues(alpha: 0.3)
                                      : (voice.isMicMuted ||
                                              voice.isConnectingPeers)
                                          ? Colors.amber.withValues(alpha: 0.25)
                                          : Colors.green.withValues(alpha: 0.3))
                                  : Colors.white.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Icon(
                              voice.isVoiceJoined
                                  ? (voice.hasFailedPeer
                                      ? Icons.error_outline_rounded
                                      : voice.isMicMuted
                                          ? Icons.mic_off_rounded
                                          : Icons.mic_rounded)
                                  : Icons.headset_mic_rounded,
                              size: 13,
                              color: voice.isVoiceJoined
                                  ? (voice.hasFailedPeer
                                      ? Colors.redAccent
                                      : (voice.isMicMuted ||
                                              voice.isConnectingPeers)
                                          ? Colors.amber
                                          : Colors.greenAccent)
                                  : Colors.white70,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () => setState(() {
                            _fsCornerHiddenByUser = true;
                            _fsBarVisible = false;
                            _fsBarTimer?.cancel();
                          }),
                          borderRadius: BorderRadius.circular(999),
                          child: const Padding(
                            padding: EdgeInsets.all(2),
                            child: Icon(
                              Icons.visibility_off_rounded,
                              size: 13,
                              color: Colors.white54,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }
          return const SizedBox.shrink();
        }

        // Inline (portrait/embedded) mode: show compact recent messages above
        // Chewie's 72px bottom bar so it never collides with play timestamp.
        if (party == null) return const SizedBox.shrink();
        final recent = msgs.length > 2 ? msgs.sublist(msgs.length - 2) : msgs;
        return Positioned(
          left: 10,
          bottom: 78,
          child: IgnorePointer(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: math.min(240.0, boxWidth * 0.62)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: _primaryOrange.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Party ${party.roomId} • ${party.participants.length}${voice.isVoiceJoined ? ' • 🎙️' : ''}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  for (final m in recent)
                    Container(
                      margin: const EdgeInsets.only(top: 3),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.56),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${m.senderName}: ${m.text}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFullScreenTopUtilityBar(
    BuildContext context, {
    required double rightOffset,
  }) {
    final visible = _fsBarVisible || _brightnessSliderOpen || _volumeSliderOpen;
    return Positioned(
      top: 6,
      left: 10,
      right: rightOffset,
      child: SafeArea(
        bottom: false,
        child: IgnorePointer(
          ignoring: !visible,
          child: AnimatedOpacity(
            opacity: visible ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 200),
            child: ListenableBuilder(
              listenable: Listenable.merge([
                WatchPartyService.instance,
                WatchPartyVoiceService.instance,
              ]),
              builder: (_, __) {
                final party = WatchPartyService.instance.room;
                final msgs = WatchPartyService.instance.messages;
                final unread = party == null
                    ? 0
                    : math.max(0, msgs.length - _seenMessageCount);
                final voice = WatchPartyVoiceService.instance;

                return Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${widget.animeTitle} • ${widget.episodeTitle}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _fsBarPill(
                            icon: Icons.brightness_6_rounded,
                            label: '${(_brightness * 100).round()}%',
                            active: _brightnessSliderOpen,
                            onTap: () {
                              setState(() {
                                _brightnessSliderOpen = !_brightnessSliderOpen;
                                _volumeSliderOpen = false;
                                _fsBarVisible = true;
                              });
                              _scheduleFsBarHide();
                            },
                          ),
                          const SizedBox(width: 6),
                          _fsBarPill(
                            icon: _volume <= 0.02
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            label: '${(_volume * 100).round()}%',
                            active: _volumeSliderOpen,
                            onTap: () {
                              setState(() {
                                _volumeSliderOpen = !_volumeSliderOpen;
                                _brightnessSliderOpen = false;
                                _fsBarVisible = true;
                              });
                              _scheduleFsBarHide();
                            },
                          ),
                          const SizedBox(width: 6),
                          _fsBarPill(
                            icon: _chatDrawerOpen
                                ? Icons.chat_bubble_rounded
                                : Icons.forum_rounded,
                            label: party == null
                                ? 'Nobar'
                                : (unread > 0
                                    ? 'Chat ($unread)'
                                    : 'Chat'),
                            active: _chatDrawerOpen || party != null,
                            highlightColor: unread > 0 ? _primaryOrange : null,
                            onTap: () {
                              setState(() {
                                _chatDrawerOpen = !_chatDrawerOpen;
                                _brightnessSliderOpen = false;
                                _volumeSliderOpen = false;
                                if (_chatDrawerOpen) {
                                  _seenMessageCount = msgs.length;
                                }
                              });
                              _scheduleFsBarHide();
                            },
                          ),
                          if (party != null) ...[
                            const SizedBox(width: 6),
                            _fsBarPill(
                              icon: voice.isVoiceJoined
                                  ? (voice.hasFailedPeer
                                      ? Icons.error_outline_rounded
                                      : voice.isMicMuted
                                          ? Icons.mic_off_rounded
                                          : Icons.mic_rounded)
                                  : Icons.headset_mic_rounded,
                              label: voice.isVoiceJoined
                                  ? (voice.hasFailedPeer
                                      ? 'Gagal'
                                      : voice.isConnectingPeers
                                          ? 'Sambung...'
                                          : voice.isMicMuted
                                              ? 'Bisu'
                                              : 'Mic On')
                                  : 'Voice',
                              active: voice.isVoiceJoined,
                              highlightColor: voice.isVoiceJoined
                                  ? (voice.hasFailedPeer
                                      ? Colors.redAccent
                                      : (voice.isMicMuted ||
                                              voice.isConnectingPeers)
                                          ? Colors.amber
                                          : Colors.greenAccent)
                                  : null,
                              onTap: () async {
                                if (voice.isVoiceJoined) {
                                  await voice.toggleMicMute();
                                } else {
                                  final ok = await voice.joinVoice(
                                    roomId: party.roomId,
                                  );
                                  if (!ok &&
                                      context.mounted &&
                                      voice.lastError != null &&
                                      voice.lastError!.isNotEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(voice.lastError!),
                                        duration: const Duration(seconds: 4),
                                      ),
                                    );
                                  }
                                }
                                _scheduleFsBarHide();
                              },
                            ),
                          ],
                          const SizedBox(width: 6),
                          _fsBarPill(
                            icon: Icons.lock_open_rounded,
                            label: '',
                            onTap: () {
                              setState(() {
                                _screenLocked = true;
                                _brightnessSliderOpen = false;
                                _volumeSliderOpen = false;
                                _chatDrawerOpen = false;
                              });
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _fsBarPill({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
    Color? highlightColor,
  }) {
    final accent = highlightColor ?? _primaryOrange;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: label.isEmpty ? 8 : 10,
            vertical: 5,
          ),
          decoration: BoxDecoration(
            color: active
                ? accent.withValues(alpha: 0.24)
                : Colors.black.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active
                  ? accent.withValues(alpha: 0.8)
                  : Colors.white.withValues(alpha: 0.16),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: active ? accent : Colors.white),
              if (label.isNotEmpty) ...[
                const SizedBox(width: 4),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLeftBrightnessPanel({required double boxHeight}) {
    return Positioned(
      left: 16,
      top: 0,
      bottom: 0,
      child: Center(
        child: _buildVerticalSliderCard(
          boxHeight: boxHeight,
          icon: Icons.brightness_6_rounded,
          title: 'Cerah',
          percent: (_brightness * 100).round(),
          value: _brightness,
          min: 0.03,
          max: 1.0,
          onChanged: (v) => unawaited(_applyBrightness(v)),
          onChangeEnd: (v) => unawaited(_applyBrightness(v, force: true)),
          secondaryLabel: 'Auto',
          onSecondaryTap: () async {
            await DevicePlatformService.instance.resetScreenBrightness();
            final sys = await DevicePlatformService.instance.getScreenBrightness();
            if (mounted) {
              setState(() {
                _brightness = sys;
                _brightnessSliderOpen = false;
              });
            }
          },
          onClose: () {
            setState(() => _brightnessSliderOpen = false);
            _scheduleFsBarHide();
          },
        ),
      ),
    );
  }

  Widget _buildRightVolumePanel({
    required double rightOffset,
    required double boxHeight,
  }) {
    return Positioned(
      right: rightOffset,
      top: 0,
      bottom: 0,
      child: Center(
        child: _buildVerticalSliderCard(
          boxHeight: boxHeight,
          icon: _volume <= 0.02
              ? Icons.volume_off_rounded
              : Icons.volume_up_rounded,
          title: 'Volume',
          percent: (_volume * 100).round(),
          value: _volume,
          min: 0.0,
          max: 1.0,
          onChanged: (v) => unawaited(_applyVolume(v)),
          onChangeEnd: (v) => unawaited(_applyVolume(v, force: true)),
          secondaryLabel: _volume <= 0.02 ? 'Bunyi' : 'Bisu',
          onSecondaryTap: () {
            final next = _volume <= 0.02 ? 0.5 : 0.0;
            unawaited(_applyVolume(next, force: true));
          },
          onClose: () {
            setState(() => _volumeSliderOpen = false);
            _scheduleFsBarHide();
          },
        ),
      ),
    );
  }

  Widget _buildVerticalSliderCard({
    required double boxHeight,
    required IconData icon,
    required String title,
    required int percent,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
    required String secondaryLabel,
    required VoidCallback onSecondaryTap,
    required VoidCallback onClose,
  }) {
    final sliderH = math.max(72.0, math.min(128.0, boxHeight - 150.0));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: math.max(140.0, boxHeight - 24.0),
        ),
        child: SingleChildScrollView(
          child: Container(
            width: 58,
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            decoration: BoxDecoration(
              color: const Color(0xE610131C),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: _primaryOrange, size: 18),
                const SizedBox(height: 2),
                Text(
                  '$percent%',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(
                  height: sliderH,
                  child: RotatedBox(
                    quarterTurns: 3,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: _primaryOrange,
                        inactiveTrackColor: Colors.white24,
                        thumbColor: Colors.white,
                        overlayColor: _primaryOrange.withValues(alpha: 0.2),
                        trackHeight: 4,
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 7),
                      ),
                      child: Slider(
                        value: value.clamp(min, max),
                        min: min,
                        max: max,
                        onChanged: onChanged,
                        onChangeEnd: onChangeEnd,
                      ),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onSecondaryTap,
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    secondaryLabel,
                    style: const TextStyle(
                      color: _primaryOrange,
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                InkWell(
                  onTap: onClose,
                  borderRadius: BorderRadius.circular(999),
                  child: const Padding(
                    padding: EdgeInsets.all(3),
                    child:
                        Icon(Icons.close_rounded, color: Colors.white60, size: 15),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLockedPill() {
    return Positioned(
      left: 14,
      top: 14,
      child: SafeArea(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              setState(() {
                _screenLocked = false;
                _fsBarVisible = true;
              });
              _scheduleFsBarHide();
            },
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: _primaryOrange.withValues(alpha: 0.75),
                ),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_rounded, color: _primaryOrange, size: 15),
                  SizedBox(width: 5),
                  Text(
                    'Layar Terkunci • Ketuk untuk Buka',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSkipAndAutoNextPills({required double rightOffset}) {
    // Bottom offset clears Chewie's 72px inline bar (where Icons.fullscreen
    // lives) cleanly without ever covering it.
    final bottomOffset = widget.isFullScreen ? 94.0 : 80.0;

    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.videoController,
        widget.skipTimesListenable,
        widget.skipDismissedListenable,
        widget.autoNextCountdownListenable,
      ]),
      builder: (_, __) {
        final countdown = widget.autoNextCountdownListenable.value;
        if (countdown != null) {
          return Positioned(
            right: rightOffset,
            bottom: bottomOffset,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xEE131620),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _primaryOrange.withValues(alpha: 0.8),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Episode Berikutnya (${countdown}d)',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: widget.onCancelAutoNext,
                    child: const Text(
                      'Batal',
                      style: TextStyle(color: Colors.white60, fontSize: 11),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: widget.onNextEpisodeNow,
                    child: const Text(
                      'Putar',
                      style: TextStyle(
                        color: _primaryOrange,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        if (_screenLocked || widget.skipDismissedListenable.value) {
          return const SizedBox.shrink();
        }

        final v = widget.videoController.value;
        if (!v.isInitialized || v.duration <= const Duration(seconds: 40)) {
          return const SizedBox.shrink();
        }

        final skipTimes = widget.skipTimesListenable.value;

        SkipSegment? activeSeg;
        if (skipTimes?.hasExactIntro == true &&
            skipTimes!.intro!.isActiveAt(v.position) &&
            skipTimes.intro!.end <= v.duration + const Duration(seconds: 5)) {
          activeSeg = skipTimes.intro;
        } else if (skipTimes?.hasExactOutro == true &&
            skipTimes!.outro!.isActiveAt(v.position) &&
            skipTimes.outro!.end <= v.duration + const Duration(seconds: 8)) {
          activeSeg = skipTimes.outro;
        }

        // Only pop up the floating Skip button when an actual OP/ED interval is
        // detected around the current position — never blindly pop up at 0:00.
        if (activeSeg == null) {
          return const SizedBox.shrink();
        }

        final String label = activeSeg.type == SkipSegmentType.outro
            ? 'Lewati Outro • ${_formatShort(activeSeg.end)}'
            : 'Lewati Intro • ${_formatShort(activeSeg.end)}';
        final int deltaSec = activeSeg.length.inSeconds > 0
            ? activeSeg.length.inSeconds
            : (skipTimes?.learnedIntroDurationSec ?? 85);

        return Positioned(
          right: rightOffset,
          bottom: bottomOffset,
          child: Material(
            color: Colors.transparent,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.86),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: _primaryOrange.withValues(alpha: 0.85),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: () =>
                        unawaited(widget.onSkipSegment(activeSeg, deltaSec)),
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(999),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.fast_forward_rounded,
                            color: _primaryOrange,
                            size: 15,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Container(width: 1, height: 16, color: Colors.white24),
                  InkWell(
                    onTap: widget.onDismissSkipPill,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(999),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.fromLTRB(6, 6, 9, 6),
                      child: Icon(
                        Icons.close_rounded,
                        color: Colors.white54,
                        size: 14,
                      ),
                    ),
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
