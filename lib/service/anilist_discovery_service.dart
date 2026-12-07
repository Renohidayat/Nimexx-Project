import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import '../model/anime_detail.dart';
import '../model/ongoing_anime.dart';
import 'anime_service.dart';

class DiscoveryAnimeCard {
  final int anilistId;
  final String title;
  final List<String> altTitles;
  final String imageUrl;
  final String bannerUrl;
  final double? score;
  final String seasonLabel;
  final List<String> genres;
  final int? episodeCount;
  final String endDateLabel;
  final String? ylnimeEndpoint;
  final String? ylnimeTitle;

  const DiscoveryAnimeCard({
    required this.anilistId,
    required this.title,
    this.altTitles = const [],
    required this.imageUrl,
    this.bannerUrl = '',
    this.score,
    this.seasonLabel = '',
    this.genres = const [],
    this.episodeCount,
    this.endDateLabel = '',
    this.ylnimeEndpoint,
    this.ylnimeTitle,
  });

  bool get isPlayableOnYlnime => (ylnimeEndpoint ?? '').isNotEmpty;

  DiscoveryAnimeCard copyWith({
    String? ylnimeEndpoint,
    String? ylnimeTitle,
    String? imageUrl,
  }) {
    return DiscoveryAnimeCard(
      anilistId: anilistId,
      title: title,
      altTitles: altTitles,
      imageUrl: imageUrl ?? this.imageUrl,
      bannerUrl: bannerUrl,
      score: score,
      seasonLabel: seasonLabel,
      genres: genres,
      episodeCount: episodeCount,
      endDateLabel: endDateLabel,
      ylnimeEndpoint: ylnimeEndpoint ?? this.ylnimeEndpoint,
      ylnimeTitle: ylnimeTitle ?? this.ylnimeTitle,
    );
  }

  Map<String, dynamic> toCacheMap() {
    return {
      'id': anilistId,
      'title': {
        'romaji': title,
        if (altTitles.isNotEmpty) 'english': altTitles.first,
      },
      'synonyms': altTitles,
      'bannerImage': bannerUrl,
      'coverImage': {'extraLarge': imageUrl, 'large': imageUrl},
      if (score != null) 'meanScore': (score! * 10).round(),
      'season': seasonLabel.split(' ').first,
      'seasonYear': seasonLabel.split(' ').length > 1
          ? seasonLabel.split(' ').last
          : '',
      'genres': genres,
      if (episodeCount != null) 'episodes': episodeCount,
      if (endDateLabel.isNotEmpty) 'endDateLabel': endDateLabel,
      if (ylnimeEndpoint != null) 'ylnimeEndpoint': ylnimeEndpoint,
      if (ylnimeTitle != null) 'ylnimeTitle': ylnimeTitle,
    };
  }

  factory DiscoveryAnimeCard.fromAniList(Map<String, dynamic> m) {
    final t = m['title'] is Map ? m['title'] as Map : const {};
    final cover = m['coverImage'] is Map ? m['coverImage'] as Map : const {};
    final rawScore = m['meanScore'];
    final int? scoreInt =
        rawScore is int ? rawScore : int.tryParse((rawScore ?? '').toString());
    final rawEps = m['episodes'];
    final int? epCount =
        rawEps is int ? rawEps : int.tryParse((rawEps ?? '').toString());
    final endMap = m['endDate'] is Map ? m['endDate'] as Map : const {};
    final endYear = endMap['year'];
    final endMonth = endMap['month'];
    final endDay = endMap['day'];
    final computedEndDate = (m['endDateLabel'] ?? '').toString().trim().isNotEmpty
        ? m['endDateLabel'].toString().trim()
        : (endYear != null && endMonth != null && endDay != null
            ? '$endDay/$endMonth/$endYear'
            : '');
    final gList = m['genres'] is List
        ? (m['genres'] as List).map((e) => e.toString()).toList()
        : const <String>[];
    final synonyms = m['synonyms'] is List
        ? (m['synonyms'] as List).map((e) => e.toString()).toList()
        : const <String>[];

    final romaji = (t['romaji'] ?? '').toString().trim();
    final english = (t['english'] ?? '').toString().trim();
    final primary = romaji.isNotEmpty
        ? romaji
        : (english.isNotEmpty ? english : 'Anime');
    final alts = <String>[
      if (english.isNotEmpty && english != primary) english,
      ...synonyms.where((s) => s.trim().isNotEmpty),
    ];

    final season = (m['season'] ?? '').toString();
    final year = (m['seasonYear'] ?? '').toString();
    final rawEp = (m['ylnimeEndpoint'] ?? '').toString().trim();
    final rawYt = (m['ylnimeTitle'] ?? '').toString().trim();

    return DiscoveryAnimeCard(
      anilistId: m['id'] is int ? m['id'] as int : 0,
      title: primary,
      altTitles: alts,
      imageUrl: (cover['extraLarge'] ?? cover['large'] ?? '').toString(),
      bannerUrl: (m['bannerImage'] ?? '').toString(),
      score: scoreInt != null && scoreInt > 0 ? scoreInt / 10.0 : null,
      seasonLabel:
          season.isNotEmpty && year.isNotEmpty ? '$season $year' : year,
      genres: gList,
      episodeCount: epCount,
      endDateLabel: computedEndDate,
      ylnimeEndpoint: rawEp.isNotEmpty ? rawEp : null,
      ylnimeTitle: rawYt.isNotEmpty ? rawYt : null,
    );
  }
}

/// Fetches AniList Seasonal highlights and Mood-based Animatch picks and
/// resolves each item directly against YLnime-API so cards open directly
/// to the series detail page instead of dead-ending on search.
class AniListDiscoveryService {
  static const String _endpoint = 'https://graphql.anilist.co';
  static const int _ttlMs = 6 * 60 * 60 * 1000;

  @visibleForTesting
  static String seasonalCacheKeyFor(String season, int year) =>
      'anilist_seasonal_${season}_${year}_v2';

  final AnimeService _animeService;

  AniListDiscoveryService({AnimeService? animeService})
      : _animeService = animeService ?? AnimeService();

  static (String season, int year) currentSeason([DateTime? now]) {
    final dt = now ?? DateTime.now();
    if (dt.month <= 3) return ('WINTER', dt.year);
    if (dt.month <= 6) return ('SPRING', dt.year);
    if (dt.month <= 9) return ('SUMMER', dt.year);
    return ('FALL', dt.year);
  }

  static List<String> genresForMood(String moodKey) {
    switch (moodKey) {
      case 'hype':
        return const ['Action', 'Adventure'];
      case 'chill':
        return const ['Slice of Life', 'Comedy'];
      case 'twist':
        return const ['Mystery', 'Psychological', 'Thriller'];
      case 'feels':
        return const ['Drama', 'Romance'];
      case 'fantasy':
        return const ['Fantasy', 'Supernatural'];
      default:
        return const ['Action'];
    }
  }

  /// Normalizes anime titles across AniList and YLnime by removing season suffixes,
  /// subtitle tags, and punctuation.
  static String normalizeTitleForMatch(String raw) {
    var s = raw.toLowerCase();
    s = s.replaceAll(RegExp(r'\b\d+(st|nd|rd|th)\s+season\b'), ' ');
    s = s.replaceAll(RegExp(r'\b(season|part|cour)\s*\d+\b'), ' ');
    s = s.replaceAll(RegExp(r'\b(the\s+animation|sub\s+indo|subtitle\s+indonesia)\b'), ' ');
    s = s.replaceAll(RegExp(r'[^a-z0-9\s]'), ' ');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s;
  }

  /// Builds short search queries for YLnime-API from a potentially long/romanized title.
  static List<String> buildSearchQueries(String title, [List<String> alts = const []]) {
    final seen = <String>{};
    final out = <String>[];

    void addCandidate(String raw) {
      final beforeColon = raw.split(':').first.trim();
      final clean = normalizeTitleForMatch(beforeColon);
      if (clean.length >= 3 && seen.add(clean)) {
        out.add(clean);
      }
      final fullClean = normalizeTitleForMatch(raw);
      if (fullClean.length >= 3 && seen.add(fullClean)) {
        out.add(fullClean);
      }
    }

    addCandidate(title);
    for (final alt in alts.take(2)) {
      addCandidate(alt);
    }
    return out;
  }

  /// Scores similarity between two titles using exact match, substring containment,
  /// and Dice token overlap.
  static double titleSimilarity(String a, String b) {
    final na = normalizeTitleForMatch(a);
    final nb = normalizeTitleForMatch(b);
    if (na.isEmpty || nb.isEmpty) return 0.0;
    if (na == nb) return 1.0;

    if (na.length >= 6 && nb.length >= 6 && (na.contains(nb) || nb.contains(na))) {
      return 0.88;
    }

    final tokA = na.split(' ').where((t) => t.length >= 2).toSet();
    final tokB = nb.split(' ').where((t) => t.length >= 2).toSet();
    if (tokA.isEmpty || tokB.isEmpty) return 0.0;

    final overlap = tokA.intersection(tokB).length;
    if (overlap == 0) return 0.0;
    return (2.0 * overlap) / (tokA.length + tokB.length);
  }

  /// Extracts sequel/season number (`2nd Season`, `Season 2`, `II`, trailing `2`), defaulting to 1.
  static int extractSeasonNumber(String raw) {
    final lower = raw.toLowerCase();
    final explicit = RegExp(
      r'\b(?:season|part|cour)\s*(\d+)\b|\b(\d+)(?:st|nd|rd|th)\s+season\b|\bs(\d+)\b',
    ).firstMatch(lower);
    if (explicit != null) {
      for (var g = 1; g <= explicit.groupCount; g++) {
        final v = int.tryParse(explicit.group(g) ?? '');
        if (v != null && v >= 1) return v;
      }
    }
    final roman = RegExp(r'\b(ii|iii|iv|v)\b(?:\s*:|\s*$)').firstMatch(lower);
    if (roman != null) {
      switch (roman.group(1)) {
        case 'ii':
          return 2;
        case 'iii':
          return 3;
        case 'iv':
          return 4;
        case 'v':
          return 5;
      }
    }
    final trailingNum = RegExp(r'\s([2-9])\s*$').firstMatch(lower);
    if (trailingNum != null) {
      return int.tryParse(trailingNum.group(1)!) ?? 1;
    }
    return 1;
  }

  /// Finds the best matching item from a YLnime catalog list for a discovery item.
  static ({String endpoint, String title, String thumb})? findBestCatalogMatch(
    List<String> candidateTitles,
    List<({String endpoint, String title, String thumb})> catalog,
  ) {
    ({String endpoint, String title, String thumb})? best;
    double bestScore = 0.0;

    for (final item in catalog) {
      final itemSeason = extractSeasonNumber(item.title);
      for (final cand in candidateTitles) {
        final base = titleSimilarity(cand, item.title);
        if (base < 0.65) continue;
        final candSeason = extractSeasonNumber(cand);
        double adjusted = base;
        if (candSeason > 1) {
          adjusted += (candSeason == itemSeason) ? 0.12 : -0.10;
        } else if (itemSeason > 1) {
          adjusted -= 0.10;
        }
        if (adjusted > bestScore) {
          bestScore = adjusted;
          best = item;
        }
      }
    }
    return bestScore >= 0.65 ? best : null;
  }

  Future<List<({String endpoint, String title, String thumb})>>
      _loadYlnimeCatalog() async {
    final seen = <String>{};
    final catalog = <({String endpoint, String title, String thumb})>[];

    void addItems(List<OngoingAnime> list) {
      for (final a in list) {
        final ep = a.endpoint.trim();
        if (ep.isEmpty || a.title.trim().isEmpty || !seen.add(ep)) continue;
        catalog.add((endpoint: ep, title: a.title.trim(), thumb: a.thumb));
      }
    }

    final results = await Future.wait<List<OngoingAnime>>([
      _animeService.fetchOngoingAnime(1).catchError((_) => <OngoingAnime>[]),
      _animeService.fetchPopularAnime().catchError((_) => <OngoingAnime>[]),
    ]);
    addItems(results[0]);
    addItems(results[1]);
    return catalog;
  }

  Future<List<DiscoveryAnimeCard>> _matchCardsAgainstYlnime(
    List<DiscoveryAnimeCard> cards, {
    int maxRemoteLookups = 5,
    int targetCount = 12,
    Set<String> excludeNormalizedSlugs = const <String>{},
  }) async {
    final catalog = await _loadYlnimeCatalog();
    final matched = <DiscoveryAnimeCard>[];
    final seenEndpoints = <String>{};
    final unmatched = <DiscoveryAnimeCard>[];

    String normSlug(String ep) => ep.replaceAll(RegExp(r'/+$'), '').trim().toLowerCase();

    for (final card in cards) {
      final titles = [card.title, ...card.altTitles];
      final hit = findBestCatalogMatch(titles, catalog);
      final hitNorm = hit != null ? normSlug(hit.endpoint) : '';
      if (hit != null &&
          !excludeNormalizedSlugs.contains(hitNorm) &&
          seenEndpoints.add(hit.endpoint)) {
        matched.add(
          card.copyWith(
            ylnimeEndpoint: hit.endpoint,
            ylnimeTitle: hit.title,
          ),
        );
      } else {
        unmatched.add(card);
      }
    }

    if (matched.length < targetCount && unmatched.isNotEmpty) {
      final candidates = unmatched.take(maxRemoteLookups).toList();
      final remoteHits = await Future.wait(
        candidates.map((card) async {
          final queries = buildSearchQueries(card.title, card.altTitles);
          if (queries.isEmpty) return null;
          try {
            final res = await _animeService
                .searchAnime(queries.first)
                .timeout(const Duration(seconds: 4));
            if (res.isEmpty) return null;
            final miniCatalog = res
                .map((s) => (endpoint: s.endpoint, title: s.title, thumb: s.thumb))
                .toList();
            final hit = findBestCatalogMatch(
              [card.title, ...card.altTitles],
              miniCatalog,
            );
            if (hit == null ||
                excludeNormalizedSlugs.contains(normSlug(hit.endpoint))) {
              return null;
            }
            return card.copyWith(
              ylnimeEndpoint: hit.endpoint,
              ylnimeTitle: hit.title,
            );
          } catch (_) {
            return null;
          }
        }),
      );

      for (final hitCard in remoteHits) {
        if (hitCard != null &&
            hitCard.ylnimeEndpoint != null &&
            seenEndpoints.add(hitCard.ylnimeEndpoint!)) {
          matched.add(hitCard);
        }
      }
    }

    return matched;
  }

  Future<List<DiscoveryAnimeCard>> fetchSeasonalAnime() async {
    final (season, year) = currentSeason();
    final cacheKey = seasonalCacheKeyFor(season, year);

    if (Hive.isBoxOpen('api_cache')) {
      final raw = Hive.box('api_cache').get(cacheKey);
      if (raw is Map &&
          DateTime.now().millisecondsSinceEpoch - (raw['ts'] as int? ?? 0) <
              _ttlMs &&
          raw['items'] is List) {
        final cached = (raw['items'] as List)
            .whereType<Map>()
            .map((e) => DiscoveryAnimeCard.fromAniList(Map<String, dynamic>.from(e)))
            .where((c) => c.isPlayableOnYlnime)
            .toList();
        if (cached.isNotEmpty) return cached;
      }
    }

    const query = r'''
      query ($season: MediaSeason, $year: Int) {
        Page(page: 1, perPage: 25) {
          media(season: $season, seasonYear: $year, type: ANIME, sort: POPULARITY_DESC) {
            id
            title { romaji english }
            synonyms
            bannerImage
            coverImage { extraLarge large }
            meanScore
            season
            seasonYear
            genres
          }
        }
      }
    ''';

    List<DiscoveryAnimeCard> rawCards = const [];
    try {
      final res = await http
          .post(
            Uri.parse(_endpoint),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'query': query,
              'variables': {'season': season, 'year': year},
            }),
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final media = decoded?['data']?['Page']?['media'];
        if (media is List) {
          rawCards = media
              .whereType<Map>()
              .map((e) => DiscoveryAnimeCard.fromAniList(Map<String, dynamic>.from(e)))
              .toList();
        }
      }
    } catch (_) {}

    final matched = await _matchCardsAgainstYlnime(
      rawCards,
      maxRemoteLookups: 6,
      targetCount: 12,
    );

    // Backfill with ongoing catalog items on YLnime so Seasonal never shows dead links.
    if (matched.length < 8) {
      try {
        final ongoing = await _animeService.fetchOngoingAnime(1);
        final seen = matched.map((c) => c.ylnimeEndpoint).toSet();
        for (final a in ongoing) {
          if (a.endpoint.isEmpty || seen.contains(a.endpoint)) continue;
          seen.add(a.endpoint);
          matched.add(
            DiscoveryAnimeCard(
              anilistId: 0,
              title: a.title,
              imageUrl: a.thumb,
              seasonLabel: '$season $year',
              ylnimeEndpoint: a.endpoint,
              ylnimeTitle: a.title,
            ),
          );
          if (matched.length >= 12) break;
        }
      } catch (_) {}
    }

    if (matched.isNotEmpty && Hive.isBoxOpen('api_cache')) {
      await Hive.box('api_cache').put(cacheKey, {
        'ts': DateTime.now().millisecondsSinceEpoch,
        'items': matched.map((e) => e.toCacheMap()).toList(),
      });
    }
    return matched;
  }

  Future<List<DiscoveryAnimeCard>> pickAnimatchByMood(String moodKey) async {
    final genres = genresForMood(moodKey);
    const query = r'''
      query ($genres: [String]) {
        Page(page: 1, perPage: 20) {
          media(genre_in: $genres, type: ANIME, sort: SCORE_DESC) {
            id
            title { romaji english }
            synonyms
            bannerImage
            coverImage { extraLarge large }
            meanScore
            season
            seasonYear
            genres
          }
        }
      }
    ''';

    List<DiscoveryAnimeCard> rawList = const [];
    try {
      final res = await http
          .post(
            Uri.parse(_endpoint),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'query': query,
              'variables': {'genres': genres},
            }),
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final media = jsonDecode(res.body)?['data']?['Page']?['media'];
        if (media is List) {
          rawList = media
              .whereType<Map>()
              .map((e) => DiscoveryAnimeCard.fromAniList(Map<String, dynamic>.from(e)))
              .toList()
            ..shuffle();
        }
      }
    } catch (_) {}

    final playable = await _matchCardsAgainstYlnime(
      rawList,
      maxRemoteLookups: 5,
      targetCount: 3,
    );

    if (playable.length < 3) {
      try {
        final fallbackCatalog = List<OngoingAnime>.from(
          await _animeService.fetchOngoingAnime(1),
        )..shuffle();
        final seen = playable.map((c) => c.ylnimeEndpoint).toSet();
        for (final a in fallbackCatalog) {
          if (a.endpoint.isEmpty || seen.contains(a.endpoint)) continue;
          seen.add(a.endpoint);
          playable.add(
            DiscoveryAnimeCard(
              anilistId: 0,
              title: a.title,
              imageUrl: a.thumb,
              genres: genres,
              ylnimeEndpoint: a.endpoint,
              ylnimeTitle: a.title,
            ),
          );
          if (playable.length >= 3) break;
        }
      } catch (_) {}
    }

    return playable.take(3).toList();
  }

  static bool _isFinishedYlnimeDetail(AnimeDetail detail, int minYear) {
    final statusLower = detail.detail
        .firstWhere(
          (r) => r.toLowerCase().startsWith('status:'),
          orElse: () => '',
        )
        .toLowerCase();
    final typeLower = detail.detail
        .firstWhere(
          (r) => r.toLowerCase().startsWith('tipe:'),
          orElse: () => '',
        )
        .toLowerCase();
    final yearRow = detail.detail.firstWhere(
      (r) => r.toLowerCase().startsWith('tahun'),
      orElse: () => '',
    );
    final yearMatch = RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(yearRow);
    final parsedYear =
        yearMatch != null ? int.tryParse(yearMatch.group(1)!) ?? 0 : 0;

    if (parsedYear < minYear || typeLower.contains('movie')) return false;
    if (detail.episodes.length <= 1) return false;

    final lastEpTitle = detail.episodes.first.title.toLowerCase();
    final hasEndMarker =
        RegExp(r'\((end|tamat)\)|\btamat\b').hasMatch(lastEpTitle);
    return statusLower.contains('completed') || hasEndMarker;
  }

  /// Queries AniList for recently finished seasonal Japanese TV/ONA series and
  /// verifies each matched YLnime detail page for current-year completion / `(End)`.
  Future<List<DiscoveryAnimeCard>> fetchRecentlyFinishedTvAnime({
    Set<String> excludeNormalizedSlugs = const <String>{},
    DateTime? now,
  }) async {
    final dt = now ?? DateTime.now();
    final minYear = dt.month <= 2 ? dt.year - 1 : dt.year;
    final endFuzzy = dt.year * 10000 + dt.month * 100 + dt.day;
    final cacheKey = 'anilist_recently_finished_${dt.year}_${dt.month}_v2';

    if (Hive.isBoxOpen('api_cache')) {
      final raw = Hive.box('api_cache').get(cacheKey);
      if (raw is Map &&
          DateTime.now().millisecondsSinceEpoch - (raw['ts'] as int? ?? 0) <
              _ttlMs &&
          raw['items'] is List) {
        final cached = (raw['items'] as List)
            .whereType<Map>()
            .map((e) => DiscoveryAnimeCard.fromAniList(Map<String, dynamic>.from(e)))
            .where((c) => c.isPlayableOnYlnime)
            .toList();
        if (cached.isNotEmpty) return cached;
      }
    }

    const query = r'''
      query ($end: FuzzyDateInt, $year: Int) {
        Page(page: 1, perPage: 25) {
          media(
            type: ANIME,
            countryOfOrigin: "JP",
            status: FINISHED,
            format_in: [TV, TV_SHORT, ONA],
            seasonYear: $year,
            episodes_greater: 4,
            endDate_lesser: $end,
            sort: [END_DATE_DESC, POPULARITY_DESC]
          ) {
            id
            title { romaji english }
            synonyms
            bannerImage
            coverImage { extraLarge large }
            meanScore
            episodes
            endDate { year month day }
            season
            seasonYear
            genres
          }
        }
      }
    ''';

    List<DiscoveryAnimeCard> rawCards = const [];
    try {
      final res = await http
          .post(
            Uri.parse(_endpoint),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'query': query,
              'variables': {'end': endFuzzy, 'year': dt.year},
            }),
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final media = jsonDecode(res.body)?['data']?['Page']?['media'];
        if (media is List) {
          rawCards = media
              .whereType<Map>()
              .map((e) => DiscoveryAnimeCard.fromAniList(Map<String, dynamic>.from(e)))
              .toList();
        }
      }
    } catch (_) {}

    final matched = await _matchCardsAgainstYlnime(
      rawCards,
      maxRemoteLookups: 18,
      targetCount: 18,
    );

    final verified = <DiscoveryAnimeCard>[];
    if (matched.isNotEmpty) {
      final checks = await Future.wait(
        matched.take(16).map((card) async {
          final ep = card.ylnimeEndpoint;
          if (ep == null || ep.isEmpty) return null;
          try {
            final detail = await _animeService
                .fetchAnimeDetail(ep)
                .timeout(const Duration(seconds: 5));
            if (!_isFinishedYlnimeDetail(detail, minYear)) return null;
            return DiscoveryAnimeCard(
              anilistId: card.anilistId,
              title: card.title,
              altTitles: card.altTitles,
              imageUrl: detail.thumb.isNotEmpty ? detail.thumb : card.imageUrl,
              bannerUrl: card.bannerUrl,
              score: card.score,
              seasonLabel: card.seasonLabel,
              genres: card.genres,
              episodeCount: detail.episodes.length,
              endDateLabel: card.endDateLabel,
              ylnimeEndpoint: detail.slug.isNotEmpty ? detail.slug : ep,
              ylnimeTitle: detail.title.isNotEmpty ? detail.title : card.ylnimeTitle,
            );
          } catch (_) {
            return null;
          }
        }),
      );
      for (final item in checks) {
        if (item != null) verified.add(item);
      }
    }

    if (verified.isNotEmpty && Hive.isBoxOpen('api_cache')) {
      await Hive.box('api_cache').put(cacheKey, {
        'ts': DateTime.now().millisecondsSinceEpoch,
        'items': verified.map((e) => e.toCacheMap()).toList(),
      });
    }
    return verified;
  }
}
