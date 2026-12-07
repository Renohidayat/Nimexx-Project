import 'dart:ui';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../theme/nimexx_theme.dart';
import '../model/anime_detail.dart';
import '../model/anime_model.dart';
import '../service/anime_service.dart';
import '../service/history_service.dart';
import '../service/favorite_service.dart';
import '../widgets/web_app_bar.dart';
import '../widgets/common/nimexx_components.dart';
import '../service/remote_config_service.dart';
import 'episode_page.dart';
import '../widgets/anime_detail_loading_screens.dart';

class AnimeDetailWeb extends StatefulWidget {
  final String endpoint;
  final String? title;

  const AnimeDetailWeb({super.key, required this.endpoint, this.title});

  @override
  State<AnimeDetailWeb> createState() => _AnimeDetailWebState();
}

class _AnimeDetailWebState extends State<AnimeDetailWeb> {
  late Future<AnimeDetail> _animeDetail;
  late final String _baseUrl;

  bool _showFullSinopsis = false;
  bool _isAscending = true;
  bool _isSaved = false;
  String? _watchStatus;
  List<String> _watchedEpisodes = [];

  @override
  void initState() {
    super.initState();
    _baseUrl = RemoteConfigService.baseUrl;
    _animeDetail = AnimeService().fetchAnimeDetail(widget.endpoint);
    _loadWatchedEpisodes();
    _checkIfSaved();
  }

  Future<void> _loadWatchedEpisodes() async {
    final watched = await HistoryService().getWatchedEpisodeIds();
    if (mounted) {
      setState(() {
        _watchedEpisodes = watched;
      });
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
    if (FirebaseAuth.instance.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Masuk terlebih dahulu untuk menyimpan favorit.'),
        ),
      );
      return;
    }
    await FavoriteService.toggleFavorite(
      endpoint: widget.endpoint,
      title: title,
      imageUrl: imageUrl,
      genres: genres,
      animeType: animeType,
    );
    if (!mounted) return;
    setState(() {
      _isSaved = !_isSaved;
      _watchStatus = _isSaved ? (_watchStatus ?? 'watching') : null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isSaved
              ? 'Anime disimpan ke favorit.'
              : 'Anime dihapus dari favorit.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      body: Column(
        children: [
          WebAppBar(
            selectedIndex: 0, // atau sesuaikan sesuai tab aktif
            onSelected: (index) {
              switch (index) {
                case 0:
                  Navigator.pushNamedAndRemoveUntil(
                    context,
                    '/home',
                    (_) => false,
                  );
                  break;
                case 1:
                  Navigator.pushNamed(context, '/list');
                  break;
                case 2:
                  Navigator.pushNamed(context, '/schedule');
                  break;
                case 3:
                  Navigator.pushNamed(context, '/ongoing');
                  break;
                case 4:
                  Navigator.pushNamed(context, '/genre');
                  break;
                case 5:
                  Navigator.pushNamed(context, '/search');
                  break;
              }
            },
          ),

          Expanded(
            child: FutureBuilder<AnimeDetail>(
              future: _animeDetail,
              builder: (context, snapshot) {
                // Gunakan loading screen yang sudah dioptimalkan
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return ModernLoadingScreens.buildLoadingScreen();
                }
                else if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.cloud_off_rounded,
                            color: NimexxColors.danger,
                            size: 44,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Gagal memuat detail anime.',
                            style: TextStyle(
                              color: NimexxColors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 14),
                          ElevatedButton.icon(
                            onPressed: () {
                              setState(() {
                                _animeDetail = AnimeService()
                                    .fetchAnimeDetail(widget.endpoint);
                              });
                            },
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Coba Lagi'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: NimexxColors.accent,
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                // Jika tidak ada data
                else if (!snapshot.hasData) {
                  return ModernLoadingScreens.buildNoDataScreen();
                }

                final anime = snapshot.data!;
                final imageUrl =
                    anime.proxyThumb(_baseUrl).isNotEmpty
                        ? anime.proxyThumb(_baseUrl)
                        : anime.thumb;
                final double headerHeight =
                    MediaQuery.of(context).size.height * 0.6;

                return Stack(
                  children: [
                    SizedBox(
                      height: headerHeight,
                      width: double.infinity,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.network(
                            imageUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const ColoredBox(color: NimexxColors.surface),
                          ),
                          BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
                            child: Container(
                              color: NimexxColors.canvas.withValues(alpha: 0.35),
                            ),
                          ),
                          Positioned(
                            bottom: -10,
                            left: 0,
                            right: 0,
                            child: Container(
                              height: headerHeight * 0.45,
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Color(0xCC0B0D13),
                                    NimexxColors.canvas,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SafeArea(
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                IconButton(
                                  icon: const Icon(
                                    Icons.arrow_back,
                                    color: Colors.white,
                                  ),
                                  onPressed: () => Navigator.pop(context),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    widget.title ?? "",
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 32,
                              ),
                              children: [
                                const SizedBox(height: 16),
                                Center(
                                  child: Column(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: Image.network(
                                          imageUrl,
                                          height: 300,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              Container(
                                                width: 210,
                                                height: 300,
                                                color: NimexxColors.surfaceElevated,
                                                child: const Icon(
                                                  Icons.broken_image_rounded,
                                                  color: NimexxColors.textMuted,
                                                ),
                                              ),
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Wrap(
                                        spacing: 12,
                                        runSpacing: 8,
                                        alignment: WrapAlignment.center,
                                        children: [
                                          if (anime.episodes.isNotEmpty)
                                            ElevatedButton.icon(
                                              onPressed: () async {
                                                final firstEp = anime.episodes.last;
                                                await Navigator.push(
                                                  context,
                                                  MaterialPageRoute(
                                                    builder: (_) => EpisodePage(
                                                      endpoint: firstEp.endpoint,
                                                      episodeTitle: firstEp.title,
                                                      animeTitle: anime.title,
                                                      thumbUrl: anime.proxyThumb(_baseUrl),
                                                      animeEndpoint: widget.endpoint,
                                                    ),
                                                  ),
                                                );
                                                await _loadWatchedEpisodes();
                                              },
                                              icon: const Icon(
                                                Icons.play_arrow_rounded,
                                                color: Colors.white,
                                              ),
                                              label: const Text(
                                                'Mulai Tonton',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: NimexxColors.accent,
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 20,
                                                  vertical: 12,
                                                ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius: BorderRadius.circular(12),
                                                ),
                                              ),
                                            ),
                                          ElevatedButton.icon(
                                            onPressed: () {
                                              _toggleFavorite(
                                                anime.title,
                                                imageUrl,
                                                genres: anime.genres,
                                                animeType: anime.animeType,
                                              );
                                            },
                                            icon: Icon(
                                              _isSaved
                                                  ? Icons.bookmark_rounded
                                                  : Icons.bookmark_border_rounded,
                                              color: _isSaved
                                                  ? NimexxColors.accentBright
                                                  : NimexxColors.textPrimary,
                                            ),
                                            label: Text(
                                              _isSaved ? 'Favorit' : 'Simpan',
                                              style: const TextStyle(
                                                color: NimexxColors.textPrimary,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: NimexxColors.surfaceElevated,
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 20,
                                                vertical: 12,
                                              ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(12),
                                                side: const BorderSide(
                                                  color: NimexxColors.borderSubtle,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        alignment: WrapAlignment.center,
                                        children: FavoriteService.watchlistStatuses
                                            .map((st) {
                                          final active = _isSaved &&
                                              (_watchStatus ?? 'watching') == st;
                                          return ChoiceChip(
                                            label: Text(
                                              FavoriteService.watchlistLabel(st),
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: active
                                                    ? Colors.white
                                                    : NimexxColors.textSecondary,
                                              ),
                                            ),
                                            selected: active,
                                            selectedColor: NimexxColors.accent,
                                            backgroundColor:
                                                NimexxColors.surfaceElevated,
                                            side: BorderSide(
                                              color: active
                                                  ? NimexxColors.accent
                                                  : NimexxColors.borderSubtle,
                                            ),
                                            onSelected: (_) =>
                                                _setWatchlistStatus(
                                              status: st,
                                              title: anime.title,
                                              imageUrl: imageUrl,
                                              totalEpisodes:
                                                  anime.episodes.length,
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Center(
                                  child: Text(
                                    anime.title,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 24,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                ...anime.detail.map(
                                  (detail) => Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      detail,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Container(
                                  padding: const EdgeInsets.all(18),
                                  decoration: BoxDecoration(
                                    color: NimexxColors.surface,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: NimexxColors.borderSubtle,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        "Sinopsis",
                                        style: TextStyle(
                                          color: NimexxColors.textPrimary,
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        _showFullSinopsis ||
                                                anime.sinopsis
                                                        .join('\n')
                                                        .length <=
                                                    300
                                            ? anime.sinopsis.join('\n')
                                            : '${anime.sinopsis.join('\n').substring(0, 300)}...',
                                        style: const TextStyle(
                                          color: NimexxColors.textSecondary,
                                          height: 1.5,
                                        ),
                                      ),
                                      if (anime.sinopsis.join('\n').length >
                                          300)
                                        TextButton(
                                          onPressed:
                                              () => setState(
                                                () =>
                                                    _showFullSinopsis =
                                                        !_showFullSinopsis,
                                              ),
                                          child: Text(
                                            _showFullSinopsis
                                                ? "Lihat Lebih Sedikit"
                                                : "Lihat Selengkapnya",
                                            style: const TextStyle(
                                              color: NimexxColors.accentBright,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Expanded(
                                      child: NimexxSectionHeader(
                                        title: 'Daftar Episode',
                                        fontSize: 20,
                                      ),
                                    ),
                                    TextButton.icon(
                                      onPressed:
                                          () => setState(
                                            () => _isAscending = !_isAscending,
                                          ),
                                      icon: Icon(
                                        _isAscending
                                            ? Icons.arrow_downward_rounded
                                            : Icons.arrow_upward_rounded,
                                        color: NimexxColors.textSecondary,
                                      ),
                                      label: Text(
                                        _isAscending
                                            ? "Urut: Awal -> Akhir"
                                            : "Urut: Akhir -> Awal",
                                        style: const TextStyle(
                                          color: NimexxColors.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                ...(_isAscending
                                        ? anime.episodes
                                        : anime.episodes.reversed)
                                    .map(
                                      (ep) => GestureDetector(
                                        onTap: () async {
                                          await Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder:
                                                  (_) => EpisodePage(
                                                    endpoint: ep.endpoint,
                                                    episodeTitle: ep.title,
                                                    animeTitle: anime.title,
                                                    thumbUrl: anime.proxyThumb(
                                                      _baseUrl,
                                                    ),
                                                    animeEndpoint:
                                                        widget.endpoint,
                                                  ),
                                            ),
                                          );
                                          await _loadWatchedEpisodes();
                                        },
                                        child: Container(
                                          margin: const EdgeInsets.only(
                                            bottom: 8,
                                          ),
                                          padding: const EdgeInsets.all(14),
                                          decoration: BoxDecoration(
                                            color:
                                                _watchedEpisodes.contains(
                                                      ep.endpoint,
                                                    )
                                                    ? NimexxColors.successSoft
                                                    : NimexxColors.surface,
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                            border: Border.all(
                                              color: _watchedEpisodes.contains(
                                                ep.endpoint,
                                              )
                                                  ? NimexxColors.success
                                                      .withValues(alpha: 0.35)
                                                  : NimexxColors.borderSubtle,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  ep.title,
                                                  style: TextStyle(
                                                    color: _watchedEpisodes
                                                            .contains(ep.endpoint)
                                                        ? NimexxColors.success
                                                        : NimexxColors.textPrimary,
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 15,
                                                  ),
                                                ),
                                              ),
                                              Icon(
                                                _watchedEpisodes
                                                        .contains(ep.endpoint)
                                                    ? Icons.check_circle_rounded
                                                    : Icons.play_arrow_rounded,
                                                color: _watchedEpisodes
                                                        .contains(ep.endpoint)
                                                    ? NimexxColors.success
                                                    : NimexxColors.accentBright,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                                const SizedBox(height: 24),
                                _buildWebSimilarCarousel(anime),
                                const SizedBox(height: 32),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWebSimilarCarousel(AnimeDetail anime) {
    final genreLine = anime.detail.firstWhere(
      (line) => line.toLowerCase().contains('genre'),
      orElse: () => '',
    );
    if (genreLine.isEmpty) return const SizedBox.shrink();
    final parts = genreLine.split(':');
    final rawGenres = parts.length > 1 ? parts.sublist(1).join(':') : genreLine;
    final firstGenre = rawGenres
        .split(RegExp(r'[,/|]'))
        .first
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    if (firstGenre.isEmpty) return const SizedBox.shrink();

    return FutureBuilder<List<AnimeModel>>(
      future: AnimeService().fetchAnimeByGenre(firstGenre, page: 1),
      builder: (context, snap) {
        final items = (snap.data ?? const <AnimeModel>[])
            .where((a) => a.link.trim() != widget.endpoint.trim())
            .take(10)
            .toList();
        if (items.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const NimexxSectionHeader(
              title: 'Mirip Anime Ini',
              fontSize: 20,
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 210,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 14),
                itemBuilder: (_, idx) {
                  final item = items[idx];
                  final img = item.proxyThumb(_baseUrl);
                  return GestureDetector(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => AnimeDetailWeb(
                          endpoint: item.link,
                          title: item.title,
                        ),
                      ),
                    ),
                    child: SizedBox(
                      width: 126,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: img.isNotEmpty
                                  ? Image.network(
                                      img,
                                      fit: BoxFit.cover,
                                      width: double.infinity,
                                      errorBuilder: (_, __, ___) =>
                                          const ColoredBox(
                                            color: NimexxColors.surfaceElevated,
                                          ),
                                    )
                                  : const ColoredBox(
                                      color: NimexxColors.surfaceElevated,
                                    ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: NimexxColors.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
