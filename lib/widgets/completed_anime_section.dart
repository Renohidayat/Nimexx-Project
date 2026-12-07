import 'package:flutter/material.dart';
import '../model/ongoing_anime.dart';
import '../pages/anime_detail_page.dart';
import '../pages/explore_page.dart';
import '../service/anime_service.dart';
import '../service/recently_completed_service.dart';
import '../service/remote_config_service.dart';
import '../theme/nimexx_theme.dart';
import 'common/nimexx_components.dart';
import 'common/nimexx_poster_card.dart';
import 'common/nimexx_state_view.dart';

/// Horizontal rail on Home showing ex-ongoing series that recently finished airing.
class RecentlyCompletedSection extends StatelessWidget {
  const RecentlyCompletedSection({super.key});

  @override
  Widget build(BuildContext context) {
    return _CompletedHorizontalSection(
      title: 'Baru Tamat',
      badgeText: 'Eks Ongoing',
      badgeColor: NimexxColors.success,
      topBadge: 'BARU TAMAT',
      topBadgeColor: NimexxColors.success,
      emptyTitle: 'Belum Ada Anime Baru Tamat',
      emptySubtitle: 'Seri ongoing yang baru menyelesaikan penayangan akan muncul di sini.',
      errorMessage: 'Gagal memuat anime baru tamat.',
      initialCompletedFilter: 0,
      loader: () => RecentlyCompletedService.instance.fetchRecentlyCompleted(),
    );
  }
}

class CompletedAnimeSection extends StatelessWidget {
  const CompletedAnimeSection({super.key});

  @override
  Widget build(BuildContext context) {
    return _CompletedHorizontalSection(
      title: 'Anime Tamat',
      topBadge: 'TAMAT',
      topBadgeColor: const Color(0xFF15803D),
      emptyTitle: 'Belum Ada Anime Tamat',
      emptySubtitle: 'Daftar anime selesai tayang belum tersedia.',
      errorMessage: 'Gagal memuat daftar anime tamat.',
      initialCompletedFilter: 1,
      loader: () => AnimeService().fetchCompletedAnime(1),
    );
  }
}

class _CompletedHorizontalSection extends StatefulWidget {
  final String title;
  final String? badgeText;
  final Color badgeColor;
  final String topBadge;
  final Color topBadgeColor;
  final String emptyTitle;
  final String emptySubtitle;
  final String errorMessage;
  final int initialCompletedFilter;
  final Future<List<OngoingAnime>> Function() loader;

  const _CompletedHorizontalSection({
    required this.title,
    this.badgeText,
    this.badgeColor = NimexxColors.accent,
    required this.topBadge,
    required this.topBadgeColor,
    required this.emptyTitle,
    required this.emptySubtitle,
    required this.errorMessage,
    required this.initialCompletedFilter,
    required this.loader,
  });

  @override
  State<_CompletedHorizontalSection> createState() =>
      _CompletedHorizontalSectionState();
}

class _CompletedHorizontalSectionState
    extends State<_CompletedHorizontalSection> {
  late Future<List<OngoingAnime>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.loader();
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
            title: widget.title,
            badgeText: widget.badgeText,
            badgeColor: widget.badgeColor,
            actionLabel: 'Lihat Semua',
            onActionTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ExplorePage(
                    initialTab: 1,
                    initialCompletedFilter: widget.initialCompletedFilter,
                  ),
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
                  message: widget.errorMessage,
                  onRetry: () => setState(() => _future = widget.loader()),
                );
              }

              final list = snapshot.data ?? [];
              if (list.isEmpty) {
                return NimexxStateViews.emptyView(
                  title: widget.emptyTitle,
                  subtitle: widget.emptySubtitle,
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
                        topBadge: widget.topBadge,
                        topBadgeColor: widget.topBadgeColor,
                        bottomBadge: anime.totalEpisode,
                        bottomIcon: Icons.check_circle_outline_rounded,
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
