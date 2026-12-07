import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../model/anime_model.dart';
import '../service/anime_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/anime_loading_screens.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/common/nimexx_poster_card.dart';
import '../widgets/footer_widget.dart';
import '../widgets/web_app_bar.dart';
import 'anime_detail_page.dart';

class GenreAnimePage extends StatefulWidget {
  final String endpoint;
  final String title;

  const GenreAnimePage({
    super.key,
    required this.endpoint,
    required this.title,
  });

  @override
  State<GenreAnimePage> createState() => _GenreAnimePageState();
}

class _GenreAnimePageState extends State<GenreAnimePage> {
  final AnimeService _service = AnimeService();
  final ScrollController _scrollController = ScrollController();

  final List<AnimeModel> _animeList = [];
  int _currentPage = 1;
  bool _isLoading = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchAnime();

    _scrollController.addListener(() {
      if (_scrollController.position.pixels >=
              _scrollController.position.maxScrollExtent - 140 &&
          !_isLoading &&
          _hasMore) {
        _fetchAnime();
      }
    });
  }

  Future<void> _fetchAnime() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final result = await _service.fetchAnimeByGenrePage(
        widget.endpoint,
        page: _currentPage,
      );

      if (mounted) {
        setState(() {
          _animeList.addAll(result.items);
          _hasMore = result.hasNext && result.items.isNotEmpty;
          if (_hasMore) _currentPage++;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _hasMore = false;
          _isLoading = false;
        });
      }
    }
  }

  void _onWebNavSelected(int index) {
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

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isMobile = width < 600;
    final crossAxisCount = width >= 1200
        ? 6
        : width >= 992
            ? 5
            : width >= 768
                ? 4
                : width >= 480
                    ? 3
                    : 2;

    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      appBar: !kIsWeb
          ? AppBar(
              backgroundColor: NimexxColors.canvas,
              title: NimexxSectionHeader(title: widget.title, fontSize: 18),
              actions: [
                IconButton(
                  icon: const Icon(Icons.search_rounded),
                  tooltip: 'Cari Anime',
                  onPressed: () => Navigator.pushNamed(context, '/search'),
                ),
              ],
            )
          : null,
      body: _animeList.isEmpty && _isLoading
          ? ModernLoadingScreens.buildLoadingScreen()
          : _animeList.isEmpty && _error != null
              ? ModernLoadingScreens.buildErrorScreen(
                  _error!,
                  onRetry: () {
                    _currentPage = 1;
                    _fetchAnime();
                  },
                )
              : CustomScrollView(
                  controller: _scrollController,
                  slivers: [
                    if (kIsWeb)
                      SliverToBoxAdapter(
                        child: WebAppBar(
                          selectedIndex: 4,
                          onSelected: _onWebNavSelected,
                        ),
                      ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        isMobile ? 16 : 60,
                        16,
                        isMobile ? 16 : 60,
                        14,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: NimexxSectionHeader(
                          title: 'Genre ${widget.title}',
                          badgeText: '${_animeList.length} Judul',
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.symmetric(
                        horizontal: isMobile ? 16 : 60,
                      ),
                      sliver: SliverGrid(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final anime = _animeList[index];
                            final slug =
                                anime.link.replaceFirst(RegExp(r'^/+'), '');
                            return NimexxPosterCard(
                              title: anime.title,
                              imageUrl: kIsWeb
                                  ? anime.proxyThumb(_service.baseUrl)
                                  : anime.thumb,
                              onTap: () {
                                if (slug.isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Link anime tidak tersedia.'),
                                    ),
                                  );
                                  return;
                                }
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        AnimeDetailPage(endpoint: slug),
                                  ),
                                );
                              },
                            );
                          },
                          childCount: _animeList.length,
                        ),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: crossAxisCount,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.56,
                        ),
                      ),
                    ),
                    if (_isLoading)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: NimexxColors.accentBright,
                              strokeWidth: 2.5,
                            ),
                          ),
                        ),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 28)),
                    if (kIsWeb) const SliverToBoxAdapter(child: FooterWidget()),
                  ],
                ),
    );
  }
}
