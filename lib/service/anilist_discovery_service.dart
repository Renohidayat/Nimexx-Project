import 'dart:convert';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;

class DiscoveryAnimeCard {
  final int anilistId;
  final String title;
  final String imageUrl;
  final String bannerUrl;
  final double? score;
  final String seasonLabel;
  final List<String> genres;

  const DiscoveryAnimeCard({
    required this.anilistId,
    required this.title,
    required this.imageUrl,
    this.bannerUrl = '',
    this.score,
    this.seasonLabel = '',
    this.genres = const [],
  });

  factory DiscoveryAnimeCard.fromAniList(Map<String, dynamic> m) {
    final t = m['title'] is Map ? m['title'] as Map : const {};
    final cover = m['coverImage'] is Map ? m['coverImage'] as Map : const {};
    final rawScore = m['meanScore'];
    final int? scoreInt =
        rawScore is int ? rawScore : int.tryParse((rawScore ?? '').toString());
    final gList = m['genres'] is List
        ? (m['genres'] as List).map((e) => e.toString()).toList()
        : const <String>[];
    final season = (m['season'] ?? '').toString();
    final year = (m['seasonYear'] ?? '').toString();
    return DiscoveryAnimeCard(
      anilistId: m['id'] is int ? m['id'] as int : 0,
      title: (t['romaji'] ?? t['english'] ?? 'Anime').toString(),
      imageUrl: (cover['extraLarge'] ?? cover['large'] ?? '').toString(),
      bannerUrl: (m['bannerImage'] ?? '').toString(),
      score: scoreInt != null && scoreInt > 0 ? scoreInt / 10.0 : null,
      seasonLabel:
          season.isNotEmpty && year.isNotEmpty ? '$season $year' : year,
      genres: gList,
    );
  }
}

/// Fetches AniList Seasonal highlights and Mood-based Animatch picks with 12h Hive caching.
class AniListDiscoveryService {
  static const String _endpoint = 'https://graphql.anilist.co';
  static const String _cacheKey = 'anilist_seasonal_v1';
  static const int _ttlMs = 12 * 60 * 60 * 1000;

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

  Future<List<DiscoveryAnimeCard>> fetchSeasonalAnime() async {
    if (Hive.isBoxOpen('api_cache')) {
      final raw = Hive.box('api_cache').get(_cacheKey);
      if (raw is Map &&
          DateTime.now().millisecondsSinceEpoch - (raw['ts'] as int? ?? 0) <
              _ttlMs &&
          raw['items'] is List) {
        return (raw['items'] as List)
            .whereType<Map>()
            .map((e) => DiscoveryAnimeCard.fromAniList(Map<String, dynamic>.from(e)))
            .toList();
      }
    }

    final (season, year) = currentSeason();
    const query = r'''
      query ($season: MediaSeason, $year: Int) {
        Page(page: 1, perPage: 12) {
          media(season: $season, seasonYear: $year, type: ANIME, sort: POPULARITY_DESC) {
            id
            title { romaji english }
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
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      final media = decoded?['data']?['Page']?['media'];
      if (media is! List) return const [];

      if (Hive.isBoxOpen('api_cache')) {
        await Hive.box('api_cache').put(_cacheKey, {
          'ts': DateTime.now().millisecondsSinceEpoch,
          'items': media,
        });
      }
      return media
          .whereType<Map>()
          .map((e) => DiscoveryAnimeCard.fromAniList(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<DiscoveryAnimeCard>> pickAnimatchByMood(String moodKey) async {
    final genres = genresForMood(moodKey);
    const query = r'''
      query ($genres: [String]) {
        Page(page: 1, perPage: 15) {
          media(genre_in: $genres, type: ANIME, sort: SCORE_DESC) {
            id
            title { romaji english }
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
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return const [];
      final media = jsonDecode(res.body)?['data']?['Page']?['media'];
      if (media is! List) return const [];
      final list = media
          .whereType<Map>()
          .map((e) => DiscoveryAnimeCard.fromAniList(Map<String, dynamic>.from(e)))
          .toList()
        ..shuffle();
      return list.take(3).toList();
    } catch (_) {
      return const [];
    }
  }
}
