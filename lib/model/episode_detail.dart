class StreamLink {
  final String driver;
  final String link;
  final int index;
  final String quality;
  final String type;
  final bool isDirect;
  final String watchUrl;

  const StreamLink({
    required this.driver,
    required this.link,
    required this.index,
    this.quality = '',
    this.type = 'unknown',
    this.isDirect = false,
    this.watchUrl = '',
  });

  static final RegExp _pixeldrainRegex = RegExp(
    r'pixeldrain\.com/(?:u|api/file)/([A-Za-z0-9_-]+)',
    caseSensitive: false,
  );

  /// Converts Pixeldrain page links (`pixeldrain.com/u/{id}`) to direct HTTP
  /// range-playable MP4 endpoints (`pixeldrain.com/api/file/{id}?download`).
  String? get pixeldrainDirectUrl {
    if (type != 'pixeldrain' &&
        !link.toLowerCase().contains('pixeldrain.com')) {
      return null;
    }
    final match = _pixeldrainRegex.firstMatch(link);
    final fileId = match?.group(1);
    if (fileId == null || fileId.isEmpty) return null;
    return 'https://pixeldrain.com/api/file/$fileId?download';
  }

  /// True when the native app player (ExoPlayer) can play this source directly.
  bool get isNativelyPlayable => isDirect || pixeldrainDirectUrl != null;

  /// True when source points to a directly downloadable file (excludes HLS .m3u8 playlists).
  bool get isDownloadable =>
      isNativelyPlayable &&
      type != 'hls' &&
      !playableUrl.toLowerCase().contains('.m3u8');

  /// Resolved media URI passed to the native video player.
  String get playableUrl => isDirect ? link : (pixeldrainDirectUrl ?? link);

  factory StreamLink.fromJson(
    Map<String, dynamic> json,
    int index, {
    String fallbackQuality = '',
  }) {
    final link = (json['url'] ?? json['link'] ?? '').toString().trim();
    final quality =
        (json['quality'] ?? fallbackQuality).toString().trim().toLowerCase();
    final rawType = (json['type'] ?? '').toString().trim().toLowerCase();
    final lowerLink = link.toLowerCase().split('?').first;

    String resolvedType = rawType;
    if (resolvedType.isEmpty) {
      if (lowerLink.contains('.m3u8')) {
        resolvedType = 'hls';
      } else if (lowerLink.contains('.mp4') ||
          (lowerLink.contains('/ro/') &&
              (lowerLink.contains('animekita.org') ||
                  lowerLink.contains('animeverse.id')))) {
        resolvedType = 'mp4';
      } else if (lowerLink.contains('pixeldrain.com')) {
        resolvedType = 'pixeldrain';
      } else {
        resolvedType = 'unknown';
      }
    }

    final bool direct = json['direct'] == true ||
        resolvedType == 'mp4' ||
        resolvedType == 'hls';

    return StreamLink(
      driver: (json['server'] ?? json['driver'] ?? json['host'] ?? '').toString(),
      link: link,
      index: index,
      quality: quality,
      type: resolvedType,
      isDirect: direct,
      watchUrl: (json['watch_url'] ?? '').toString().trim(),
    );
  }
}

class EpisodeDetail {
  final String title;
  final String baseUrl;
  final String id;
  final String seriesSlug;
  final String seriesTitle;
  final String episodeLabel;
  final String watchUrl;
  final String activeResolution;
  final String? prevEpisodeId;
  final String? nextEpisodeId;
  final List<StreamLink> mirror360p;
  final List<StreamLink> mirror480p;
  final List<StreamLink> mirror720p;
  final List<StreamLink> mirror1080p;
  final String? realStreamUrl;
  final bool hasDirectStream;
  final StreamLink? preferredStream;

  EpisodeDetail({
    required this.title,
    required this.baseUrl,
    required this.id,
    this.seriesSlug = '',
    this.seriesTitle = '',
    this.episodeLabel = '',
    this.watchUrl = '',
    this.activeResolution = '',
    this.prevEpisodeId,
    this.nextEpisodeId,
    required this.mirror360p,
    required this.mirror480p,
    required this.mirror720p,
    this.mirror1080p = const [],
    this.realStreamUrl,
    this.hasDirectStream = false,
    this.preferredStream,
  });

  List<StreamLink> streamsForQuality(String quality) {
    switch (quality.toLowerCase()) {
      case '1080p':
        return mirror1080p;
      case '720p':
        return mirror720p;
      case '480p':
        return mirror480p;
      case '360p':
        return mirror360p;
      default:
        return const [];
    }
  }

  List<String> availableDirectQualities({bool preferLowToHigh = false}) {
    final order = preferLowToHigh
        ? const ['360p', '480p', '720p', '1080p']
        : const ['1080p', '720p', '480p', '360p'];
    return order
        .where((q) => streamsForQuality(q).any((s) => s.isDirect))
        .toList();
  }

  List<String> availableNativeQualities({bool preferLowToHigh = false}) {
    final order = preferLowToHigh
        ? const ['360p', '480p', '720p', '1080p']
        : const ['1080p', '720p', '480p', '360p'];
    return order
        .where((q) => streamsForQuality(q).any((s) => s.isNativelyPlayable))
        .toList();
  }

  List<StreamLink> orderedDirectStreams({
    List<String> qualityOrder = const ['720p', '480p', '360p', '1080p'],
  }) {
    final result = <StreamLink>[];
    for (final q in qualityOrder) {
      for (final s in streamsForQuality(q)) {
        if (s.isDirect && s.link.isNotEmpty) {
          result.add(s);
        }
      }
    }
    if (preferredStream != null &&
        preferredStream!.isDirect &&
        preferredStream!.link.isNotEmpty &&
        !result.any((s) => s.link == preferredStream!.link)) {
      result.add(preferredStream!);
    }
    return result;
  }

  /// Returns all native-playable streams: direct MP4/HLS across [qualityOrder]
  /// first, followed by native Pixeldrain fallbacks.
  List<StreamLink> orderedPlayableStreams({
    List<String> qualityOrder = const ['720p', '480p', '360p', '1080p'],
    bool mp4Only = false,
  }) {
    bool allowed(StreamLink s) =>
        mp4Only ? s.isDownloadable : s.isNativelyPlayable;

    final direct =
        orderedDirectStreams(qualityOrder: qualityOrder).where(allowed);
    final result = List<StreamLink>.from(direct);
    final seen = result.map((s) => s.playableUrl).toSet();

    for (final q in qualityOrder) {
      for (final s in streamsForQuality(q)) {
        if (allowed(s) &&
            s.playableUrl.isNotEmpty &&
            seen.add(s.playableUrl)) {
          result.add(s);
        }
      }
    }
    return result;
  }

  factory EpisodeDetail.fromJson(Map<String, dynamic> json) {
    List<StreamLink> parseMirror(dynamic mirrorJson, String quality) {
      if (mirrorJson == null || mirrorJson['straming'] == null) return [];
      final list = List<Map<String, dynamic>>.from(mirrorJson['straming']);
      return list
          .asMap()
          .entries
          .map((entry) => StreamLink.fromJson(
                entry.value,
                entry.key,
                fallbackQuality: quality,
              ))
          .where((s) => s.isNativelyPlayable && s.playableUrl.isNotEmpty)
          .toList();
    }

    final watchUrl = (json['watch_url'] ?? '').toString().trim();
    final activeReso =
        (json['active_resolution'] ?? '').toString().trim().toLowerCase();
    final videoSources = json['video_sources'];
    final streamingMap = json['streaming_links'];

    List<StreamLink> parseVideoSources(String q) {
      if (videoSources is! Map || videoSources[q] is! List) return [];
      final raw = videoSources[q] as List;
      final parsed = <StreamLink>[];
      for (var i = 0; i < raw.length; i++) {
        final item = raw[i];
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          if ((map['watch_url'] ?? '').toString().isEmpty &&
              streamingMap is Map &&
              streamingMap[q] != null) {
            map['watch_url'] = streamingMap[q].toString();
          }
          final sl = StreamLink.fromJson(map, i, fallbackQuality: q);
          // Skip mislabeled fallback duplicates (e.g. 720p stream inside 1080p bucket)
          if (sl.quality.isNotEmpty && sl.quality != q) continue;
          if (sl.link.isNotEmpty && sl.isNativelyPlayable) {
            parsed.add(sl);
          }
        }
      }
      // Put primary direct MP4/HLS ahead of native Pixeldrain fallbacks
      parsed.sort((a, b) => (a.isDirect ? 0 : 1).compareTo(b.isDirect ? 0 : 1));
      return parsed;
    }

    List<StreamLink> m360 = parseVideoSources('360p');
    List<StreamLink> m480 = parseVideoSources('480p');
    List<StreamLink> m720 = parseVideoSources('720p');
    List<StreamLink> m1080 = parseVideoSources('1080p');

    if (m360.isEmpty) m360 = parseMirror(json['mirror_embed1'], '360p');
    if (m480.isEmpty) m480 = parseMirror(json['mirror_embed2'], '480p');
    if (m720.isEmpty) m720 = parseMirror(json['mirror_embed3'], '720p');

    StreamLink? parsedPreferred;
    if (json['preferred_stream'] is Map) {
      final candidate = StreamLink.fromJson(
        Map<String, dynamic>.from(json['preferred_stream'] as Map),
        0,
      );
      if (candidate.link.isNotEmpty && candidate.isNativelyPlayable) {
        parsedPreferred = candidate;
      }
    }

    String? initialStream = json['real_stream_url']?.toString();
    if (initialStream == null || initialStream.isEmpty) {
      if (parsedPreferred != null) {
        initialStream = parsedPreferred.playableUrl;
      } else {
        for (final list in [m720, m480, m360, m1080]) {
          final match = list.cast<StreamLink?>().firstWhere(
                (s) => s != null && s.isNativelyPlayable,
                orElse: () => null,
              );
          if (match != null) {
            initialStream = match.playableUrl;
            break;
          }
        }
      }
    }

    final bool hasDirect = json['has_direct_stream'] == true ||
        m360.any((s) => s.isDirect) ||
        m480.any((s) => s.isDirect) ||
        m720.any((s) => s.isDirect) ||
        m1080.any((s) => s.isDirect);

    final nav = json['navigation'];
    final prevEp = nav is Map ? nav['prev_episode_id']?.toString() : null;
    final nextEp = nav is Map ? nav['next_episode_id']?.toString() : null;

    return EpisodeDetail(
      title: (json['title'] ?? '').toString(),
      baseUrl: (json['baseUrl'] ?? watchUrl).toString(),
      id: (json['episode_id'] ?? json['id'] ?? '').toString(),
      seriesSlug: (json['series_slug'] ?? '').toString(),
      seriesTitle: (json['series_title'] ?? '').toString(),
      episodeLabel: (json['episode_label'] ?? '').toString(),
      watchUrl: watchUrl,
      activeResolution: activeReso,
      prevEpisodeId: prevEp != null && prevEp.isNotEmpty ? prevEp : null,
      nextEpisodeId: nextEp != null && nextEp.isNotEmpty ? nextEp : null,
      mirror360p: m360,
      mirror480p: m480,
      mirror720p: m720,
      mirror1080p: m1080,
      realStreamUrl: initialStream,
      hasDirectStream: hasDirect,
      preferredStream: parsedPreferred,
    );
  }
}
