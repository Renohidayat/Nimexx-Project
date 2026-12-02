import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../model/ongoing_anime.dart';
import '../service/anime_service.dart';
import '../service/remote_config_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/anime_loading_screens.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/common/nimexx_poster_card.dart';
import '../widgets/footer_widget.dart';
import '../widgets/web_app_bar.dart';
import 'anime_detail_page.dart';

class OngoingAnimePage extends StatefulWidget {
  final bool embedded;

  const OngoingAnimePage({super.key, this.embedded = false});

  @override
  State<OngoingAnimePage> createState() => _OngoingAnimePageState();
}

class _OngoingAnimePageState extends State<OngoingAnimePage> {
  static const int _maxPage = 1;
  final Map<int, List<OngoingAnime>> _cache = {};
  int _page = 1;
  bool _busy = false;
  late Future<List<OngoingAnime>> _future;
  int _selectedIndex = 3;

  @override
  void initState() {
    super.initState();
    _load(_page, notify: false);
  }

  void _load(int p, {bool notify = true}) {
    if (_busy || p < 1 || p > _maxPage) return;

    if (_cache.containsKey(p)) {
      if (notify) {
        setState(() {
          _page = p;
          _future = Future.value(_cache[p]);
        });
      } else {
        _page = p;
        _future = Future.value(_cache[p]);
      }
      return;
    }

    final reqFuture = AnimeService().fetchOngoingAnime(p);
    if (notify) {
      setState(() {
        _busy = true;
        _future = reqFuture;
      });
    } else {
      _busy = true;
      _future = reqFuture;
    }

    reqFuture.then((list) {
      _cache[p] = list;
    }).whenComplete(() {
      if (mounted) {
        setState(() {
          _page = p;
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
        Navigator.pushNamed(context, '/list');
        break;
      case 2:
        Navigator.pushNamed(context, '/schedule');
        break;
      case 3:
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
            onRetry: () {
              _cache.clear();
              _load(1);
            },
          );
        }

        final list = snapshot.data ?? [];
        if (list.isEmpty) {
          return ModernLoadingScreens.buildNoDataScreen(
            selectedIndex: _selectedIndex,
            onMenuSelected: widget.embedded ? null : _handleMenuSelected,
            onRetry: () => _load(1),
          );
        }

        return RefreshIndicator(
          color: NimexxColors.accentBright,
          backgroundColor: NimexxColors.surface,
          onRefresh: () async {
            _cache.clear();
            _load(1);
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
                  14,
                ),
                sliver: SliverToBoxAdapter(
                  child: NimexxSectionHeader(
                    title: 'On-Going Anime',
                    badgeText: '${list.length} Judul',
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 60),
                sliver: SliverGrid(
                  delegate: SliverChildBuilderDelegate(
                    (_, i) {
                      final anime = list[i];
                      return NimexxPosterCard(
                        title: anime.title,
                        imageUrl: anime.proxyThumb(RemoteConfigService.baseUrl),
                        topBadge: 'ONGOING',
                        topBadgeColor: NimexxColors.accent,
                        bottomBadge: anime.totalEpisode,
                        bottomIcon: Icons.play_arrow_rounded,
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
              if (_maxPage > 1)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: NimexxPagination(
                      page: _page,
                      max: _maxPage,
                      busy: _busy,
                      onJump: _load,
                    ),
                  ),
                ),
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
                title: 'On-Going Anime',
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
