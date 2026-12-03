import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:rxdart/rxdart.dart';
import '../model/genre_model.dart';
import '../model/search_anime_item.dart';
import '../service/anime_service.dart';
import '../service/remote_config_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/common/nimexx_state_view.dart';
import 'anime_detail_page.dart';
import 'explore_page.dart';
import 'user_search_page.dart';

class SearchPage extends StatefulWidget {
  final bool embedded;
  final String? initialQuery;

  const SearchPage({
    super.key,
    this.embedded = false,
    this.initialQuery,
  });

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _inputCtrl = TextEditingController();
  final _queryStream = BehaviorSubject<String>();
  final _focusNode = FocusNode();
  late final StreamSubscription _listener;

  Future<List<SearchAnimeItem>>? _future;
  Future<List<GenreModel>>? _genresFuture;
  bool _isSearching = false;
  final Set<String> _selectedGenreEndpoints = {};
  String _statusFilter = 'all';

  bool get _isWeb => MediaQuery.of(context).size.width > 900;
  bool get _isTablet =>
      MediaQuery.of(context).size.width > 600 &&
      MediaQuery.of(context).size.width <= 900;

  @override
  void initState() {
    super.initState();
    _genresFuture = AnimeService().fetchGenres();

    _listener = _queryStream
        .map(_normalize)
        .where((q) => q.length >= 3)
        .distinct()
        .debounceTime(const Duration(milliseconds: 300))
        .listen(_search);

    _inputCtrl.addListener(() {
      if (mounted) setState(() {});
    });

    final seed = (widget.initialQuery ?? '').trim();
    if (seed.isNotEmpty) {
      _inputCtrl.text = seed;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search(seed);
      });
    }
  }

  static String _normalize(String q) =>
      q.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), '').trim();

  void _search(String q) {
    if (!mounted || q.trim().isEmpty) return;
    setState(() {
      _future = AnimeService().searchAnime(q);
      _isSearching = true;
    });
  }

  void _clearSearch() {
    _inputCtrl.clear();
    _focusNode.requestFocus();
    setState(() {
      _future = null;
      _isSearching = false;
    });
  }

  @override
  void dispose() {
    _listener.cancel();
    _queryStream.close();
    _inputCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: _isWeb ? 1160 : double.infinity),
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _buildSearchHeader()),
              SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: _isWeb ? 24 : (_isTablet ? 20 : 16),
                  vertical: 8,
                ),
                sliver: SliverToBoxAdapter(child: _buildContent()),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: widget.embedded
                      ? NimexxTokens.bottomBarClearance
                      : 28,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (widget.embedded) {
      return DecoratedBox(
        decoration: const BoxDecoration(gradient: NimexxColors.canvasGradient),
        child: content,
      );
    }

    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: NimexxColors.canvasGradient),
        child: content,
      ),
    );
  }

  Widget _buildSearchHeader() {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        _isWeb ? 24 : 16,
        12,
        _isWeb ? 24 : 16,
        12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (!widget.embedded && Navigator.canPop(context)) ...[
                NimexxIconButton(
                  icon: Icons.arrow_back_ios_new_rounded,
                  iconSize: 18,
                  onTap: () => Navigator.pop(context),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  'Cari Anime',
                  style: NimexxTypography.headline(),
                ),
              ),
              NimexxIconButton(
                icon: Icons.person_search_rounded,
                tooltip: 'Cari Pengguna',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const UserSearchPage()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildSearchField(),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    return Container(
      height: 50,
      decoration: BoxDecoration(
        color: NimexxColors.surfaceElevated,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
        border: Border.all(
          color: _focusNode.hasFocus
              ? NimexxColors.accentBright
              : NimexxColors.borderSubtle,
          width: _focusNode.hasFocus ? 1.5 : 1.0,
        ),
      ),
      child: TextField(
        controller: _inputCtrl,
        focusNode: _focusNode,
        style: NimexxTypography.body(color: NimexxColors.textPrimary)
            .copyWith(fontSize: 15),
        decoration: InputDecoration(
          filled: false,
          hintText: 'Ketik judul anime minimal 3 huruf...',
          hintStyle: NimexxTypography.body(color: NimexxColors.textMuted),
          prefixIcon: _isSearching
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: NimexxColors.accentBright,
                    ),
                  ),
                )
              : const Icon(
                  Icons.search_rounded,
                  color: NimexxColors.textSecondary,
                ),
          suffixIcon: _inputCtrl.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(
                    Icons.clear_rounded,
                    color: NimexxColors.textSecondary,
                  ),
                  onPressed: _clearSearch,
                ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
        onChanged: _queryStream.add,
        onSubmitted: _search,
      ),
    );
  }

  Widget _buildContent() {
    if (_future == null) return _buildDiscoveryState();

    return FutureBuilder<List<SearchAnimeItem>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return NimexxStateViews.listSkeleton(count: 6);
        }

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _isSearching) {
            setState(() => _isSearching = false);
          }
        });

        if (snapshot.hasError) {
          return NimexxStateViews.errorView(
            title: 'Pencarian Gagal',
            message: 'Tidak dapat mengambil hasil pencarian saat ini.',
            onRetry: () => _search(_inputCtrl.text),
          );
        }

        final results = snapshot.data ?? [];
        if (results.isEmpty) {
          return NimexxStateViews.emptyView(
            icon: Icons.search_off_rounded,
            title: 'Anime Tidak Ditemukan',
            subtitle: 'Coba kata kunci lain atau jelajahi berdasarkan genre.',
            actionLabel: 'Reset Pencarian',
            onAction: _clearSearch,
          );
        }

        return _buildResultsList(results);
      },
    );
  }

  Future<void> _applyMultiTagFilter() async {
    if (_selectedGenreEndpoints.isEmpty) {
      _clearSearch();
      return;
    }
    setState(() {
      _isSearching = true;
      _future = _runMultiTagQuery();
    });
  }

  Future<List<SearchAnimeItem>> _runMultiTagQuery() async {
    final endpoints = _selectedGenreEndpoints.take(3).toList();
    final lists = await Future.wait(
      endpoints.map((ep) => AnimeService().fetchAnimeByGenre(ep, page: 1)),
    );
    if (lists.isEmpty) return const [];

    final firstItems = lists.first;
    final intersection = <SearchAnimeItem>[];
    final unionFallback = <SearchAnimeItem>[];
    final seenUnion = <String>{};

    for (final list in lists) {
      for (final a in list) {
        final normLink = a.link.trim().toLowerCase();
        if (seenUnion.add(normLink)) {
          unionFallback.add(
            SearchAnimeItem(
              title: a.title,
              thumb: a.thumb,
              endpoint: a.link,
              status: const [],
              genres: endpoints,
              rating: '',
            ),
          );
        }
      }
    }

    for (final a in firstItems) {
      final normLink = a.link.trim().toLowerCase();
      final matchesAll = lists.every(
        (list) => list.any((b) => b.link.trim().toLowerCase() == normLink),
      );
      if (matchesAll) {
        intersection.add(
          SearchAnimeItem(
            title: a.title,
            thumb: a.thumb,
            endpoint: a.link,
            status: const [],
            genres: endpoints,
            rating: '',
          ),
        );
      }
    }

    final baseResults = intersection.isNotEmpty ? intersection : unionFallback;
    if (_statusFilter == 'all') return baseResults;

    try {
      final filterEndpoints = <String>{};
      if (_statusFilter == 'ongoing') {
        final ongoing = await AnimeService().fetchOngoingAnime(1);
        filterEndpoints.addAll(ongoing.map((e) => e.endpoint.trim().toLowerCase()));
      } else if (_statusFilter == 'tamat') {
        final completed = await AnimeService().fetchCompletedAnime(1);
        filterEndpoints.addAll(completed.map((e) => e.endpoint.trim().toLowerCase()));
      }
      final filtered = baseResults
          .where((item) => filterEndpoints.contains(item.endpoint.trim().toLowerCase()))
          .toList();
      if (filtered.isNotEmpty) return filtered;
    } catch (_) {}
    return baseResults;
  }

  Widget _buildDiscoveryState() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        const NimexxSectionHeader(title: 'Akses Cepat'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            NimexxFilterChip(
              label: 'Sedang Tayang',
              icon: Icons.play_circle_outline_rounded,
              selected: false,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const ExplorePage(initialTab: 0),
                ),
              ),
            ),
            NimexxFilterChip(
              label: 'Anime Tamat',
              icon: Icons.check_circle_outline_rounded,
              selected: false,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const ExplorePage(initialTab: 1),
                ),
              ),
            ),
            NimexxFilterChip(
              label: 'Jadwal Rilis',
              icon: Icons.calendar_today_outlined,
              selected: false,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const ExplorePage(initialTab: 2),
                ),
              ),
            ),
            NimexxFilterChip(
              label: 'Cari Pengguna',
              icon: Icons.people_outline_rounded,
              selected: false,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const UserSearchPage()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),
        Row(
          children: [
            const Expanded(
              child: NimexxSectionHeader(title: 'Telusuri & Filter Multi-Tag'),
            ),
            if (_selectedGenreEndpoints.isNotEmpty)
              ElevatedButton(
                onPressed: _applyMultiTagFilter,
                style: ElevatedButton.styleFrom(
                  backgroundColor: NimexxColors.accentBright,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                ),
                child: Text(
                  'Cari (${_selectedGenreEndpoints.length})',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final st in const [
                ('all', 'Semua Status'),
                ('ongoing', 'Ongoing'),
                ('tamat', 'Tamat'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: NimexxFilterChip(
                    label: st.$2,
                    selected: _statusFilter == st.$1,
                    onTap: () => setState(() => _statusFilter = st.$1),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        FutureBuilder<List<GenreModel>>(
          future: _genresFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: List.generate(
                  10,
                  (_) => NimexxStateViews.shimmerBox(
                    width: 88,
                    height: 36,
                    radius: NimexxTokens.radiusPill,
                  ),
                ),
              );
            }

            if (snapshot.hasError ||
                !snapshot.hasData ||
                snapshot.data!.isEmpty) {
              return Text(
                'Daftar genre belum tersedia.',
                style: NimexxTypography.body(),
              );
            }

            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: snapshot.data!.map((genre) {
                final isSelected =
                    _selectedGenreEndpoints.contains(genre.endpoint);
                return NimexxFilterChip(
                  label: genre.genre,
                  selected: isSelected,
                  onTap: () {
                    setState(() {
                      if (isSelected) {
                        _selectedGenreEndpoints.remove(genre.endpoint);
                      } else if (_selectedGenreEndpoints.length < 3) {
                        _selectedGenreEndpoints.add(genre.endpoint);
                      }
                    });
                  },
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }

  Widget _buildResultsList(List<SearchAnimeItem> results) {
    final isWide = _isWeb || _isTablet;
    if (!isWide) {
      return ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: results.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) => _SearchResultCard(item: results[i]),
      );
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 2.9,
        crossAxisSpacing: 16,
        mainAxisSpacing: 12,
      ),
      itemCount: results.length,
      itemBuilder: (_, i) => _SearchResultCard(item: results[i]),
    );
  }
}

class _SearchResultCard extends StatelessWidget {
  final SearchAnimeItem item;

  const _SearchResultCard({required this.item});

  @override
  Widget build(BuildContext context) {
    return NimexxAnimatedPress(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AnimeDetailPage(endpoint: item.endpoint),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: NimexxColors.surface,
          borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
          border: Border.all(color: NimexxColors.borderSubtle),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
              child: SizedBox(
                width: 78,
                height: 108,
                child: CachedNetworkImage(
                  imageUrl: item.proxyThumb(RemoteConfigService.baseUrl),
                  fit: BoxFit.cover,
                  memCacheWidth: 240,
                  placeholder: (_, __) =>
                      const ColoredBox(color: NimexxColors.surfaceElevated),
                  errorWidget: (_, __, ___) => const ColoredBox(
                    color: NimexxColors.surfaceElevated,
                    child: Icon(
                      Icons.movie_outlined,
                      color: NimexxColors.textMuted,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NimexxTypography.subtitle(),
                  ),
                  const SizedBox(height: 8),
                  if (item.genres.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: item.genres.take(2).map((g) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: NimexxColors.accentSoft,
                            borderRadius:
                                BorderRadius.circular(NimexxTokens.radiusXs),
                          ),
                          child: Text(
                            g,
                            style: NimexxTypography.caption(
                              color: NimexxColors.accentBright,
                            ).copyWith(fontSize: 11),
                          ),
                        );
                      }).toList(),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (item.rating.isNotEmpty && item.rating != 'N/A') ...[
                        const Icon(
                          Icons.star_rounded,
                          size: 15,
                          color: NimexxColors.warning,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          item.rating,
                          style: NimexxTypography.numeric(
                            fontSize: 12,
                            color: NimexxColors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      if (item.status.isNotEmpty)
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: NimexxColors.surfaceElevated,
                              borderRadius:
                                  BorderRadius.circular(NimexxTokens.radiusXs),
                              border:
                                  Border.all(color: NimexxColors.borderSubtle),
                            ),
                            child: Text(
                              item.status.first,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NimexxTypography.caption(
                                color: NimexxColors.textSecondary,
                              ).copyWith(fontSize: 11),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              Icons.chevron_right_rounded,
              color: NimexxColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}
