import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../pages/anime_detail_page.dart';
import '../pages/search_page.dart';
import '../service/anilist_discovery_service.dart';
import '../service/anime_service.dart';
import '../theme/nimexx_theme.dart';
import 'common/nimexx_components.dart';

/// Home discovery bar offering AniList Seasonal highlights and an interactive
/// "Animatch" mood picker dialog.
class HomeDiscoverySection extends StatefulWidget {
  const HomeDiscoverySection({super.key});

  @override
  State<HomeDiscoverySection> createState() => _HomeDiscoverySectionState();
}

class _HomeDiscoverySectionState extends State<HomeDiscoverySection> {
  final AniListDiscoveryService _discovery = AniListDiscoveryService();
  late final Future<List<DiscoveryAnimeCard>> _seasonalFuture =
      _discovery.fetchSeasonalAnime();

  Future<void> _openDiscoveryAnime(DiscoveryAnimeCard item) async {
    final resolvedEp = (item.ylnimeEndpoint ?? '').trim();
    if (resolvedEp.isNotEmpty) {
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AnimeDetailPage(
            endpoint: resolvedEp,
            title: item.ylnimeTitle ?? item.title,
          ),
        ),
      );
      return;
    }

    // Attempt live YLnime search fallback before falling back to SearchPage.
    final service = AnimeService();
    final queries = AniListDiscoveryService.buildSearchQueries(
      item.title,
      item.altTitles,
    );
    for (final q in queries.take(2)) {
      try {
        final results = await service.searchAnime(q);
        if (results.isNotEmpty && mounted) {
          final catalog = results
              .map((s) => (endpoint: s.endpoint, title: s.title, thumb: s.thumb))
              .toList();
          final best = AniListDiscoveryService.findBestCatalogMatch(
            [item.title, ...item.altTitles],
            catalog,
          );
          final pick = best ?? catalog.first;
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => AnimeDetailPage(
                endpoint: pick.endpoint,
                title: pick.title,
              ),
            ),
          );
          return;
        }
      } catch (_) {}
    }

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SearchPage(initialQuery: item.title)),
    );
  }

  Future<void> _openAnimatchSheet() async {
    const moods = [
      ('hype', 'Hype & Action', Icons.local_fire_department_rounded),
      ('chill', 'Santai & Komedi', Icons.coffee_rounded),
      ('twist', 'Misteri & Plot Twist', Icons.psychology_rounded),
      ('feels', 'Drama & Baper', Icons.favorite_rounded),
      ('fantasy', 'Fantasy & Isekai', Icons.auto_awesome_rounded),
    ];

    String selectedMood = 'hype';
    List<DiscoveryAnimeCard>? results;
    bool loading = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NimexxColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> roll() async {
            setModalState(() => loading = true);
            final picks = await _discovery.pickAnimatchByMood(selectedMood);
            if (ctx.mounted) {
              setModalState(() {
                results = picks;
                loading = false;
              });
            }
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.casino_rounded, color: NimexxColors.accentBright),
                      SizedBox(width: 8),
                      Text(
                        'Animatch • Bingung Nonton Apa?',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Pilih mood kamu sekarang, biar Nimexx carikan tontonan terbaik:',
                    style: TextStyle(color: Colors.grey[400], fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final m in moods)
                        ChoiceChip(
                          avatar: Icon(m.$3, size: 15, color: Colors.white),
                          label: Text(m.$2, style: const TextStyle(fontSize: 12)),
                          selected: selectedMood == m.$1,
                          selectedColor: NimexxColors.accentBright,
                          backgroundColor: NimexxColors.surfaceElevated,
                          labelStyle: const TextStyle(color: Colors.white),
                          onSelected: (_) =>
                              setModalState(() => selectedMood = m.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: loading ? null : roll,
                      icon: loading
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.shuffle_rounded),
                      label: Text(loading ? 'Mengacak...' : 'Pilihkan Anime!'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: NimexxColors.accentBright,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                  if (results != null && results!.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    for (final item in results!)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 44,
                            height: 60,
                            child: item.imageUrl.isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: item.imageUrl,
                                    fit: BoxFit.cover,
                                    memCacheWidth: 180,
                                  )
                                : const ColoredBox(color: NimexxColors.surfaceElevated),
                          ),
                        ),
                        title: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '${item.score != null ? '★ ${item.score!.toStringAsFixed(1)} • ' : ''}${item.genres.take(2).join(', ')}',
                          style: TextStyle(color: Colors.grey[400], fontSize: 11.5),
                        ),
                        trailing: const Icon(
                          Icons.play_circle_outline_rounded,
                          color: NimexxColors.accentBright,
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          _openDiscoveryAnime(item);
                        },
                      ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (season, year) = AniListDiscoveryService.currentSeason();
    return FutureBuilder<List<DiscoveryAnimeCard>>(
      future: _seasonalFuture,
      builder: (context, snapshot) {
        final items = snapshot.data ?? const [];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: NimexxSectionHeader(
                      title: 'Musiman ($season $year)',
                    ),
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Icons.casino_rounded,
                        size: 16, color: NimexxColors.accentBright),
                    label: const Text(
                      'Animatch',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    backgroundColor: NimexxColors.surfaceElevated,
                    side: BorderSide(
                      color: NimexxColors.accentBright.withValues(alpha: 0.45),
                    ),
                    onPressed: _openAnimatchSheet,
                  ),
                ],
              ),
            ),
            if (items.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 196,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (_, idx) {
                    final item = items[idx];
                    return GestureDetector(
                      onTap: () => _openDiscoveryAnime(item),
                      child: SizedBox(
                        width: 120,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (item.imageUrl.isNotEmpty)
                                      CachedNetworkImage(
                                        imageUrl: item.imageUrl,
                                        fit: BoxFit.cover,
                                        memCacheWidth: 320,
                                      )
                                    else
                                      const ColoredBox(color: NimexxColors.surfaceElevated),
                                    if (item.score != null)
                                      Positioned(
                                        top: 6,
                                        left: 6,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.black87,
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            '★ ${item.score!.toStringAsFixed(1)}',
                                            style: const TextStyle(
                                              color: Colors.amber,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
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
          ],
        );
      },
    );
  }
}
