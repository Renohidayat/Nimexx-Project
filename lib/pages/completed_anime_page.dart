import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../model/ongoing_anime.dart';
import '../service/anime_service.dart';
import '../service/recently_completed_service.dart';
import '../service/remote_config_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/anime_loading_screens.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/common/nimexx_poster_card.dart';
import '../widgets/footer_widget.dart';
import '../widgets/web_app_bar.dart';
import 'anime_detail_page.dart';

class CompletedAnimePage extends StatefulWidget {
  final bool embedded;
  final int initialFilter;

  const CompletedAnimePage({
    super.key,
    this.embedded = false,
    this.initialFilter = 0,
  });

  @override
  State<CompletedAnimePage> createState() => _CompletedAnimePageState();
}

class _CompletedAnimePageState extends State<CompletedAnimePage> {
  final Map<int, List<OngoingAnime>> _cache = {};
  final Map<int, bool> _hasNextCache = {};
  List<OngoingAnime>? _recentCache;
  List<OngoingAnime>? _movieCache;
  late int _filterMode; // 0: Baru Tamat (Ex-Ongoing), 1: Semua Tamat, 2: Movie
  int _page = 1;
  bool _hasNext = true;
  bool _busy = false;
  late Future<List<OngoingAnime>> _future;
  int _selectedIndex = 1;

  @override
  void initState() {
    super.initState();
    _filterMode = widget.initialFilter.clamp(0, 2);
    _loadFilterData(notify: false);
  }

  void _switchFilter(int mode) {
    if (_filterMode == mode) return;
    setState(() {
      _filterMode = mode;
    });
    _loadFilterData(notify: true);
  }

  void _loadFilterData({bool notify = true, bool forceRefresh = false}) {
    if (_filterMode == 0) {
      if (!forceRefresh && _recentCache != null) {
        if (notify) {
          setState(() => _future = Future.value(_recentCache));
        } else {
          _future = Future.value(_recentCache);
        }
        return;
      }
      final req = RecentlyCompletedService.instance
          .fetchRecentlyCompleted(forceRefresh: forceRefresh)
          .then((items) {
        _recentCache = items;
        return items;
      });
      if (notify) {
        setState(() {
          _busy = true;
          _future = req;
        });
      } else {
        _busy = true;
        _future = req;
      }
      req.whenComplete(() {
        if (mounted) setState(() => _busy = false);
      });
      return;
    }

    if (_filterMode == 2) {
      if (!forceRefresh && _movieCache != null) {
        if (notify) {
          setState(() => _future = Future.value(_movieCache));
        } else {
          _future = Future.value(_movieCache);
        }
        return;
      }
      final req = AnimeService().fetchMovieAnime().then((items) {
        _movieCache = items;
        return items;
      });
      if (notify) {
        setState(() {
          _busy = true;
          _future = req;
        });
      } else {
        _busy = true;
        _future = req;
      }
      req.whenComplete(() {
        if (mounted) setState(() => _busy = false);
      });
      return;
    }

    if (forceRefresh) _cache.remove(_page);
    _load(_page, notify: notify);
  }

  void _load(int p, {bool notify = true}) {
    if (_busy || p < 1) return;

    if (_cache.containsKey(p)) {
      if (notify) {
        setState(() {
          _page = p;
          _hasNext = _hasNextCache[p] ?? false;
          _future = Future.value(_cache[p]);
        });
      } else {
        _page = p;
        _hasNext = _hasNextCache[p] ?? false;
        _future = Future.value(_cache[p]);
      }
      return;
    }

    final reqFuture = AnimeService().fetchCompletedAnimePage(p).then((res) {
      _cache[p] = res.items;
      _hasNextCache[p] = res.hasNext;
      return res.items;
    });

    if (notify) {
      setState(() {
        _busy = true;
        _future = reqFuture;
      });
    } else {
      _busy = true;
      _future = reqFuture;
    }

    reqFuture.whenComplete(() {
      if (mounted) {
        setState(() {
          _page = p;
          _hasNext = _hasNextCache[p] ?? false;
          _busy = false;
        });
      }
    });
  }

  void _handleMenuSelected(int index) {
    setState(() => _selectedIndex = index);
    switch (index) {
      case 0:
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
        break;
      case 1:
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
  }

  int _calculateCrossAxisCount(double width) {
    if (width >= 1200) return 6;
    if (width >= 992) return 5;
    if (width >= 768) return 4;
    if (width >= 480) return 3;
    return 2;
  }

  Widget _buildBody(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isMobile = width < 600;
    final crossAxisCount = _calculateCrossAxisCount(width);

    return FutureBuilder<List<OngoingAnime>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return ModernLoadingScreens.buildLoadingScreen(
            selectedIndex: _selectedIndex,
            onMenuSelected: widget.embedded ? null : _handleMenuSelected,
          );
        }
        if (snapshot.hasError) {
          return ModernLoadingScreens.buildErrorScreen(
            snapshot.error.toString(),
            selectedIndex: _selectedIndex,
            onMenuSelected: widget.embedded ? null : _handleMenuSelected,
            onRetry: () => _loadFilterData(notify: true, forceRefresh: true),
          );
        }

        final list = snapshot.data ?? [];
        final isCatalogMode = _filterMode == 1;
        final headerTitle = switch (_filterMode) {
          0 => 'Baru Tamat',
          2 => 'Anime Movie',
          _ => 'Anime Tamat',
        };
        final headerBadge = switch (_filterMode) {
          0 => 'Eks Ongoing',
          2 => '${list.length} Judul',
          _ => 'Halaman $_page',
        };
        final cardBadge = switch (_filterMode) {
          0 => 'BARU TAMAT',
          2 => 'MOVIE',
          _ => 'TAMAT',
        };
        final cardBadgeColor = switch (_filterMode) {
          0 => NimexxColors.success,
          2 => NimexxColors.info,
          _ => const Color(0xFF15803D),
        };

        return RefreshIndicator(
          color: NimexxColors.accentBright,
          backgroundColor: NimexxColors.surface,
          onRefresh: () async {
            _loadFilterData(notify: true, forceRefresh: true);
          },
          child: CustomScrollView(
            slivers: [
              if (kIsWeb && !widget.embedded)
                SliverToBoxAdapter(
                  child: WebAppBar(
                    selectedIndex: _selectedIndex,
                    onSelected: _handleMenuSelected,
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  isMobile ? 16 : 60,
                  widget.embedded ? 12 : 20,
                  isMobile ? 16 : 60,
                  10,
                ),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NimexxSectionHeader(
                        title: headerTitle,
                        badgeText: headerBadge,
                        badgeColor: cardBadgeColor,
                      ),
                      const SizedBox(height: 12),
                      Material(
                        type: MaterialType.transparency,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final opt in const [
                                (0, 'Baru Tamat (Eks Ongoing)'),
                                (1, 'Semua Tamat'),
                                (2, 'Movie'),
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(
                                      opt.$2,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    selected: _filterMode == opt.$1,
                                    selectedColor: NimexxColors.accentBright,
                                    backgroundColor: NimexxColors.surfaceElevated,
                                    labelStyle: TextStyle(
                                      color: _filterMode == opt.$1
                                          ? Colors.white
                                          : NimexxColors.textSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    onSelected: (_) => _switchFilter(opt.$1),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (list.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: ModernLoadingScreens.buildNoDataScreen(
                    selectedIndex: _selectedIndex,
                    onMenuSelected:
                        widget.embedded ? null : _handleMenuSelected,
                    onRetry: () =>
                        _loadFilterData(notify: true, forceRefresh: true),
                  ),
                )
              else ...[
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 60),
                  sliver: SliverGrid(
                    delegate: SliverChildBuilderDelegate(
                      (_, i) {
                        final anime = list[i];
                        return NimexxPosterCard(
                          title: anime.title,
                          imageUrl:
                              anime.proxyThumb(RemoteConfigService.baseUrl),
                          topBadge: cardBadge,
                          topBadgeColor: cardBadgeColor,
                          bottomBadge: anime.totalEpisode,
                          bottomIcon: Icons.check_circle_outline_rounded,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  AnimeDetailPage(endpoint: anime.endpoint),
                            ),
                          ),
                        );
                      },
                      childCount: list.length,
                    ),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.56,
                    ),
                  ),
                ),
                if (isCatalogMode)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: NimexxPagination(
                        page: _page,
                        max: _hasNext ? _page + 1 : _page,
                        busy: _busy,
                        onJump: _load,
                      ),
                    ),
                  ),
              ],
              SliverToBoxAdapter(
                child: SizedBox(
                  height: widget.embedded ? NimexxTokens.bottomBarClearance : 28,
                ),
              ),
              if (kIsWeb && !widget.embedded)
                const SliverToBoxAdapter(child: FooterWidget()),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return _buildBody(context);
    }

    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      appBar: !kIsWeb
          ? AppBar(
              backgroundColor: NimexxColors.canvas,
              title: const NimexxSectionHeader(
                title: 'Anime Tamat',
                fontSize: 18,
              ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.search_rounded),
                  tooltip: 'Cari Anime',
                  onPressed: () => Navigator.pushNamed(context, '/search'),
                ),
              ],
            )
          : null,
      body: _buildBody(context),
    );
  }
}
