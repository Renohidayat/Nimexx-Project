// pages/episode_page.dart (Refactored Version)
import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb, SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../model/episode_detail.dart';
import '../model/anime_detail.dart';
import '../service/active_player_service.dart';
import '../service/anime_service.dart';
import '../service/cast_relay_service.dart';
import '../widgets/web_app_bar.dart';
import '../widgets/footer_widget.dart';
import '../service/history_service.dart';
import '../service/comment_service.dart';
import '../service/notification_service.dart';
import '../service/rank_service.dart';
import 'package:firebase_auth/firebase_auth.dart';

// Import modular widgets
import '../widgets/episode/cast_control_sheet.dart';
import '../widgets/episode/modern_episode_header.dart';
import '../widgets/episode/modern_video_player.dart';
import '../widgets/episode/modern_quality_section.dart';
import '../widgets/episode/modern_episode_list.dart';
import '../widgets/episode/modern_loading_screens.dart';
import '../widgets/episode/modern_snackbar_helper.dart';
import '../widgets/episode/modern_comment_section_wrapper.dart';

class EpisodePage extends StatefulWidget {
  final String endpoint;
  final String episodeTitle;
  final String animeTitle;
  final String thumbUrl;
  final String? highlightCommentId;
  final String? animeEndpoint;

  const EpisodePage({
    super.key,
    required this.endpoint,
    required this.episodeTitle,
    required this.animeTitle,
    required this.thumbUrl,
    this.highlightCommentId,
    this.animeEndpoint,
  });

  @override
  State<EpisodePage> createState() => _EpisodePageState();
}

class _EpisodePageState extends State<EpisodePage>
    with SingleTickerProviderStateMixin {
  late Future<EpisodeDetail> _episodeDetail;
  Future<AnimeDetail>? _animeDetail;
  StreamLink? _selectedStream;
  StreamLink? _activeStream;
  int _selectionNonce = 0;
  String? _resolvedAnimeEndpoint;
  String? _highlightCommentId;
  late final CommentService _commentService;
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  final ScrollController _scrollController = ScrollController();
  bool _isFetchingStream = false;
  bool _hasRecordedWatch = false;
  bool _isSwitchingEpisode = false;

  List<String> _watchedEpisodes = [];

  // Modern color scheme
  static const Color darkBackground = Color(0xFF0B0D13);
  static const Color cardBackground = Color(0xFF1B202E);
  static const Color surfaceColor = Color(0xFF131620);
  static const Color primaryOrange = Color(0xFFE54B3C);
  static const Color ctaCrimson = Color(0xFFD93829);
  
  int _activeTab = 0;

  @override
  void dispose() {
    _scrollController.dispose();
    _animationController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _resolvedAnimeEndpoint =
        (widget.animeEndpoint != null && widget.animeEndpoint!.isNotEmpty)
            ? widget.animeEndpoint
            : null;
    _episodeDetail = _loadEpisodeFuture();
    _commentService = CommentService(NotificationService());
    _highlightCommentId = widget.highlightCommentId;

    _animationController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );

    _animationController.forward();

    if (_resolvedAnimeEndpoint != null) {
      _animeDetail = _watchSafeAnimeDetail(_resolvedAnimeEndpoint!);
    }

    _loadWatchedEpisodes();
  }

  Future<AnimeDetail> _watchSafeAnimeDetail(
    String slug, {
    bool forceRefresh = false,
  }) {
    final future = AnimeService().fetchAnimeDetail(
      slug,
      forceRefresh: forceRefresh,
    );
    // Attach error listener so transient background failures don't trigger unhandled zone errors
    future.then<void>((_) {}, onError: (_) {});
    return future;
  }

  Future<EpisodeDetail> _loadEpisodeFuture({bool forceRefresh = false}) {
    if (!forceRefresh &&
        ActivePlayerService.instance.canAdopt(widget.endpoint) &&
        ActivePlayerService.instance.episode != null) {
      final cachedEp = ActivePlayerService.instance.episode!;
      if ((_resolvedAnimeEndpoint == null || _resolvedAnimeEndpoint!.isEmpty) &&
          cachedEp.seriesSlug.isNotEmpty) {
        _resolvedAnimeEndpoint = cachedEp.seriesSlug;
        _animeDetail ??= _watchSafeAnimeDetail(cachedEp.seriesSlug);
      }
      return SynchronousFuture<EpisodeDetail>(cachedEp);
    }

    return _fetchEpisodeDetailAsync(forceRefresh: forceRefresh);
  }

  Future<EpisodeDetail> _fetchEpisodeDetailAsync({
    bool forceRefresh = false,
  }) async {
    // Request without pinning ?reso= so all genuine resolutions (360p/480p/720p/1080p)
    // and direct native streams load together in one round-trip.
    final ep = await AnimeService().fetchEpisodeDetail(
      widget.endpoint,
      animeEndpoint: widget.animeEndpoint,
      animeTitle: widget.animeTitle,
      forceRefresh: forceRefresh,
    );
    if ((_resolvedAnimeEndpoint == null || _resolvedAnimeEndpoint!.isEmpty) &&
        ep.seriesSlug.isNotEmpty) {
      _resolvedAnimeEndpoint = ep.seriesSlug;
      _animeDetail ??= _watchSafeAnimeDetail(
        ep.seriesSlug,
        forceRefresh: forceRefresh,
      );
    }
    return ep;
  }

  String _formatEpisodeError(Object? error) {
    final msg = (error ?? '').toString();
    if (msg.contains('404')) {
      return 'Episode tidak ditemukan atau sedang bermasalah di server sumber (404). Coba muat ulang.';
    }
    if (msg.contains('504') ||
        msg.contains('TimeoutException') ||
        msg.contains('timed out')) {
      return 'Server sumber terlalu lama merespons. Periksa koneksi lalu ketuk Coba Lagi.';
    }
    return msg.replaceFirst('Exception: ', '');
  }

  Future<void> _loadWatchedEpisodes() async {
    final watched = await HistoryService().getWatchedEpisodeIds();
    if (mounted) {
      setState(() {
        _watchedEpisodes = watched;
      });
    }
  }

  void _minimizeAndPop() {
    if (!kIsWeb && ActivePlayerService.instance.hasInitializedPlayer) {
      ActivePlayerService.instance.prepareMinimizeOnDispose();
    }
    Navigator.pop(context);
  }

  void _openCastFromEpisode(EpisodeDetail episode) {
    final StreamLink? candidate =
        (_activeStream != null && _activeStream!.isNativelyPlayable)
            ? _activeStream
            : (episode.orderedPlayableStreams().isNotEmpty
                ? episode.orderedPlayableStreams().first
                : null);

    if (candidate == null) {
      ModernSnackBarHelper.showSnackBar(
        context,
        'Stream video belum tersedia untuk dibagikan ke TV/PC.',
        isError: true,
      );
      return;
    }

    final payload = CastMediaPayload(
      episodeId: widget.endpoint,
      episodeTitle: widget.episodeTitle,
      animeTitle: widget.animeTitle,
      thumbUrl: widget.thumbUrl,
      streamUrl: candidate.playableUrl,
      streamType: candidate.type,
      quality: candidate.quality.isNotEmpty ? candidate.quality : 'HD',
      initialPositionSec:
          ActivePlayerService.instance.lastKnownPosition.inSeconds,
    );
    unawaited(showCastControlSheet(context, media: payload));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop &&
            !kIsWeb &&
            !_isSwitchingEpisode &&
            ActivePlayerService.instance.hasInitializedPlayer) {
          ActivePlayerService.instance.prepareMinimizeOnDispose();
        }
      },
      child: Scaffold(
        backgroundColor: darkBackground,
        body: SafeArea(
          child: Column(
            children: [
              if (kIsWeb) _buildModernWebAppBar(),
              Expanded(
                child: FutureBuilder<EpisodeDetail>(
                  future: _episodeDetail,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return ModernLoadingScreens.buildLoadingScreen();
                    } else if (snapshot.hasError) {
                      return ModernLoadingScreens.buildErrorScreen(
                        _formatEpisodeError(snapshot.error),
                        onRetry: () {
                          setState(() {
                            _selectedStream = null;
                            _activeStream = null;
                            _selectionNonce = 0;
                            _hasRecordedWatch = false;
                            _episodeDetail =
                                _loadEpisodeFuture(forceRefresh: true);
                            if (_resolvedAnimeEndpoint != null) {
                              _animeDetail = _watchSafeAnimeDetail(
                                _resolvedAnimeEndpoint!,
                                forceRefresh: true,
                              );
                            }
                          });
                        },
                      );
                    } else if (!snapshot.hasData) {
                      return ModernLoadingScreens.buildNoDataScreen();
                    }

                    final episode = snapshot.data!;

                    if (!_hasRecordedWatch) {
                      _hasRecordedWatch = true;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _recordWatchHistoryAndExp();
                      });
                    }

                    return Column(
                      children: [
                        ListenableBuilder(
                          listenable: Listenable.merge([
                            CastRelayService.instance,
                            ActivePlayerService.instance,
                          ]),
                          builder: (_, __) {
                            return ModernEpisodeHeader(
                              episode: episode,
                              onBackPressed: _minimizeAndPop,
                              isWeb: kIsWeb,
                              isCastActive:
                                  CastRelayService.instance.state.isAnyCastActive,
                              canMinimize: !kIsWeb &&
                                  ActivePlayerService
                                      .instance.hasInitializedPlayer,
                              onCastPressed: !kIsWeb
                                  ? () => _openCastFromEpisode(episode)
                                  : null,
                              onMinimizePressed: _minimizeAndPop,
                            );
                          },
                        ),
                        Expanded(
                          child: _buildContentWithFooter(episode),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModernWebAppBar() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [darkBackground, cardBackground],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        boxShadow: [
          BoxShadow(
            color: ctaCrimson.withValues(alpha: 0.14),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: WebAppBar(
        selectedIndex: 0,
        onSelected: (index) {
          Navigator.pushNamed(
            context,
            [
              '/home',
              '/list',
              '/jadwal',
              '/ongoing',
              '/genre',
              '/search',
            ][index],
          );
        },
      ),
    );
  }

  Widget _buildContentWithFooter(EpisodeDetail episode) {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: CustomScrollView(
        controller: _scrollController,
        slivers: [
          SliverToBoxAdapter(
            child: _buildEpisodeContent(episode),
          ),
          if (kIsWeb) const SliverToBoxAdapter(child: FooterWidget()),
        ],
      ),
    );
  }

  Widget _buildEpisodeContent(EpisodeDetail episode) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Video Player (Mobile only) - Native Chewie/ExoPlayer with weak-signal adaptation
        if (!kIsWeb)
          ModernVideoPlayer(
            episode: episode,
            episodeId: widget.endpoint,
            episodeTitle: widget.episodeTitle,
            animeTitle: widget.animeTitle,
            thumbUrl: widget.thumbUrl,
            animeEndpoint: _resolvedAnimeEndpoint ?? widget.animeEndpoint ?? '',
            selectedStream: _selectedStream,
            selectionNonce: _selectionNonce,
            onMinimizeRequested: _minimizeAndPop,
            onActiveStreamChanged: (stream) {
              if (mounted && _activeStream?.link != stream.link) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    setState(() => _activeStream = stream);
                  }
                });
              }
            },
          ),

        if (episode.prevEpisodeId != null || episode.nextEpisodeId != null)
          _buildPrevNextBar(episode),

        // Content padding
        Padding(
          padding: EdgeInsets.all(kIsWeb ? 24 : 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Meta Info & Tabs
              _buildAnimeMetaInfo(episode),
              _buildModernTabBar(),

              // Tab Content
              _buildTabContent(episode),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAnimeMetaInfo(EpisodeDetail episode) {
    return FutureBuilder<AnimeDetail>(
      future: _animeDetail,
      builder: (context, snapshot) {
        String status = 'UNKNOWN';
        String score = '-';
        String genre = 'Unknown Genre';

        if (snapshot.hasData) {
          final details = snapshot.data!.detail;
          for (var item in details) {
            final lower = item.toLowerCase();
            final parts = item.split(':');
            final val = parts.length > 1 ? parts.sublist(1).join(':').trim() : '';

            if (lower.contains('status')) {
              if (val.isNotEmpty) status = val.toUpperCase();
            } else if (lower.contains('skor') || lower.contains('score') || lower.contains('rating')) {
              if (val.isNotEmpty) score = val;
            } else if (lower.contains('genre')) {
              if (val.isNotEmpty) genre = val;
            }
          }
        }

        return Padding(
          padding: const EdgeInsets.only(top: 8.0, bottom: 8.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: primaryOrange.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: primaryOrange.withOpacity(0.3)),
                    ),
                    child: Text(
                      'ANIME ${status != "UNKNOWN" ? status : "ONGOING"}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: primaryOrange,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  if (score != '-') ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        color: cardBackground,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.star_rounded, color: Colors.amber, size: 14),
                          const SizedBox(width: 3),
                          Text(
                            score,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (genre != 'Unknown Genre' && genre.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text('•', style: TextStyle(fontSize: 11, color: Colors.grey[500])),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        genre,
                        style: TextStyle(fontSize: 11, color: Colors.grey[400]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      widget.animeTitle,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: cardBackground,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: primaryOrange.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      _extractEpisodeNumber(widget.episodeTitle),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFF26457),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${widget.animeTitle} • Subtitle Indonesia',
                style: TextStyle(fontSize: 11, color: Colors.grey[400]),
              ),
            ],
          ),
        );
      }
    );
  }

  String _extractEpisodeNumber(String fullTitle) {
    final match = RegExp(r'Episode\s+(\d+)').firstMatch(fullTitle);
    if (match != null) {
      return 'EP ${match.group(1)}';
    }
    return 'EP';
  }

  Widget _buildModernTabBar() {
    return Container(
      margin: const EdgeInsets.only(top: 16.0, bottom: 20.0),
      padding: const EdgeInsets.all(4.0),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.05)),
      ),
      child: Row(
        children: [
          _buildTabButton(0, 'Episode', Icons.list),
          _buildTabButton(1, 'Kualitas', Icons.hd_outlined),
          _buildTabButton(2, 'Komentar', Icons.chat_bubble_outline),
        ],
      ),
    );
  }

  Widget _buildTabButton(int index, String title, IconData icon) {
    final isActive = _activeTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _activeTab = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isActive ? ctaCrimson : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            boxShadow: isActive
                ? [
                    BoxShadow(
                      color: ctaCrimson.withValues(alpha: 0.28),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    )
                  ]
                : [],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14,
                color: isActive ? Colors.white : Colors.grey[400],
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isActive ? FontWeight.bold : FontWeight.w600,
                    color: isActive ? Colors.white : Colors.grey[400],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPrevNextBar(EpisodeDetail episode) {
    final activeSlug = _resolvedAnimeEndpoint ??
        (episode.seriesSlug.isNotEmpty ? episode.seriesSlug : null);

    void goToEpisode(String targetEpisodeId) {
      _isSwitchingEpisode = true;
      ActivePlayerService.instance.cancelMinimizeOnDispose();
      unawaited(ActivePlayerService.instance.stopAndDispose());
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => EpisodePage(
            endpoint: targetEpisodeId,
            episodeTitle: targetEpisodeId,
            animeTitle:
                episode.seriesTitle.isNotEmpty ? episode.seriesTitle : widget.animeTitle,
            thumbUrl: widget.thumbUrl,
            animeEndpoint: activeSlug,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: episode.prevEpisodeId != null
                  ? () => goToEpisode(episode.prevEpisodeId!)
                  : null,
              icon: const Icon(Icons.skip_previous_rounded, size: 18),
              label: const Text(
                'Sebelumnya',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                disabledForegroundColor: Colors.white24,
                backgroundColor: surfaceColor,
                padding: const EdgeInsets.symmetric(vertical: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                side: BorderSide(
                  color: episode.prevEpisodeId != null
                      ? Colors.white24
                      : Colors.white10,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ElevatedButton.icon(
              onPressed: episode.nextEpisodeId != null
                  ? () => goToEpisode(episode.nextEpisodeId!)
                  : null,
              icon: const Icon(Icons.skip_next_rounded, size: 18),
              label: const Text(
                'Berikutnya',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: episode.nextEpisodeId != null
                    ? ctaCrimson
                    : surfaceColor,
                foregroundColor: Colors.white,
                disabledBackgroundColor: surfaceColor,
                disabledForegroundColor: Colors.white24,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabContent(EpisodeDetail episode) {
    final effectiveAnimeEndpoint = _resolvedAnimeEndpoint ??
        (episode.seriesSlug.isNotEmpty ? episode.seriesSlug : null);

    switch (_activeTab) {
      case 0:
        return effectiveAnimeEndpoint != null
            ? ModernEpisodeList(
                animeDetail: _animeDetail,
                currentEndpoint: widget.endpoint,
                animeTitle: widget.animeTitle,
                thumbUrl: widget.thumbUrl,
                animeEndpoint: effectiveAnimeEndpoint,
                watchedEpisodes: _watchedEpisodes,
              )
            : const SizedBox.shrink();
      case 1:
        return ModernQualitySection(
          episode: episode,
          onStreamButtonPressed: _onStreamButtonPressed,
          isFetchingStream: _isFetchingStream,
          activeStream: _activeStream,
        );
      case 2:
        return ModernCommentSectionWrapper(
          episodeId: widget.endpoint,
          episodeTitle: widget.episodeTitle,
          animeTitle: widget.animeTitle,
          thumbUrl: widget.thumbUrl,
          commentService: _commentService,
          highlightCommentId: _highlightCommentId,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Future<void> _recordWatchHistoryAndExp() async {
    try {
      await HistoryService().saveWatchHistory(
        episodeId: widget.endpoint,
        episodeTitle: widget.episodeTitle,
        animeTitle: widget.animeTitle,
        thumbUrl: widget.thumbUrl,
        animeEndpoint: _resolvedAnimeEndpoint ?? widget.animeEndpoint ?? '',
      );

      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser != null) {
        final res = await RankService().addExp(
          uid: currentUser.uid,
          actionType: 'watch',
        );
        if (res.success && mounted) {
          ModernSnackBarHelper.showSnackBar(
            context,
            res.message,
          );
        }
      }

      await _loadWatchedEpisodes();
    } catch (_) {}
  }

  Future<void> _onStreamButtonPressed(StreamLink link) async {
    if (_isFetchingStream) return;

    final String targetUrl = link.link.trim().isNotEmpty
        ? link.link.trim()
        : link.watchUrl.trim();
    if (targetUrl.isEmpty) {
      if (mounted) {
        ModernSnackBarHelper.showSnackBar(
          context,
          'Link streaming tidak ditemukan.',
          isError: true,
        );
      }
      return;
    }

    if (kIsWeb) {
      final streamUri = Uri.tryParse(targetUrl);
      if (streamUri != null && await canLaunchUrl(streamUri)) {
        await launchUrl(streamUri, mode: LaunchMode.externalApplication);
        if (mounted) {
          ModernSnackBarHelper.showSnackBar(
            context,
            'Membuka streaming di aplikasi eksternal...',
          );
        }
      } else if (mounted) {
        ModernSnackBarHelper.showSnackBar(
          context,
          'Tidak dapat membuka link: $targetUrl',
          isError: true,
        );
      }
      return;
    }

    setState(() {
      _selectedStream = link;
      _selectionNonce++;
    });

    if (_scrollController.hasClients && _scrollController.offset > 80) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    }

    if (mounted) {
      final qualLabel =
          link.quality.isNotEmpty ? '${link.quality.toUpperCase()} ' : '';
      ModernSnackBarHelper.showSnackBar(
        context,
        'Memuat $qualLabel(${link.driver}) di player native...',
      );
    }
  }
}
