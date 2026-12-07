import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../model/anime_list_item.dart';
import '../service/anime_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/anime_loading_screens.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/footer_widget.dart';
import '../widgets/web_app_bar.dart';
import 'anime_detail_page.dart';

class AnimeListPage extends StatefulWidget {
  final bool embedded;

  const AnimeListPage({super.key, this.embedded = false});

  @override
  State<AnimeListPage> createState() => _AnimeListPageState();
}

class _AnimeListPageState extends State<AnimeListPage> {
  static const List<String> _allLetters = [
    '#', 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M',
    'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z',
  ];

  late Future<List<AnimeListItem>> _animeListFuture;
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _letterKeys = {};
  final Map<String, List<AnimeListItem>> _letterCache = {};

  List<AnimeListItem> _animeList = [];
  List<AnimeListItem> _filteredAnimeList = [];
  String? _selectedLetter;
  int _selectedIndex = 1;

  @override
  void initState() {
    super.initState();
    _animeListFuture = AnimeService().fetchAnimeList().then((data) {
      _animeList = data;
      _filteredAnimeList = data;
      return data;
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToLetter(String letter) {
    final key = _letterKeys[letter];
    if (key != null && key.currentContext != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Scrollable.ensureVisible(
          key.currentContext!,
          duration: NimexxTokens.animSlow,
          alignment: 0,
          curve: NimexxTokens.curveStandard,
        );
      });
    }
  }

  Future<void> _filterAnimeByCharacter(String character) async {
    if (_selectedLetter == character) {
      setState(() {
        _selectedLetter = null;
        _filteredAnimeList = _animeList;
      });
      return;
    }

    setState(() => _selectedLetter = character);

    if (_letterCache.containsKey(character)) {
      setState(() => _filteredAnimeList = _letterCache[character]!);
      _scrollToLetter(character);
      return;
    }

    try {
      final fetched = await AnimeService().fetchAnimeList(letter: character);
      if (mounted) {
        _letterCache[character] = fetched;
        setState(() => _filteredAnimeList = fetched);
        _scrollToLetter(character);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (character == '#') {
          _filteredAnimeList = _animeList.where((anime) {
            final firstChar = anime.title.trim();
            return firstChar.isEmpty ||
                !RegExp(r'[A-Za-z]').hasMatch(firstChar[0]);
          }).toList();
        } else {
          _filteredAnimeList = _animeList.where((anime) {
            final firstChar = anime.title.trim();
            return firstChar.isNotEmpty &&
                firstChar.toUpperCase().startsWith(character.toUpperCase());
          }).toList();
        }
      });
    }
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

  Widget _buildAZBar(List<String> letters) {
    return Container(
      decoration: const BoxDecoration(
        color: NimexxColors.canvas,
        border: Border(bottom: BorderSide(color: NimexxColors.borderSubtle)),
      ),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        scrollDirection: Axis.horizontal,
        itemCount: letters.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final letter = letters[index];
          final isSelected = _selectedLetter == letter;
          return NimexxAnimatedPress(
            onTap: () => _filterAnimeByCharacter(letter),
            child: AnimatedContainer(
              duration: NimexxTokens.animFast,
              constraints: const BoxConstraints(minWidth: 38),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected
                    ? NimexxColors.accent
                    : NimexxColors.surface,
                borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
                border: Border.all(
                  color: isSelected
                      ? NimexxColors.accentBright
                      : NimexxColors.borderSubtle,
                ),
              ),
              child: Text(
                letter,
                style: NimexxTypography.label(
                  color: isSelected
                      ? Colors.white
                      : NimexxColors.textSecondary,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    return FutureBuilder<List<AnimeListItem>>(
      future: _animeListFuture,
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
                _animeListFuture = AnimeService().fetchAnimeList().then((data) {
                  _animeList = data;
                  _filteredAnimeList = data;
                  return data;
                });
              });
            },
          );
        }
        if (!snapshot.hasData || snapshot.data!.isEmpty) {
          return ModernLoadingScreens.buildNoDataScreen(
            selectedIndex: _selectedIndex,
            onMenuSelected: widget.embedded ? null : _handleMenuSelected,
          );
        }

        final groupedAnime = <String, List<AnimeListItem>>{};
        for (var anime in _filteredAnimeList) {
          final firstChar = anime.title.trim().isNotEmpty
              ? anime.title.trim()[0].toUpperCase()
              : '#';
          final key = RegExp(r'[A-Z]').hasMatch(firstChar) ? firstChar : '#';
          groupedAnime.putIfAbsent(key, () => []).add(anime);
        }

        final sortedKeys = groupedAnime.keys.toList()
          ..sort((a, b) {
            if (a == '#') return 1;
            if (b == '#') return -1;
            return a.compareTo(b);
          });

        return CustomScrollView(
          controller: _scrollController,
          slivers: [
            if (kIsWeb && !widget.embedded)
              SliverToBoxAdapter(
                child: WebAppBar(
                  selectedIndex: _selectedIndex,
                  onSelected: _handleMenuSelected,
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  widget.embedded ? 12 : 20,
                  16,
                  10,
                ),
                child: NimexxSectionHeader(
                  title: 'Anime List',
                  badgeText: _selectedLetter != null
                      ? 'Huruf $_selectedLetter'
                      : '${_filteredAnimeList.length} Judul',
                ),
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _SliverAppBarDelegate(
                minHeight: 50,
                maxHeight: 50,
                child: _buildAZBar(_allLetters),
              ),
            ),
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final letter = sortedKeys[index];
                  final sectionKey = _letterKeys.putIfAbsent(
                    letter,
                    () => GlobalKey(),
                  );
                  final animeGroup = groupedAnime[letter]!;

                  return Padding(
                    key: sectionKey,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 18, bottom: 8),
                          child: Row(
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: NimexxColors.accentSoft,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  letter,
                                  style: NimexxTypography.label(
                                    color: NimexxColors.accentBright,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                '${animeGroup.length} Anime',
                                style: NimexxTypography.caption(),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          decoration: BoxDecoration(
                            color: NimexxColors.surface,
                            borderRadius: BorderRadius.circular(
                              NimexxTokens.radiusMd,
                            ),
                            border: Border.all(color: NimexxColors.borderSubtle),
                          ),
                          child: ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: animeGroup.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (_, idx) {
                              final anime = animeGroup[idx];
                              return ListTile(
                                dense: false,
                                title: Text(
                                  anime.title,
                                  style: NimexxTypography.body(
                                    color: NimexxColors.textPrimary,
                                  ).copyWith(fontWeight: FontWeight.w500),
                                ),
                                trailing: const Icon(
                                  Icons.chevron_right_rounded,
                                  color: NimexxColors.textMuted,
                                  size: 20,
                                ),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => AnimeDetailPage(
                                      endpoint: anime.endpoint,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  );
                },
                childCount: sortedKeys.length,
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
                title: 'Anime List',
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

class _SliverAppBarDelegate extends SliverPersistentHeaderDelegate {
  final double minHeight;
  final double maxHeight;
  final Widget child;

  _SliverAppBarDelegate({
    required this.minHeight,
    required this.maxHeight,
    required this.child,
  });

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return SizedBox.expand(child: child);
  }

  @override
  double get maxExtent => maxHeight;

  @override
  double get minExtent => minHeight;

  @override
  bool shouldRebuild(covariant _SliverAppBarDelegate oldDelegate) => true;
}
