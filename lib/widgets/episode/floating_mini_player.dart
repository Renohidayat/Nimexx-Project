import 'dart:async';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../../pages/episode_page.dart';
import '../../service/active_player_service.dart';
import '../../service/cast_relay_service.dart';
import '../../service/messaging_service.dart';
import '../../theme/nimexx_theme.dart';

/// Persistent YouTube-style floating mini-player (and active Cast remote bar)
/// rendered cleanly above Navigator routes inside `MaterialApp.builder`.
class FloatingMiniPlayerOverlay extends StatefulWidget {
  const FloatingMiniPlayerOverlay({super.key});

  @override
  State<FloatingMiniPlayerOverlay> createState() =>
      _FloatingMiniPlayerOverlayState();
}

class _FloatingMiniPlayerOverlayState extends State<FloatingMiniPlayerOverlay> {
  final ActivePlayerService _playerService = ActivePlayerService.instance;
  final CastRelayService _castService = CastRelayService.instance;

  Offset? _dragOffset;
  double _dismissDragX = 0;
  bool _isDraggingFree = false;
  bool _isOpeningPage = false;

  @override
  void initState() {
    super.initState();
    _playerService.addListener(_onStateChanged);
    _castService.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    _playerService.removeListener(_onStateChanged);
    _castService.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  void _openFullEpisodePage() {
    if (_isOpeningPage || !_playerService.shouldShowFloatingMiniPlayer) return;
    final epId = _playerService.episodeId;
    if (epId.isEmpty) return;

    final nav = MessagingService.navigatorKey.currentState;
    if (nav == null) return;

    _isOpeningPage = true;
    _playerService.attachToPage();
    nav
        .push(
          MaterialPageRoute<void>(
            builder: (_) => EpisodePage(
              endpoint: epId,
              episodeTitle: _playerService.episodeTitle,
              animeTitle: _playerService.animeTitle,
              thumbUrl: _playerService.thumbUrl,
              animeEndpoint: _playerService.animeEndpoint.isNotEmpty
                  ? _playerService.animeEndpoint
                  : null,
            ),
          ),
        )
        .whenComplete(() {
          _isOpeningPage = false;
        });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isOpeningPage = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool showVideoMini = _playerService.shouldShowFloatingMiniPlayer;
    final castState = _castService.state;
    final bool showCastBar = !showVideoMini &&
        !_playerService.isAttachedToPage &&
        castState.isAnyCastActive;

    if (!showVideoMini && !showCastBar) {
      return const SizedBox.shrink();
    }

    final media = MediaQuery.of(context);
    final size = media.size;
    final bottomInset = media.padding.bottom;

    if (showCastBar) {
      return Positioned(
        left: 14,
        right: 14,
        bottom: bottomInset + 84,
        child: _buildCastRemoteBar(castState),
      );
    }

    final vc = _playerService.controller!;
    final bool isCompactLandscape = size.width > 560;
    final double cardWidth =
        isCompactLandscape ? 300 : (size.width - 24).clamp(240, 390);
    const double cardHeight = 76;

    const double minX = 12;
    final double maxX = (size.width - cardWidth - 12).clamp(minX, size.width);
    final double minY = media.padding.top + 12;
    final double maxY = (size.height - cardHeight - bottomInset - 82).clamp(
      minY,
      size.height,
    );

    final Offset effectivePos = _dragOffset != null
        ? Offset(
            _dragOffset!.dx.clamp(minX, maxX),
            _dragOffset!.dy.clamp(minY, maxY),
          )
        : Offset((size.width - cardWidth) / 2, maxY);

    return Positioned(
      left: effectivePos.dx + _dismissDragX,
      top: effectivePos.dy,
      width: cardWidth,
      child: AnimatedOpacity(
        duration: NimexxTokens.animFast,
        opacity: (1 - (_dismissDragX.abs() / 160)).clamp(0.35, 1.0),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (details) {
            _isDraggingFree = _dragOffset != null;
          },
          onPanUpdate: (details) {
            setState(() {
              if (!_isDraggingFree &&
                  _dragOffset == null &&
                  details.delta.dx.abs() > details.delta.dy.abs() * 1.4 &&
                  details.delta.dy.abs() < 3.0) {
                _dismissDragX += details.delta.dx;
              } else {
                _isDraggingFree = true;
                _dismissDragX = 0;
                final cur = _dragOffset ?? effectivePos;
                _dragOffset = Offset(
                  (cur.dx + details.delta.dx).clamp(minX, maxX),
                  (cur.dy + details.delta.dy).clamp(minY, maxY),
                );
              }
            });
          },
          onPanEnd: (details) {
            final vx = details.velocity.pixelsPerSecond.dx.abs();
            if (!_isDraggingFree && (_dismissDragX.abs() > 90 || vx > 650)) {
              unawaited(_playerService.stopAndDispose());
            }
            if (mounted) {
              setState(() {
                _dismissDragX = 0;
                _isDraggingFree = false;
              });
            }
          },
          onTap: _openFullEpisodePage,
          child: Material(
            color: Colors.transparent,
            child: Container(
              height: cardHeight,
              decoration: BoxDecoration(
                color: NimexxColors.surfaceElevated.withValues(alpha: 0.96),
                borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.14),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.52),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        // Live miniature video surface (no Tooltip/Overlay needed)
                        SizedBox(
                          width: 122,
                          height: double.infinity,
                          child: ColoredBox(
                            color: Colors.black,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Center(
                                  child: AspectRatio(
                                    aspectRatio: vc.value.aspectRatio > 0
                                        ? vc.value.aspectRatio
                                        : 16 / 9,
                                    child: VideoPlayer(vc),
                                  ),
                                ),
                                ValueListenableBuilder<VideoPlayerValue>(
                                  valueListenable: vc,
                                  builder: (_, value, __) {
                                    if (!value.isBuffering || !value.isPlaying) {
                                      return const SizedBox.shrink();
                                    }
                                    return const ColoredBox(
                                      color: Colors.black38,
                                      child: Center(
                                        child: SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: NimexxColors.accentBright,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _playerService.animeTitle.isNotEmpty
                                    ? _playerService.animeTitle
                                    : 'Sedang Diputar',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: NimexxColors.textPrimary,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _playerService.episodeTitle.isNotEmpty
                                    ? _playerService.episodeTitle
                                    : 'Ketuk untuk perbesar',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: NimexxColors.textSecondary,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // NOTE: Avoid `tooltip:` on IconButtons rendered inside
                        // `MaterialApp.builder` because no Navigator `Overlay` sits above it.
                        ValueListenableBuilder<VideoPlayerValue>(
                          valueListenable: vc,
                          builder: (_, val, __) {
                            return Semantics(
                              button: true,
                              label: val.isPlaying ? 'Jeda' : 'Putar',
                              child: IconButton(
                                onPressed: _playerService.togglePlayPause,
                                iconSize: 22,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints.tightFor(
                                  width: 34,
                                  height: 34,
                                ),
                                color: NimexxColors.textPrimary,
                                icon: Icon(
                                  val.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                ),
                              ),
                            );
                          },
                        ),
                        Semantics(
                          button: true,
                          label: 'Perbesar',
                          child: IconButton(
                            onPressed: _openFullEpisodePage,
                            iconSize: 18,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 32,
                              height: 32,
                            ),
                            color: NimexxColors.textSecondary,
                            icon: const Icon(Icons.open_in_full_rounded),
                          ),
                        ),
                        Semantics(
                          button: true,
                          label: 'Tutup pemutar',
                          child: IconButton(
                            onPressed: () =>
                                unawaited(_playerService.stopAndDispose()),
                            iconSize: 19,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 34,
                              height: 34,
                            ),
                            color: NimexxColors.textSecondary,
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                    ),
                  ),
                  ValueListenableBuilder<VideoPlayerValue>(
                    valueListenable: vc,
                    builder: (_, val, __) {
                      final durMs = val.duration.inMilliseconds;
                      final posMs = val.position.inMilliseconds;
                      final double progress = durMs > 0
                          ? (posMs / durMs).clamp(0.0, 1.0)
                          : 0.0;
                      return LinearProgressIndicator(
                        value: progress,
                        minHeight: 2.5,
                        backgroundColor: Colors.white.withValues(alpha: 0.08),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          NimexxColors.accentBright,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCastRemoteBar(CastRelayState castState) {
    final String targetLabel = castState.connectedNativeDevice != null
        ? 'Cast • ${castState.connectedNativeDevice!.name}'
        : (castState.viewerCount > 0
            ? 'TV/PC Browser (${castState.viewerLabel ?? '${castState.viewerCount} terhubung'})'
            : 'Berbagi Layar Aktif');

    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: NimexxColors.surfaceElevated.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
          border: Border.all(
            color: NimexxColors.accentBright.withValues(alpha: 0.45),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            const Icon(
              Icons.cast_connected_rounded,
              color: NimexxColors.accentBright,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    targetLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: NimexxColors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    _playerService.episodeTitle.isNotEmpty
                        ? _playerService.episodeTitle
                        : 'Ketuk kontrol untuk jeda / putar',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: NimexxColors.textSecondary,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
            Semantics(
              button: true,
              label: castState.isPlayingRemote ? 'Jeda TV/PC' : 'Putar TV/PC',
              child: IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                onPressed: () {
                  if (castState.isPlayingRemote) {
                    unawaited(_castService.remotePause());
                  } else {
                    unawaited(_castService.remotePlay());
                  }
                },
                icon: Icon(
                  castState.isPlayingRemote
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: NimexxColors.textPrimary,
                ),
              ),
            ),
            Semantics(
              button: true,
              label: 'Putuskan Cast',
              child: IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                onPressed: () => unawaited(_castService.disconnectAll()),
                icon: const Icon(
                  Icons.close_rounded,
                  color: NimexxColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
