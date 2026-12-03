import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../model/anime_detail.dart';
import '../model/anime_model.dart';
import '../service/anime_service.dart';
import '../service/favorite_service.dart';
import '../service/history_service.dart';
import '../service/remote_config_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/common/nimexx_state_view.dart';
import 'episode_page.dart';

class AnimeDetailMobile extends StatefulWidget {
  final String endpoint;
  final String? title;

  const AnimeDetailMobile({
    super.key,
    required this.endpoint,
    this.title,
  });

  @override
  State<AnimeDetailMobile> createState() => _AnimeDetailMobileState();
}

class _AnimeDetailMobileState extends State<AnimeDetailMobile> {
  late Future<AnimeDetail> _animeFuture;
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();

  Set<String> _watchedEpisodes = {};
  bool _isSaved = false;
  String? _watchStatus;
  bool _isSavingFav = false;
  bool _isAscending = false;
  bool _showFullSinopsis = false;
  String _searchQuery = '';
  final ValueNotifier<double> _scrollOffset = ValueNotifier<double>(0);

  String get _baseUrl => RemoteConfigService.baseUrl;

  @override
  void initState() {
    super.initState();
    _animeFuture = AnimeService().fetchAnimeDetail(widget.endpoint);
    _loadWatchedEpisodes();
    _checkIfSaved();
    _scrollController.addListener(() {
      if (!mounted) return;
      final offset = _scrollController.offset.clamp(0.0, 220.0);
      if ((offset - _scrollOffset.value).abs() > 3) {
        _scrollOffset.value = offset;
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    _scrollOffset.dispose();
    super.dispose();
  }

  Future<void> _loadWatchedEpisodes() async {
    final list = await HistoryService().getWatchedEpisodeIds();
    if (mounted) {
      setState(() => _watchedEpisodes = list.toSet());
    }
  }

  Future<void> _checkIfSaved() async {
    final status = await FavoriteService.getWatchlistStatus(widget.endpoint);
    if (mounted) {
      setState(() {
        _isSaved = status != null;
        _watchStatus = status;
      });
    }
  }

  Future<void> _setWatchlistStatus({
    required String status,
    required String title,
    required String imageUrl,
    required int totalEpisodes,
  }) async {
    setState(() {
      _isSaved = true;
      _watchStatus = status;
    });
    await FavoriteService.setWatchlistStatus(
      endpoint: widget.endpoint,
      status: status,
      title: title,
      imageUrl: imageUrl,
      totalEp: totalEpisodes > 0 ? totalEpisodes : null,
      currentEp: status == 'completed' && totalEpisodes > 0
          ? totalEpisodes
          : (_watchedEpisodes.isNotEmpty ? _watchedEpisodes.length : null),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Status Watchlist: ${FavoriteService.watchlistLabel(status)}',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _toggleFavorite(
    String title,
    String imageUrl, {
    List<String> genres = const [],
    String animeType = '',
  }) async {
    if (_isSavingFav) return;
    setState(() => _isSavingFav = true);
    try {
      await FavoriteService.toggleFavorite(
        endpoint: widget.endpoint,
        title: title,
        imageUrl: imageUrl,
        genres: genres,
        animeType: animeType,
      );
      if (mounted) {
        setState(() {
          _isSaved = !_isSaved;
          _watchStatus = _isSaved ? (_watchStatus ?? 'watching') : null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isSaved
                  ? 'Disimpan ke daftar favorit'
                  : 'Dihapus dari daftar favorit',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSavingFav = false);
    }
  }

  String _formatEpisodeTitle(String fullTitle) {
    final lower = fullTitle.toLowerCase();
    if (lower.contains('batch')) return 'Batch';
    if (lower.contains('ova')) return 'OVA';
    if (lower.contains('movie')) return 'Movie';
    final match = RegExp(r'Episode\s*([\d\.\-]+)', caseSensitive: false)
        .firstMatch(fullTitle);
    if (match != null) {
      return 'Episode ${match.group(1)}';
    }
    return fullTitle;
  }

  String _extractEpisodeBadge(String fullTitle) {
    final match = RegExp(r'Episode\s*([\d\.]+)', caseSensitive: false)
        .firstMatch(fullTitle);
    if (match != null) return match.group(1)!;
    if (fullTitle.toLowerCase().contains('ova')) return 'OVA';
    if (fullTitle.toLowerCase().contains('movie')) return 'MOV';
    return 'EP';
  }

  Episode? _resolvePrimaryEpisode(List<Episode> episodes) {
    if (episodes.isEmpty) return null;
    // Prefer oldest unwatched episode so user continues chronologically
    for (final ep in episodes.reversed) {
      if (!_watchedEpisodes.contains(ep.endpoint) &&
          !ep.title.toLowerCase().contains('batch')) {
        return ep;
      }
    }
    return episodes.first;
  }

  Future<void> _openEpisode(AnimeDetail anime, Episode ep, String thumb) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EpisodePage(
          endpoint: ep.endpoint,
          episodeTitle: ep.title,
          animeTitle: anime.title,
          thumbUrl: thumb,
          animeEndpoint: widget.endpoint,
        ),
      ),
    );
    await _loadWatchedEpisodes();
  }

  Map<String, String> _parseMetadata(List<String> details) {
    final result = <String, String>{};
    for (final raw in details) {
      final idx = raw.indexOf(':');
      if (idx == -1) continue;
      final key = raw.substring(0, idx).trim().toLowerCase();
      final val = raw.substring(idx + 1).trim();
      if (val.isNotEmpty) {
        result[key] = val;
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      body: FutureBuilder<AnimeDetail>(
        future: _animeFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Stack(
              children: [
                NimexxStateViews.detailSkeleton(),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: NimexxIconButton(
                      icon: Icons.arrow_back_rounded,
                      onTap: () => Navigator.pop(context),
                      tooltip: 'Kembali',
                    ),
                  ),
                ),
              ],
            );
          }

          if (snapshot.hasError) {
            return SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        NimexxIconButton(
                          icon: Icons.arrow_back_rounded,
                          onTap: () => Navigator.pop(context),
                          tooltip: 'Kembali',
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: NimexxStateViews.errorView(
                      title: 'Gagal memuat detail anime',
                      message:
                          'Periksa koneksi internet Anda lalu muat ulang halaman.',
                      onRetry: () {
                        setState(() {
                          _animeFuture =
                              AnimeService().fetchAnimeDetail(widget.endpoint);
                        });
                      },
                    ),
                  ),
                ],
              ),
            );
          }

          if (!snapshot.hasData) {
            return SafeArea(
              child: NimexxStateViews.emptyView(
                title: 'Detail tidak ditemukan',
                subtitle: 'Data anime tidak tersedia saat ini.',
                actionLabel: 'Kembali',
                onAction: () => Navigator.pop(context),
              ),
            );
          }

          final anime = snapshot.data!;
          final imageUrl = anime.proxyThumb(_baseUrl).isNotEmpty
              ? anime.proxyThumb(_baseUrl)
              : anime.thumb;
          final meta = _parseMetadata(anime.detail);
          final primaryEp = _resolvePrimaryEpisode(anime.episodes);
          final synopsisText = anime.sinopsis.join('\n\n').trim();

          final genres = (meta['genre'] ?? '')
              .split(',')
              .map((g) => g.trim())
              .where((g) => g.isNotEmpty)
              .toList();

          final orderedEpisodes = _isAscending
              ? anime.episodes.reversed.toList()
              : anime.episodes.toList();
          final filteredEpisodes = _searchQuery.trim().isEmpty
              ? orderedEpisodes
              : orderedEpisodes.where((ep) {
                  final q = _searchQuery.toLowerCase();
                  return _formatEpisodeTitle(ep.title).toLowerCase().contains(q) ||
                      ep.title.toLowerCase().contains(q);
                }).toList();

          return Stack(
            children: [
              CustomScrollView(
                controller: _scrollController,
                physics: const BouncingScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: _buildHeroHeader(
                      context: context,
                      anime: anime,
                      imageUrl: imageUrl,
                      meta: meta,
                      primaryEp: primaryEp,
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        NimexxTokens.spaceBase,
                        NimexxTokens.spaceBase,
                        NimexxTokens.spaceBase,
                        0,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (genres.isNotEmpty) ...[
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              physics: const BouncingScrollPhysics(),
                              child: Row(
                                children: genres
                                    .map(
                                      (g) => Padding(
                                        padding: const EdgeInsets.only(right: 8),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: NimexxColors.surfaceElevated,
                                            borderRadius: BorderRadius.circular(
                                              NimexxTokens.radiusPill,
                                            ),
                                            border: Border.all(
                                              color: NimexxColors.borderSubtle,
                                            ),
                                          ),
                                          child: Text(
                                            g,
                                            style: NimexxTypography.caption(
                                              color: NimexxColors.textSecondary,
                                            ).copyWith(fontWeight: FontWeight.w500),
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ),
                            const SizedBox(height: NimexxTokens.spaceBase),
                          ],
                          _buildSynopsisCard(synopsisText),
                          const SizedBox(height: NimexxTokens.spaceLg),
                          _buildEpisodeSectionHeader(anime.episodes.length),
                          const SizedBox(height: NimexxTokens.spaceMd),
                          _buildEpisodeSearchBar(),
                          const SizedBox(height: NimexxTokens.spaceMd),
                        ],
                      ),
                    ),
                  ),
                  if (filteredEpisodes.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: NimexxTokens.spaceBase,
                          vertical: NimexxTokens.spaceXl,
                        ),
                        child: NimexxStateViews.emptyView(
                          icon: Icons.movie_filter_outlined,
                          title: _searchQuery.isEmpty
                              ? 'Belum ada episode'
                              : 'Episode tidak ditemukan',
                          subtitle: _searchQuery.isEmpty
                              ? 'Episode untuk seri ini belum tersedia.'
                              : 'Tidak ada episode yang cocok dengan "$_searchQuery".',
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        NimexxTokens.spaceBase,
                        0,
                        NimexxTokens.spaceBase,
                        32,
                      ),
                      sliver: SliverList.separated(
                        itemCount: filteredEpisodes.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: NimexxTokens.spaceSm + 2),
                        itemBuilder: (context, index) {
                          final ep = filteredEpisodes[index];
                          final isWatched =
                              _watchedEpisodes.contains(ep.endpoint);
                          return _buildEpisodeRow(anime, ep, imageUrl, isWatched);
                        },
                      ),
                    ),
                  SliverToBoxAdapter(
                    child: _buildSimilarAnimeCarousel(meta),
                  ),
                ],
              ),
              _buildFloatingTopBar(
                anime: anime,
                imageUrl: imageUrl,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFloatingTopBar({
    required AnimeDetail anime,
    required String imageUrl,
  }) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: ValueListenableBuilder<double>(
        valueListenable: _scrollOffset,
        builder: (context, offset, _) {
          final appBarOpacity = (offset / 150).clamp(0.0, 1.0);
          return Container(
            decoration: BoxDecoration(
              color: NimexxColors.surface.withValues(alpha: appBarOpacity * 0.94),
              border: Border(
                bottom: BorderSide(
                  color: NimexxColors.borderSubtle.withValues(alpha: appBarOpacity),
                ),
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    NimexxIconButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Kembali',
                      backgroundColor: NimexxColors.surface.withValues(alpha: 0.78),
                      onTap: () => Navigator.pop(context),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Opacity(
                        opacity: appBarOpacity > 0.35 ? 1 : 0,
                        child: Text(
                          anime.title.isNotEmpty ? anime.title : (widget.title ?? ''),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NimexxTypography.subtitle(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeroHeader({
    required BuildContext context,
    required AnimeDetail anime,
    required String imageUrl,
    required Map<String, String> meta,
    required Episode? primaryEp,
  }) {
    final status = (meta['status'] ?? '').trim();
    final type = (meta['tipe'] ?? meta['type'] ?? '').trim();
    final year = (meta['tahun rilis'] ?? meta['year'] ?? '').trim();
    final score = (meta['skor'] ?? meta['score'] ?? '').trim();

    return Stack(
      children: [
        // Ambient backdrop with low-rebuild ValueListenable parallax
        Positioned.fill(
          child: ClipRect(
            child: ValueListenableBuilder<double>(
              valueListenable: _scrollOffset,
              builder: (context, offset, child) {
                return Transform.translate(
                  offset: Offset(0, -offset * 0.18),
                  child: child,
                );
              },
              child: RepaintBoundary(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (imageUrl.isNotEmpty)
                      CachedNetworkImage(
                        imageUrl: imageUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 160,
                        filterQuality: FilterQuality.low,
                        errorWidget: (_, __, ___) =>
                            Container(color: NimexxColors.surface),
                      )
                    else
                      Container(color: NimexxColors.surface),
                    Container(
                      color: NimexxColors.canvas.withValues(alpha: 0.62),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            NimexxColors.canvas.withValues(alpha: 0.30),
                            NimexxColors.canvas.withValues(alpha: 0.78),
                            NimexxColors.canvas,
                          ],
                          stops: const [0.0, 0.58, 1.0],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              NimexxTokens.spaceBase,
              64,
              NimexxTokens.spaceBase,
              NimexxTokens.spaceSm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // 2:3 Poster Card
                    Container(
                      width: 118,
                      height: 168,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 20,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: imageUrl.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: imageUrl,
                              fit: BoxFit.cover,
                              memCacheWidth: 320,
                              placeholder: (_, __) => NimexxStateViews.shimmerBox(
                                width: 118,
                                height: 168,
                                radius: 0,
                              ),
                              errorWidget: (_, __, ___) => Container(
                                color: NimexxColors.surfaceElevated,
                                child: const Icon(
                                  Icons.movie_outlined,
                                  color: NimexxColors.textMuted,
                                ),
                              ),
                            )
                          : Container(color: NimexxColors.surfaceElevated),
                    ),
                    const SizedBox(width: NimexxTokens.spaceBase),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (status.isNotEmpty)
                                _metaPill(
                                  status.toUpperCase(),
                                  bg: status.toLowerCase().contains('ongoing')
                                      ? NimexxColors.accentSoft
                                      : NimexxColors.successSoft,
                                  fg: status.toLowerCase().contains('ongoing')
                                      ? NimexxColors.accentBright
                                      : NimexxColors.success,
                                ),
                              if (type.isNotEmpty)
                                _metaPill(type.toUpperCase()),
                              if (year.isNotEmpty) _metaPill(year),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            anime.title.isNotEmpty
                                ? anime.title
                                : (widget.title ?? 'Anime Detail'),
                            style: NimexxTypography.headline().copyWith(
                              fontSize: 21,
                              height: 1.2,
                            ),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              if (score.isNotEmpty) ...[
                                const Icon(
                                  Icons.star_rounded,
                                  size: 16,
                                  color: NimexxColors.warning,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  score,
                                  style: NimexxTypography.label(
                                    color: NimexxColors.warning,
                                  ),
                                ),
                                const SizedBox(width: 10),
                              ],
                              const Icon(
                                Icons.video_library_outlined,
                                size: 15,
                                color: NimexxColors.textSecondary,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                '${anime.episodes.length} Episode',
                                style: NimexxTypography.caption(
                                  color: NimexxColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: NimexxTokens.spaceLg),
                // Primary Streaming Action Row
                Row(
                  children: [
                    if (primaryEp != null)
                      Expanded(
                        flex: 3,
                        child: NimexxButton(
                          label: _watchedEpisodes.isNotEmpty
                              ? 'Lanjutkan ${_formatEpisodeTitle(primaryEp.title)}'
                              : 'Putar ${_formatEpisodeTitle(primaryEp.title)}',
                          icon: Icons.play_arrow_rounded,
                          onPressed: () =>
                              _openEpisode(anime, primaryEp, imageUrl),
                        ),
                      ),
                    if (primaryEp != null) const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: NimexxButton(
                        label: _isSaved ? 'Favorit' : 'Simpan',
                        icon: _isSaved
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_add_outlined,
                        variant: NimexxButtonVariant.secondary,
                        isLoading: _isSavingFav,
                        onPressed: () => _toggleFavorite(
                          anime.title,
                          imageUrl,
                          genres: anime.genres,
                          animeType: anime.animeType,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: FavoriteService.watchlistStatuses.map((st) {
                      final active = _isSaved && (_watchStatus ?? 'watching') == st;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            FavoriteService.watchlistLabel(st),
                            style: NimexxTypography.caption(
                              color: active
                                  ? Colors.white
                                  : NimexxColors.textSecondary,
                            ),
                          ),
                          selected: active,
                          selectedColor: NimexxColors.accent,
                          backgroundColor: NimexxColors.surfaceElevated,
                          side: BorderSide(
                            color: active
                                ? NimexxColors.accent
                                : NimexxColors.borderSubtle,
                          ),
                          onSelected: (_) => _setWatchlistStatus(
                            status: st,
                            title: anime.title,
                            imageUrl: imageUrl,
                            totalEpisodes: anime.episodes.length,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _metaPill(
    String text, {
    Color? bg,
    Color? fg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg ?? NimexxColors.surfaceElevated.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(NimexxTokens.radiusXs),
        border: Border.all(
          color: fg != null
              ? fg.withValues(alpha: 0.32)
              : NimexxColors.borderSubtle,
        ),
      ),
      child: Text(
        text,
        style: NimexxTypography.caption(
          color: fg ?? NimexxColors.textPrimary,
        ).copyWith(fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _buildSynopsisCard(String synopsisText) {
    final text = synopsisText.isEmpty
        ? 'Belum ada sinopsis untuk seri ini.'
        : synopsisText;
    final canExpand = text.length > 220;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(NimexxTokens.spaceBase),
      decoration: BoxDecoration(
        color: NimexxColors.surface,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
        border: Border.all(color: NimexxColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const NimexxSectionHeader(title: 'Sinopsis', fontSize: 16),
          const SizedBox(height: 10),
          AnimatedCrossFade(
            duration: NimexxTokens.animNormal,
            crossFadeState: _showFullSinopsis || !canExpand
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: Text(
              canExpand ? '${text.substring(0, 220)}...' : text,
              style: NimexxTypography.body(color: NimexxColors.textSecondary),
            ),
            secondChild: Text(
              text,
              style: NimexxTypography.body(color: NimexxColors.textSecondary),
            ),
          ),
          if (canExpand) ...[
            const SizedBox(height: 8),
            InkWell(
              onTap: () => setState(() => _showFullSinopsis = !_showFullSinopsis),
              borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _showFullSinopsis ? 'Ringkas' : 'Baca selengkapnya',
                      style: NimexxTypography.label(
                        color: NimexxColors.accentBright,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _showFullSinopsis
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: NimexxColors.accentBright,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSimilarAnimeCarousel(Map<String, String> meta) {
    final rawGenres = (meta['genre'] ?? meta['genres'] ?? '').trim();
    if (rawGenres.isEmpty) return const SizedBox(height: 16);
    final firstGenre = rawGenres
        .split(RegExp(r'[,/|]'))
        .first
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    if (firstGenre.isEmpty) return const SizedBox(height: 16);

    return FutureBuilder<List<AnimeModel>>(
      future: AnimeService().fetchAnimeByGenre(firstGenre, page: 1),
      builder: (context, snapshot) {
        final items = (snapshot.data ?? const <AnimeModel>[])
            .where((a) => a.link.trim() != widget.endpoint.trim())
            .take(10)
            .toList();
        if (items.isEmpty) return const SizedBox(height: 16);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(
                NimexxTokens.spaceBase,
                4,
                NimexxTokens.spaceBase,
                10,
              ),
              child: NimexxSectionHeader(title: 'Mirip Anime Ini'),
            ),
            SizedBox(
              height: 186,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                    horizontal: NimexxTokens.spaceBase),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (_, idx) {
                  final item = items[idx];
                  final encoded = Uri.encodeComponent(item.thumb);
                  final proxied =
                      item.thumb.startsWith('http') ? '$_baseUrl/proxy-image?url=$encoded' : '';
                  return GestureDetector(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => AnimeDetailMobile(
                          endpoint: item.link,
                          title: item.title,
                        ),
                      ),
                    ),
                    child: SizedBox(
                      width: 112,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius:
                                  BorderRadius.circular(NimexxTokens.radiusMd),
                              child: proxied.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: proxied,
                                      fit: BoxFit.cover,
                                      memCacheWidth: 260,
                                      width: double.infinity,
                                    )
                                  : const ColoredBox(
                                      color: NimexxColors.surfaceElevated),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: NimexxTypography.caption(
                              color: NimexxColors.textPrimary,
                            ).copyWith(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 28),
          ],
        );
      },
    );
  }

  Widget _buildEpisodeSectionHeader(int count) {
    return Row(
      children: [
        Expanded(
          child: NimexxSectionHeader(
            title: 'Daftar Episode',
            badgeText: '$count Eps',
          ),
        ),
        Material(
          color: NimexxColors.surfaceElevated,
          borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
          child: InkWell(
            onTap: () => setState(() => _isAscending = !_isAscending),
            borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
                border: Border.all(color: NimexxColors.borderSubtle),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.swap_vert_rounded,
                    size: 16,
                    color: NimexxColors.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _isAscending ? 'Episode awal' : 'Terbaru',
                    style: NimexxTypography.caption(
                      color: NimexxColors.textPrimary,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEpisodeSearchBar() {
    return TextField(
      controller: _searchController,
      style: NimexxTypography.body(),
      onChanged: (val) => setState(() => _searchQuery = val),
      decoration: InputDecoration(
        hintText: 'Cari nomor atau judul episode...',
        prefixIcon: const Icon(
          Icons.search_rounded,
          color: NimexxColors.textMuted,
          size: 20,
        ),
        suffixIcon: _searchQuery.isNotEmpty
            ? IconButton(
                tooltip: 'Hapus pencarian',
                onPressed: () {
                  _searchController.clear();
                  setState(() => _searchQuery = '');
                },
                icon: const Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: NimexxColors.textMuted,
                ),
              )
            : null,
      ),
    );
  }

  Widget _buildEpisodeRow(
    AnimeDetail anime,
    Episode ep,
    String imageUrl,
    bool isWatched,
  ) {
    final isBatch = ep.title.toLowerCase().contains('batch');
    final formattedTitle = _formatEpisodeTitle(ep.title);
    final epBadge = _extractEpisodeBadge(ep.title);

    return NimexxAnimatedPress(
      onTap: () => _openEpisode(anime, ep, imageUrl),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: isWatched
              ? NimexxColors.surface.withValues(alpha: 0.72)
              : NimexxColors.surface,
          borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
          border: Border.all(
            color: isBatch
                ? NimexxColors.warning.withValues(alpha: 0.35)
                : isWatched
                    ? NimexxColors.success.withValues(alpha: 0.25)
                    : NimexxColors.borderSubtle,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: isWatched
                    ? NimexxColors.successSoft
                    : isBatch
                        ? NimexxColors.warningSoft
                        : NimexxColors.surfaceElevated,
                borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
                border: Border.all(
                  color: isWatched
                      ? NimexxColors.success.withValues(alpha: 0.3)
                      : NimexxColors.borderSubtle,
                ),
              ),
              alignment: Alignment.center,
              child: isWatched
                  ? const Icon(
                      Icons.check_rounded,
                      color: NimexxColors.success,
                      size: 20,
                    )
                  : Text(
                      epBadge,
                      style: NimexxTypography.numeric(
                        color: isBatch
                            ? NimexxColors.warning
                            : NimexxColors.textPrimary,
                      ).copyWith(fontSize: 13),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          formattedTitle,
                          style: NimexxTypography.subtitle(
                            color: isWatched
                                ? NimexxColors.textSecondary
                                : NimexxColors.textPrimary,
                          ).copyWith(fontSize: 14),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isWatched) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: NimexxColors.successSoft,
                            borderRadius:
                                BorderRadius.circular(NimexxTokens.radiusXs),
                          ),
                          child: Text(
                            'Ditonton',
                            style: NimexxTypography.caption(
                              color: NimexxColors.success,
                            ).copyWith(fontSize: 10, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    ep.date.isNotEmpty ? ep.date : 'Sub Indonesia',
                    style: NimexxTypography.caption(color: NimexxColors.textMuted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: isWatched
                    ? NimexxColors.surfaceElevated
                    : NimexxColors.accentSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.play_arrow_rounded,
                size: 20,
                color: isWatched
                    ? NimexxColors.textSecondary
                    : NimexxColors.accentBright,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
