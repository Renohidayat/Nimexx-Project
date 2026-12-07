import 'dart:convert';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:hive_flutter/hive_flutter.dart';
import '../model/ongoing_anime.dart';
import '../model/anime_detail.dart';
import '../model/episode_detail.dart';
import '../model/anime_list_item.dart';
import '../model/release_schedule.dart';
import '../model/search_anime_item.dart';
import '../model/genre_model.dart';
import '../model/anime_model.dart';
import 'remote_config_service.dart';

class PaginatedResult<T> {
  final List<T> items;
  final bool hasNext;
  final int currentPage;

  PaginatedResult({
    required this.items,
    required this.hasNext,
    required this.currentPage,
  });
}

class AnimeService {
  final String baseUrl;
  late final Box _cacheBox;

  AnimeService({String? baseUrl})
      : baseUrl = (baseUrl ?? RemoteConfigService.baseUrl)
            .replaceAll(RegExp(r'/+$'), '') {
    if (Hive.isBoxOpen('api_cache')) {
      _cacheBox = Hive.box('api_cache');
    }
  }

  Future<http.Response> get(
    Uri uri, {
    int maxRetries = 3,
    Duration timeout = const Duration(seconds: 15),
    int retryDelayMs = 300,
    bool forceRefresh = false,
  }) {
    return _getWithRetry(
      uri,
      maxRetries: maxRetries,
      timeout: timeout,
      retryDelayMs: retryDelayMs,
      forceRefresh: forceRefresh,
    );
  }

  Future<http.Response> _getWithRetry(
    Uri uri, {
    int maxRetries = 3,
    Duration timeout = const Duration(seconds: 15),
    int retryDelayMs = 300,
    bool forceRefresh = false,
  }) async {
    final cacheKey = 'ylnime__$uri';
    Map? cachedData;

    if (Hive.isBoxOpen('api_cache')) {
      cachedData = _cacheBox.get(cacheKey);
      if (!forceRefresh && cachedData != null) {
        final int timestamp = cachedData['timestamp'] ?? 0;
        final int now = DateTime.now().millisecondsSinceEpoch;
        if (now - timestamp < 600000) {
          debugPrint('✅ [CACHE HIT] $cacheKey');
          return http.Response(
            cachedData['body'],
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
      }
    }

    http.Response? lastResponse;

    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      final isLastAttempt = attempt == maxRetries;

      try {
        final res = await http.get(uri).timeout(timeout);

        if (res.statusCode < 500) {
          if (res.statusCode == 200 && Hive.isBoxOpen('api_cache')) {
            if (_isCacheableSuccessBody(res.body)) {
              _cacheBox.put(cacheKey, {
                'body': res.body,
                'timestamp': DateTime.now().millisecondsSinceEpoch,
              });
              debugPrint('🌐 [NETWORK SUCCESS] Cached $cacheKey');
            }
          }
          return res;
        }
        lastResponse = res;
      } catch (e) {
        if (isLastAttempt) {
          if (cachedData != null) {
            debugPrint('⚠️ [OFFLINE FALLBACK] $cacheKey');
            return http.Response(
              cachedData['body'],
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          rethrow;
        }
      }

      if (!isLastAttempt) {
        await Future.delayed(Duration(milliseconds: retryDelayMs * attempt));
      }
    }

    if (lastResponse != null) return lastResponse;
    throw Exception('Failed to fetch data after $maxRetries attempts');
  }

  bool _isCacheableSuccessBody(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return false;
      if (decoded['status'] != true) return false;
      final data = decoded['data'];
      if (data == null) return false;
      if (data is List && data.isEmpty) return false;
      return true;
    } catch (_) {
      return false;
    }
  }

  List<dynamic> _extractList(Map<String, dynamic> json, List<String> keys) {
    for (final k in keys) {
      final val = json[k];
      if (val is List) return val;
    }
    return const [];
  }

  // ---------------------------------------------------------------------------
  // Genres
  // ---------------------------------------------------------------------------

  Future<List<GenreModel>> fetchGenres() async {
    final res = await _getWithRetry(Uri.parse('$baseUrl/genres'));
    if (res.statusCode != 200) {
      throw Exception('HTTP ${res.statusCode}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (data['status'] != true) {
      throw Exception('API: ${data['message']}');
    }

    final list = _extractList(data, ['data', 'genres']);
    return list
        .whereType<Map<String, dynamic>>()
        .map((g) => GenreModel.fromJson(g))
        .toList();
  }

  Future<PaginatedResult<AnimeModel>> fetchAnimeByGenrePage(
    String slug, {
    int page = 1,
  }) async {
    final safeSlug = Uri.encodeComponent(Uri.decodeComponent(slug));
    final url = '$baseUrl/genres/$safeSlug?page=$page';
    debugPrint('➡️ GET $url');

    final res = await _getWithRetry(Uri.parse(url));
    if (res.statusCode != 200) {
      throw Exception('HTTP ${res.statusCode}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (data['status'] != true) {
      throw Exception(data['message']);
    }

    final list = _extractList(data, ['data', 'genreAnime']);
    final items = list
        .whereType<Map<String, dynamic>>()
        .map((e) => AnimeModel.fromJson(e))
        .toList();
    final pagination = data['pagination'];
    final hasNext = pagination is Map ? (pagination['has_next'] == true) : items.isNotEmpty;

    return PaginatedResult(
      items: items,
      hasNext: hasNext,
      currentPage: page,
    );
  }

  Future<List<AnimeModel>> fetchAnimeByGenre(
    String endpoint, {
    int page = 1,
  }) async {
    final result = await fetchAnimeByGenrePage(endpoint, page: page);
    return result.items;
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------

  Future<List<SearchAnimeItem>> searchAnime(String query) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return [];

    final uri = Uri.parse('$baseUrl/search/${Uri.encodeComponent(cleanQuery)}');
    final res = await _getWithRetry(uri);

    if (res.statusCode != 200) {
      throw Exception('Failed to search');
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    if (json['status'] != true) {
      throw Exception(json['message'] ?? 'Search failed');
    }

    final list = _extractList(json, ['data', 'search']);
    return list
        .whereType<Map<String, dynamic>>()
        .map((e) => SearchAnimeItem.fromJson(e))
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Schedule & Lists
  // ---------------------------------------------------------------------------

  Future<List<ReleaseSchedule>> fetchSchedule() async {
    final response = await _getWithRetry(Uri.parse('$baseUrl/schedule'));
    if (response.statusCode != 200) {
      throw Exception('Failed to load release schedule');
    }

    final jsonData = jsonDecode(response.body) as Map<String, dynamic>;
    if (jsonData['status'] != true) {
      throw Exception(jsonData['message'] ?? 'Failed to load release schedule');
    }

    final data = jsonData['data'];
    if (data is List) {
      final List<ReleaseSchedule> flattened = [];
      for (final entry in data) {
        if (entry is! Map<String, dynamic>) continue;
        // YLnime-API format: [{ day, date, is_today, anime_list: [...] }]
        if (entry['anime_list'] is List) {
          final dayName = (entry['day'] ?? '').toString();
          final dateStr = (entry['date'] ?? '').toString();
          for (final anime in entry['anime_list'] as List) {
            if (anime is Map<String, dynamic>) {
              flattened.add(
                ReleaseSchedule.fromJson({
                  ...anime,
                  'day': dayName,
                  'date': dateStr,
                }),
              );
            }
          }
        } else {
          flattened.add(ReleaseSchedule.fromJson(entry));
        }
      }
      return flattened;
    }

    return const [];
  }

  Future<List<AnimeListItem>> fetchAnimeList({String? letter}) async {
    final cleanLetter = (letter ?? '').trim().toUpperCase();
    final uri = cleanLetter.isNotEmpty
        ? Uri.parse('$baseUrl/anime-list?letter=${Uri.encodeComponent(cleanLetter)}')
        : Uri.parse('$baseUrl/anime-list');

    final response = await _getWithRetry(uri);
    if (response.statusCode != 200) {
      throw Exception('Failed to load anime list');
    }

    final jsonData = jsonDecode(response.body) as Map<String, dynamic>;
    final list = _extractList(jsonData, ['data', 'anime_list']);
    return list
        .whereType<Map<String, dynamic>>()
        .map((item) => AnimeListItem.fromJson(item))
        .toList();
  }

  Future<List<OngoingAnime>> fetchRecommendations() async {
    final response = await _getWithRetry(Uri.parse('$baseUrl/recommendations'));
    if (response.statusCode != 200) {
      throw Exception('Failed to load recommendations: ${response.statusCode}');
    }

    final jsonData = jsonDecode(response.body) as Map<String, dynamic>;
    final list = _extractList(jsonData, ['data']);
    return list
        .whereType<Map<String, dynamic>>()
        .map((anime) => OngoingAnime.fromJson(anime))
        .toList();
  }

  /// Parses YLnime "Top Anime (Berdasarkan Views)" tabs (`#top-today`..`#top-thirtydays`).
  static List<OngoingAnime> parsePopularFromHtml(String htmlBody) {
    final document = html_parser.parse(htmlBody);
    const tabs = [
      '#top-today',
      '#top-yesterday',
      '#top-sevendays',
      '#top-thirtydays',
    ];
    final seenSlugs = <String>{};
    final results = <OngoingAnime>[];

    for (final tabId in tabs) {
      final cards = document.querySelectorAll('$tabId .card.h-100');
      for (int i = 0; i < cards.length; i++) {
        final card = cards[i];
        final imgEl = card.querySelector('.card-img-top');
        final rawTitle = (card.querySelector('.card-title')?.text ?? '').trim();
        final altTitle = (imgEl?.attributes['alt'] ?? '').trim();
        final title = rawTitle.isNotEmpty
            ? rawTitle
            : (altTitle.toLowerCase() != 'cover' ? altTitle : '');

        final rawThumb = (imgEl?.attributes['src'] ?? '').trim();
        final thumb = rawThumb.startsWith('http')
            ? rawThumb
            : (rawThumb.isNotEmpty
                ? 'https://ylnime.com/${rawThumb.replaceFirst(RegExp(r'^/+'), '')}'
                : '');

        final href =
            (card.querySelector('a.stretched-link')?.attributes['href'] ?? '')
                .trim();
        String slug = '';
        final qIdx = href.indexOf('?');
        if (qIdx != -1) {
          slug = (Uri.splitQueryString(href.substring(qIdx + 1))['series'] ?? '')
              .trim();
        }

        final normSlug = slug.replaceAll(RegExp(r'/+$'), '').toLowerCase();
        if (title.isEmpty || normSlug.isEmpty || seenSlugs.contains(normSlug)) {
          continue;
        }
        seenSlugs.add(normSlug);

        final rankText = (card.querySelector('.badge')?.text ?? '').trim();
        final rank = int.tryParse(rankText) ?? (i + 1);
        final views = (card.querySelector('small.text-muted')?.text ?? '').trim();

        results.add(
          OngoingAnime.fromJson({
            'title': title,
            'slug': slug,
            'thumb': thumb,
            'rank': rank,
            'views': views,
          }),
        );
      }
    }
    return results;
  }

  Future<List<OngoingAnime>> fetchPopularAnime({String period = 'all'}) async {
    // 1. Primary path: custom YLnime-API `/api/v1/popular` endpoint
    try {
      final response = await _getWithRetry(
        Uri.parse('$baseUrl/popular?period=${Uri.encodeComponent(period)}'),
        maxRetries: 1,
        timeout: const Duration(seconds: 6),
      );
      if (response.statusCode == 200) {
        final jsonData = jsonDecode(response.body) as Map<String, dynamic>;
        final list = _extractList(jsonData, ['data']);
        final parsed = list
            .whereType<Map<String, dynamic>>()
            .map((anime) => OngoingAnime.fromJson(anime))
            .where((a) => a.endpoint.isNotEmpty && a.title.isNotEmpty)
            .toList();
        if (parsed.isNotEmpty) return parsed;
      }
    } catch (_) {}

    // 2. Mobile fallback before YLnime-API is redeployed: parse Top Anime directly
    if (!kIsWeb) {
      try {
        final directRes = await http
            .get(
              Uri.parse('https://ylnime.com/index.php'),
              headers: const {
                'User-Agent':
                    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
              },
            )
            .timeout(const Duration(seconds: 8));
        if (directRes.statusCode == 200) {
          final parsed = parsePopularFromHtml(directRes.body);
          if (parsed.isNotEmpty) return parsed;
        }
      } catch (_) {}
    }

    // 3. Final graceful fallback
    try {
      final recs = await fetchRecommendations();
      if (recs.isNotEmpty) return recs;
    } catch (_) {}

    return fetchOngoingAnime(1);
  }

  Future<List<OngoingAnime>> fetchOngoingAnime([int page = 1]) async {
    // YLnime /ongoing.php tidak memiliki pagination; halaman > 1 kosong
    if (page > 1) return [];

    final response = await _getWithRetry(Uri.parse('$baseUrl/ongoing'));
    if (response.statusCode != 200) {
      throw Exception('Failed to load ongoing anime: ${response.statusCode}');
    }

    final jsonData = jsonDecode(response.body) as Map<String, dynamic>;
    final animeList = _extractList(jsonData, ['data', 'ongoing']);
    return animeList
        .whereType<Map<String, dynamic>>()
        .map((anime) => OngoingAnime.fromJson(anime))
        .toList();
  }

  Future<PaginatedResult<OngoingAnime>> fetchCompletedAnimePage(int page) async {
    final response = await _getWithRetry(
      Uri.parse('$baseUrl/completed?page=$page'),
    );
    if (response.statusCode != 200) {
      throw Exception('Failed to load completed anime: ${response.statusCode}');
    }

    final jsonData = jsonDecode(response.body) as Map<String, dynamic>;
    final animeList = _extractList(jsonData, ['data', 'completed']);
    final items = animeList
        .whereType<Map<String, dynamic>>()
        .map((anime) => OngoingAnime.fromJson(anime))
        .toList();
    final pagination = jsonData['pagination'];
    final hasNext = pagination is Map ? (pagination['has_next'] == true) : items.isNotEmpty;

    return PaginatedResult(
      items: items,
      hasNext: hasNext,
      currentPage: page,
    );
  }

  Future<List<OngoingAnime>> fetchCompletedAnime(int page) async {
    final res = await fetchCompletedAnimePage(page);
    return res.items;
  }

  /// Fetches TV/ONA series that recently completed airing (excluding movies & ongoing),
  /// returning an empty list gracefully if the backend deployment hasn't added the route yet.
  Future<List<OngoingAnime>> fetchRecentlyCompletedAnime({
    bool forceRefresh = false,
  }) async {
    try {
      final response = await _getWithRetry(
        Uri.parse('$baseUrl/recently-completed'),
        maxRetries: 1,
        timeout: const Duration(seconds: 7),
        forceRefresh: forceRefresh,
      );
      if (response.statusCode != 200) return const [];
      final jsonData = jsonDecode(response.body) as Map<String, dynamic>;
      if (jsonData['status'] != true) return const [];
      final list = _extractList(jsonData, ['data']);
      return list
          .whereType<Map<String, dynamic>>()
          .map((anime) => OngoingAnime.fromJson(anime))
          .where((a) => a.endpoint.isNotEmpty && a.title.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<OngoingAnime>> fetchMovieAnime() async {
    final response = await _getWithRetry(Uri.parse('$baseUrl/movie'));
    if (response.statusCode != 200) {
      throw Exception('Failed to load movie anime: ${response.statusCode}');
    }
    final jsonData = jsonDecode(response.body) as Map<String, dynamic>;
    final animeList = _extractList(jsonData, ['data', 'movie']);
    return animeList
        .whereType<Map<String, dynamic>>()
        .map((anime) => OngoingAnime.fromJson(anime))
        .where((a) => a.endpoint.isNotEmpty && a.title.isNotEmpty)
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Detail
  // ---------------------------------------------------------------------------

  Future<AnimeDetail> fetchAnimeDetail(
    String slug, {
    bool forceRefresh = false,
  }) async {
    final safeSlug = Uri.encodeComponent(Uri.decodeComponent(slug));
    final uri = Uri.parse('$baseUrl/detail/$safeSlug');

    try {
      final response = await _getWithRetry(uri, forceRefresh: forceRefresh);
      if (response.statusCode != 200) {
        throw Exception('Failed to load anime detail: ${response.statusCode}');
      }

      final jsonData = jsonDecode(response.body);
      if (jsonData is Map<String, dynamic>) {
        if (jsonData['data'] is Map) {
          final detailData = Map<String, dynamic>.from(jsonData['data']);
          detailData['slug'] = detailData['slug'] ?? slug;
          return AnimeDetail.fromJson(detailData);
        }

        // Legacy fallback shape
        if (jsonData['anime_detail'] is Map) {
          final detailData = Map<String, dynamic>.from(jsonData['anime_detail']);
          detailData['episode_list'] = jsonData['episode_list'] ?? [];
          return AnimeDetail.fromJson(detailData);
        }
      }

      throw Exception('Data detail anime tidak ditemukan di server.');
    } catch (e) {
      debugPrint('Error in fetchAnimeDetail: $e');
      if (Hive.isBoxOpen('api_cache')) {
        _cacheBox.delete('ylnime__$uri');
      }
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // Episode
  // ---------------------------------------------------------------------------

  Future<EpisodeDetail> fetchEpisodeDetail(
    String episodeId, {
    String? animeEndpoint,
    String? animeTitle,
    String? reso,
    bool forceRefresh = false,
  }) async {
    try {
      String resolvedSlug = (animeEndpoint ?? '').trim();

      // Jika episodePage dibuka tanpa animeEndpoint (mis. dari komentar/notifikasi lama),
      // cari slug seri berdasarkan animeTitle via YLnime search.
      if (resolvedSlug.isEmpty && (animeTitle ?? '').trim().isNotEmpty) {
        try {
          final matches = await searchAnime(animeTitle!.trim());
          if (matches.isNotEmpty) {
            final lowerTarget = animeTitle.trim().toLowerCase();
            final exact = matches.where(
              (m) => m.title.trim().toLowerCase() == lowerTarget,
            );
            resolvedSlug = (exact.isNotEmpty ? exact.first : matches.first).endpoint;
          }
        } catch (e) {
          debugPrint('Fallback search slug failed: $e');
        }
      }

      if (resolvedSlug.isEmpty) {
        throw Exception(
          'Slug seri anime tidak tersedia untuk memuat episode ini.',
        );
      }

      final safeSlug = Uri.encodeComponent(Uri.decodeComponent(resolvedSlug));
      final safeEpId = Uri.encodeComponent(Uri.decodeComponent(episodeId));
      final resoQuery =
          (reso != null && reso.isNotEmpty) ? '?reso=${Uri.encodeComponent(reso)}' : '';

      final response = await _getWithRetry(
        Uri.parse('$baseUrl/episode/$safeSlug/$safeEpId$resoQuery'),
        forceRefresh: forceRefresh,
      );

      if (response.statusCode != 200) {
        throw Exception(
          'Failed to load episode detail: ${response.statusCode}',
        );
      }

      final jsonData = jsonDecode(response.body) as Map<String, dynamic>;
      if (jsonData['status'] != true || jsonData['data'] is! Map) {
        throw Exception(
          jsonData['message'] ?? 'Episode detail tidak tersedia',
        );
      }

      final epData = Map<String, dynamic>.from(jsonData['data'] as Map);
      return EpisodeDetail.fromJson(epData);
    } catch (e) {
      debugPrint('Error in fetchEpisodeDetail: $e');
      rethrow;
    }
  }
}
