import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../model/genre_model.dart';
import '../service/anime_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/anime_loading_screens.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/footer_widget.dart';
import '../widgets/web_app_bar.dart';
import 'genre_anime_page.dart';

class GenreListPage extends StatefulWidget {
  final bool embedded;

  const GenreListPage({super.key, this.embedded = false});

  @override
  State<GenreListPage> createState() => _GenreListPageState();
}

class _GenreListPageState extends State<GenreListPage> {
  final AnimeService _service = AnimeService();
  late Future<List<GenreModel>> _genres;
  int _selectedIndex = 4;

  @override
  void initState() {
    super.initState();
    _genres = _service.fetchGenres();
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
        Navigator.pushNamed(context, '/ongoing');
        break;
      case 4:
        break;
      case 5:
        Navigator.pushNamed(context, '/search');
        break;
    }
  }

  int _calculateCrossAxisCount(double width) {
    if (width >= 1200) return 5;
    if (width >= 900) return 4;
    if (width >= 600) return 3;
    return 2;
  }

  Widget _buildBody(BuildContext context) {
    return FutureBuilder<List<GenreModel>>(
      future: _genres,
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
              setState(() {
                _genres = _service.fetchGenres();
              });
            },
          );
        }

        final list = snapshot.data ?? [];
        if (list.isEmpty) {
          return ModernLoadingScreens.buildNoDataScreen(
            selectedIndex: _selectedIndex,
            onMenuSelected: widget.embedded ? null : _handleMenuSelected,
            onRetry: () {
              setState(() {
                _genres = _service.fetchGenres();
              });
            },
          );
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final crossAxisCount =
                _calculateCrossAxisCount(constraints.maxWidth);
            final isMobile = constraints.maxWidth < 600;

            return RefreshIndicator(
              color: NimexxColors.accentBright,
              backgroundColor: NimexxColors.surface,
              onRefresh: () async {
                setState(() {
                  _genres = _service.fetchGenres();
                });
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
                        title: 'Daftar Genre',
                        badgeText: '${list.length} Kategori',
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding:
                        EdgeInsets.symmetric(horizontal: isMobile ? 16 : 60),
                    sliver: SliverGrid(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final genre = list[index];
                          return NimexxAnimatedPress(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => GenreAnimePage(
                                  endpoint: genre.endpoint,
                                  title: genre.genre,
                                ),
                              ),
                            ),
                            child: Container(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              decoration: BoxDecoration(
                                color: NimexxColors.surface,
                                borderRadius: BorderRadius.circular(
                                  NimexxTokens.radiusMd,
                                ),
                                border: Border.all(
                                  color: NimexxColors.borderSubtle,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(
                                      color: NimexxColors.accentSoft,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Icon(
                                      Icons.local_offer_outlined,
                                      size: 16,
                                      color: NimexxColors.accentBright,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      genre.genre,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NimexxTypography.label(),
                                    ),
                                  ),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    size: 18,
                                    color: NimexxColors.textMuted,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                        childCount: list.length,
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        childAspectRatio: 3.0,
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: widget.embedded
                          ? NimexxTokens.bottomBarClearance
                          : 28,
                    ),
                  ),
                  if (kIsWeb && !widget.embedded)
                    const SliverToBoxAdapter(child: FooterWidget()),
                ],
              ),
            );
          },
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
              title: const NimexxSectionHeader(title: 'Genre Anime', fontSize: 18),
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
