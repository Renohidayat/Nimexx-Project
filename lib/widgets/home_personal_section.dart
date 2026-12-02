import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../pages/collection_page.dart';
import '../pages/episode_page.dart';
import '../service/remote_config_service.dart';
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

    return _buildHistorySection(context, user.uid);
  }

  Widget _buildHistorySection(BuildContext context, String uid) {
    final width = MediaQuery.of(context).size.width;
    final horizontalPadding = width < 600 ? 16.0 : 100.0;
    final cardWidth = width < 600 ? 164.0 : 220.0;

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('watch_history')
          .doc(uid)
          .collection('history')
          .orderBy('watchedAt', descending: true)
          .limit(10)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const NimexxSectionHeader(title: 'Lanjutkan Menonton'),
                const SizedBox(height: 14),
                NimexxStateViews.horizontalRailSkeleton(
                  landscape: true,
                  width: cardWidth,
                ),
              ],
            ),
          );
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return const SizedBox.shrink();
        }

        final docs = snapshot.data!.docs;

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
              SingleChildScrollView(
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
              ),
            ],
          ),
        );
      },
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
