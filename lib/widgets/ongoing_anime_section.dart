import 'package:flutter/material.dart';
import '../model/ongoing_anime.dart';
import '../pages/anime_detail_page.dart';
import '../pages/explore_page.dart';
import '../service/anime_service.dart';
import '../service/remote_config_service.dart';
import '../theme/nimexx_theme.dart';
import 'common/nimexx_components.dart';
import 'common/nimexx_poster_card.dart';
import 'common/nimexx_state_view.dart';

class OngoingAnimeSection extends StatefulWidget {
  const OngoingAnimeSection({super.key});

  @override
  State<OngoingAnimeSection> createState() => _OngoingAnimeSectionState();
}

class _OngoingAnimeSectionState extends State<OngoingAnimeSection> {
  late final Future<List<OngoingAnime>> _future;

  @override
  void initState() {
    super.initState();
    _future = AnimeService().fetchOngoingAnime(1);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final horizontalPadding = width < 600 ? 16.0 : 100.0;
    final cardWidth = width < 600 ? 132.0 : 184.0;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NimexxSectionHeader(
            title: 'On-Going Anime',
            actionLabel: 'Lihat Semua',
            onActionTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const ExplorePage(initialTab: 0),
                ),
              );
            },
          ),
          const SizedBox(height: 14),
          FutureBuilder<List<OngoingAnime>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return NimexxStateViews.horizontalRailSkeleton(
                  width: cardWidth,
                );
              }
              if (snapshot.hasError) {
                return NimexxStateViews.errorView(
                  message: 'Gagal memuat daftar anime ongoing.',
                );
              }

              final list = snapshot.data ?? [];
              if (list.isEmpty) {
                return NimexxStateViews.emptyView(
                  title: 'Belum Ada Ongoing',
                  subtitle: 'Daftar anime sedang tayang belum tersedia.',
                );
              }

              final displayedList = list.take(24).toList();

              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: displayedList.map((anime) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: NimexxPosterCard(
                        width: cardWidth,
                        title: anime.title,
                        imageUrl: anime.proxyThumb(RemoteConfigService.baseUrl),
                        topBadge: 'ONGOING',
                        topBadgeColor: NimexxColors.accent,
                        bottomBadge: anime.totalEpisode,
                        bottomIcon: Icons.play_arrow_rounded,
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  AnimeDetailPage(endpoint: anime.endpoint),
                            ),
                          );
                        },
                      ),
                    );
                  }).toList(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
