import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../pages/anime_detail_page.dart';
import '../pages/collection_page.dart';
import '../pages/episode_page.dart';
import '../service/remote_config_service.dart';
import '../theme/nimexx_theme.dart';
import 'common/nimexx_components.dart';
import 'common/nimexx_poster_card.dart';
import 'common/nimexx_state_view.dart';

class HomePersonalSection extends StatelessWidget {
  const HomePersonalSection({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHistorySection(context, user.uid),
        const SizedBox(height: 28),
        _buildFavoriteSection(context, user.uid),
      ],
    );
  }

  Widget _buildHistorySection(BuildContext context, String uid) {
    final width = MediaQuery.of(context).size.width;
    final horizontalPadding = width < 600 ? 16.0 : 100.0;
    final cardWidth = width < 600 ? 164.0 : 220.0;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NimexxSectionHeader(
            title: 'Lanjutkan Menonton',
            actionLabel: 'Riwayat',
            onActionTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const CollectionPage(initialTab: 1),
                ),
              );
            },
          ),
          const SizedBox(height: 14),
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('watch_history')
                .doc(uid)
                .collection('history')
                .orderBy('watchedAt', descending: true)
                .limit(10)
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return NimexxStateViews.horizontalRailSkeleton(
                  landscape: true,
                  width: cardWidth,
                );
              }
              if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                return _buildHintCard(
                  icon: Icons.play_circle_outline_rounded,
                  text: 'Belum ada riwayat tontonan. Pilih anime di bawah untuk mulai menonton.',
                );
              }

              final docs = snapshot.data!.docs;

              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: docs.map((doc) {
                    final data = doc.data() as Map<String, dynamic>;
                    final episodeId = data['episodeId'] ?? '';
                    final episodeTitle = data['title'] ?? '';
                    final animeTitle = data['animeTitle'] ?? 'Anime';
                    final thumbUrl = (data['thumb'] ?? '').toString();
                    final animeEndpoint = (data['animeEndpoint'] ?? '').toString();
                    final lastPositionMs = (data['lastPositionMs'] as num?)?.toInt() ?? 0;
                    final durationMs = (data['durationMs'] as num?)?.toInt() ?? 0;
                    final fullThumbUrl = thumbUrl.startsWith('http')
                        ? thumbUrl
                        : '${RemoteConfigService.baseUrl}/$thumbUrl';
                    final progress = (durationMs > 0 && lastPositionMs >= 5000)
                        ? (lastPositionMs / durationMs).clamp(0.0, 1.0)
                        : 0.0;

                    return Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: NimexxContinueCard(
                        width: cardWidth,
                        title: animeTitle,
                        episodeLabel: _extractEpisodeNumber(episodeTitle),
                        imageUrl: fullThumbUrl,
                        progress: progress,
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EpisodePage(
                                endpoint: episodeId,
                                episodeTitle: episodeTitle,
                                animeTitle: animeTitle,
                                thumbUrl: thumbUrl,
                                animeEndpoint:
                                    animeEndpoint.isNotEmpty ? animeEndpoint : null,
                              ),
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

  Widget _buildFavoriteSection(BuildContext context, String uid) {
    final width = MediaQuery.of(context).size.width;
    final horizontalPadding = width < 600 ? 16.0 : 100.0;
    final cardWidth = width < 600 ? 132.0 : 184.0;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NimexxSectionHeader(
            title: 'Koleksi Saya',
            actionLabel: 'Lihat Semua',
            onActionTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const CollectionPage(initialTab: 0),
                ),
              );
            },
          ),
          const SizedBox(height: 14),
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('users')
                .doc(uid)
                .collection('favorites')
                .limit(10)
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return NimexxStateViews.horizontalRailSkeleton(
                  landscape: false,
                  width: cardWidth,
                );
              }
              if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                return _buildHintCard(
                  icon: Icons.bookmark_border_rounded,
                  text: 'Simpan anime favoritmu agar mudah diakses langsung dari sini.',
                );
              }

              final docs = snapshot.data!.docs;

              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: docs.map((doc) {
                    final data = doc.data() as Map<String, dynamic>;
                    final imageUrl =
                        (data['thumb'] ?? data['imageUrl'] ?? '').toString();
                    final fullImageUrl = imageUrl.startsWith('http')
                        ? imageUrl
                        : '${RemoteConfigService.baseUrl}/$imageUrl';

                    return Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: NimexxPosterCard(
                        width: cardWidth,
                        title: data['title'] ?? 'Anime',
                        imageUrl: fullImageUrl,
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => AnimeDetailPage(endpoint: doc.id),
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

  Widget _buildHintCard({required IconData icon, required String text}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: NimexxColors.surface,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        border: Border.all(color: NimexxColors.borderSubtle),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: NimexxColors.accentBright),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: NimexxTypography.body(color: NimexxColors.textSecondary)
                  .copyWith(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  String _extractEpisodeNumber(String fullTitle) {
    final match = RegExp(
      r'Episode\s*([\d\.\-]+)',
      caseSensitive: false,
    ).firstMatch(fullTitle);
    if (match != null) {
      return 'Eps ${match.group(1)}';
    }
    if (fullTitle.toLowerCase().contains('ova')) return 'OVA';
    if (fullTitle.toLowerCase().contains('movie')) return 'Movie';
    return 'Lanjutkan';
  }
}
