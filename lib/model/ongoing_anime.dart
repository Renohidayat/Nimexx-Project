import 'package:flutter/foundation.dart';

class OngoingAnime {
  final String title;
  final String thumb;
  final String bannerImage;
  final String endpoint;
  final String totalEpisode;
  final String updatedOn;
  final String views;
  final int? rank;

  OngoingAnime({
    required this.title,
    required this.thumb,
    this.bannerImage = '',
    required this.endpoint,
    required this.totalEpisode,
    required this.updatedOn,
    this.views = '',
    this.rank,
    String imageUrl = '',
  });

  OngoingAnime copyWith({
    String? title,
    String? thumb,
    String? bannerImage,
    String? endpoint,
    String? totalEpisode,
    String? updatedOn,
    String? views,
    int? rank,
  }) {
    return OngoingAnime(
      title: title ?? this.title,
      thumb: thumb ?? this.thumb,
      bannerImage: bannerImage ?? this.bannerImage,
      endpoint: endpoint ?? this.endpoint,
      totalEpisode: totalEpisode ?? this.totalEpisode,
      updatedOn: updatedOn ?? this.updatedOn,
      views: views ?? this.views,
      rank: rank ?? this.rank,
    );
  }

  factory OngoingAnime.fromJson(Map<String, dynamic> json) {
    final dayOrBadge = (json['day'] ?? '').toString().trim();
    final rawViews = (json['views'] ?? '').toString().trim();
    final rawRank = json['rank'];
    final int? parsedRank =
        rawRank is int ? rawRank : int.tryParse((rawRank ?? '').toString());

    String resolvedMeta = (json['total_episode'] ?? '').toString().trim();
    if (resolvedMeta.isEmpty) {
      if (rawViews.isNotEmpty && parsedRank != null) {
        resolvedMeta = '#$parsedRank Terpopuler • $rawViews';
      } else if (rawViews.isNotEmpty) {
        resolvedMeta = rawViews;
      } else if (dayOrBadge.isNotEmpty) {
        resolvedMeta = dayOrBadge;
      } else {
        resolvedMeta = 'Sub Indo';
      }
    }

    return OngoingAnime(
      title: (json['title'] ?? 'Unknown').toString(),
      thumb: (json['thumb'] ?? '').toString(),
      bannerImage:
          (json['banner_image'] ?? json['bannerImage'] ?? '').toString().trim(),
      endpoint: (json['endpoint'] ?? json['slug'] ?? '').toString(),
      totalEpisode: resolvedMeta,
      updatedOn: (json['updated_on'] ??
              (rawViews.isNotEmpty
                  ? rawViews
                  : (dayOrBadge.isNotEmpty ? dayOrBadge : 'Unknown')))
          .toString(),
      views: rawViews,
      rank: parsedRank,
      imageUrl: '',
    );
  }
}

extension AnimeOngoingProxy on OngoingAnime {
  String _proxyOrDirect(String baseUrl, String rawUrl) {
    if (rawUrl.isEmpty) return '';
    if (!rawUrl.startsWith('http://') && !rawUrl.startsWith('https://')) {
      return '';
    }
    final lower = rawUrl.toLowerCase();
    final isPublicCdn = lower.contains('anilist.co') ||
        lower.contains('kitsu.app') ||
        lower.contains('kitsu.io');
    // Mobile/desktop loads public CDN images directly without serverless proxy overhead.
    if (!kIsWeb && isPublicCdn) {
      return rawUrl;
    }
    final encoded = Uri.encodeComponent(rawUrl);
    return '$baseUrl/proxy-image?url=$encoded';
  }

  String proxyThumb(String baseUrl) => _proxyOrDirect(baseUrl, thumb);

  /// Returns crisp widescreen [bannerImage] when resolved, falling back to [thumb].
  String bestBannerUrl(String baseUrl) {
    final preferred = bannerImage.trim();
    if (preferred.startsWith('http://') || preferred.startsWith('https://')) {
      return _proxyOrDirect(baseUrl, preferred);
    }
    return proxyThumb(baseUrl);
  }
}
