import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'anilist_discovery_service.dart';
import 'anime_service.dart';
import 'banner_artwork_service.dart';
import 'remote_config_service.dart';

/// Recovers and normalizes anime cover URLs across API migrations.
///
/// Old favorites, watch history, downloads, and chat tags may contain URLs
/// pointing to retired API hosts (for example old `/proxy-image?url=...`
/// endpoints or expired hotlink domains). This service:
/// 1. Extracts canonical upstream URLs before writing to Firestore/Hive so future
///    API changes never break saved records.
/// 2. Rewrites stale `/proxy-image` URLs to the active `RemoteConfigService.baseUrl`.
/// 3. Falls back automatically by anime title/slug across AniList, the active
///    anime API search endpoint, and Kitsu, caching healed URLs locally.
class ArtworkRecoveryService {
  ArtworkRecoveryService._({
    http.Client? client,
    AnimeService? animeService,
  })  : _client = client ?? http.Client(),
        _animeService = animeService;

  @visibleForTesting
  factory ArtworkRecoveryService.forTesting({
    http.Client? client,
    AnimeService? animeService,
  }) {
    return ArtworkRecoveryService._(
      client: client,
      animeService: animeService,
    );
  }

  static final ArtworkRecoveryService instance = ArtworkRecoveryService._();

  static const String _anilistEndpoint = 'https://graphql.anilist.co';
  static const String _kitsuEndpoint = 'https://kitsu.io/api/edge/anime';
  static const String _cachePrefix = 'artwork_recovery_v1__';
  static const int _cacheTtlMs = 30 * 24 * 60 * 60 * 1000; // 30 days

  static const List<String> _proxySupportedHosts = [
    'cdn.myanimelist.net',
    'myanimelist.net',
    'ylnime.com',
    'www.ylnime.com',
    's4.anilist.co',
    'media.kitsu.app',
    'media.kitsu.io',
  ];

  final http.Client _client;
  final AnimeService? _animeService;
  final Map<String, String> _memoryCache = <String, String>{};
  final Map<String, Future<String?>> _inflight = <String, Future<String?>>{};

  /// Extracts the underlying upstream HTTP(S) image URL from stored proxy URLs
  /// so databases store canonical, API-agnostic artwork references.
  static String extractCanonicalSourceUrl(String rawUrl) {
    var current = rawUrl.trim();
    if (current.isEmpty || current.toLowerCase() == 'null') return '';

    for (var depth = 0; depth < 3; depth++) {
      final parsed = Uri.tryParse(current);
      if (parsed == null) break;
      final pathLower = parsed.path.toLowerCase();
      if (pathLower.endsWith('/proxy-image') ||
          pathLower.endsWith('/proxy_image')) {
        final inner = (parsed.queryParameters['url'] ?? '').trim();
        if (inner.startsWith('http://') || inner.startsWith('https://')) {
          current = inner;
          continue;
        }
      }
      break;
    }

    if (current.startsWith('http://') || current.startsWith('https://')) {
      return current;
    }
    return '';
  }

  static bool _isHostSupportedByProxy(String url) {
    final host = (Uri.tryParse(url)?.host ?? '').toLowerCase();
    return _proxySupportedHosts.any(
      (allowed) => host == allowed || host.endsWith('.$allowed'),
    );
  }

  static String _buildCurrentProxyUrl(String sourceUrl, String baseUrl) {
    final cleanBase = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final encoded = Uri.encodeComponent(sourceUrl);
    return '$cleanBase/proxy-image?url=$encoded';
  }

  /// Derives a clean search query from an anime title or falls back to cleaning
  /// an endpoint slug (e.g. `one-piece-sub-indo` -> `one piece`).
  @visibleForTesting
  static String deriveSearchTitle({
    required String title,
    String endpoint = '',
  }) {
    final cleanedTitle = BannerArtworkService.cleanAnimeSearchTitle(title)
        .replaceAll(RegExp(r'\bEpisode\s*[\d\.\-]+.*$', caseSensitive: false), '')
        .trim();
    if (cleanedTitle.length >= 2 &&
        !const {'anime', 'tanpa judul', '-'}.contains(cleanedTitle.toLowerCase())) {
      return cleanedTitle;
    }

    var slugWords = endpoint
        .trim()
        .replaceAll(RegExp(r'^/+|/+$'), '')
        .replaceAll(
          RegExp(r'-(?:sub-indo|subtitle-indonesia|episode-\d+.*)$',
              caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'[-_]+'), ' ')
        .trim();
    slugWords = BannerArtworkService.cleanAnimeSearchTitle(slugWords);
    return slugWords;
  }

  static String _cacheKeyFor({required String title, String endpoint = ''}) {
    final derived = deriveSearchTitle(title: title, endpoint: endpoint);
    if (derived.isEmpty) return '';
    final normalized = AniListDiscoveryService.normalizeTitleForMatch(derived);
    return '$_cachePrefix$normalized';
  }

  String? getCachedRecoveredUrl({required String title, String endpoint = ''}) {
    final key = _cacheKeyFor(title: title, endpoint: endpoint);
    if (key.isEmpty) return null;

    final mem = _memoryCache[key];
    if (mem != null && mem.isNotEmpty) return mem;

    try {
      if (Hive.isBoxOpen('api_cache')) {
        final raw = Hive.box('api_cache').get(key);
        if (raw is Map) {
          final ts = (raw['ts'] as num?)?.toInt() ?? 0;
          final url = (raw['url'] ?? '').toString().trim();
          if (url.isNotEmpty &&
              DateTime.now().millisecondsSinceEpoch - ts < _cacheTtlMs) {
            _memoryCache[key] = url;
            return url;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  void _saveCachedUrl(String key, String url) {
    if (key.isEmpty || url.isEmpty) return;
    _memoryCache[key] = url;
    try {
      if (Hive.isBoxOpen('api_cache')) {
        Hive.box('api_cache').put(key, {
          'ts': DateTime.now().millisecondsSinceEpoch,
          'url': url,
        });
      }
    } catch (_) {}
  }

  /// Resolves the best URL to attempt first when rendering an anime poster.
  ///
  /// - Rewrites stale `/proxy-image?url=...` hosts to the active [activeBaseUrl].
  /// - Discards dead relative paths from legacy APIs.
  /// - Returns any previously recovered URL cached for [title]/[endpoint].
  String resolveDisplayUrl(
    String rawUrl, {
    String title = '',
    String endpoint = '',
    String? activeBaseUrl,
  }) {
    final cached = getCachedRecoveredUrl(title: title, endpoint: endpoint);
    final base = (activeBaseUrl ?? RemoteConfigService.baseUrl)
        .replaceAll(RegExp(r'/+$'), '');
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty || !trimmed.startsWith('http')) {
      return cached ?? '';
    }

    final parsed = Uri.tryParse(trimmed);
    final baseUri = Uri.tryParse(base);
    final pathLower = (parsed?.path ?? '').toLowerCase();
    final isStaleProxy = (pathLower.endsWith('/proxy-image') ||
            pathLower.endsWith('/proxy_image')) &&
        parsed != null &&
        baseUri != null &&
        parsed.host.toLowerCase() != baseUri.host.toLowerCase();

    if (isStaleProxy) {
      final canonical = extractCanonicalSourceUrl(trimmed);
      if (canonical.isNotEmpty) {
        if (BannerArtworkService.isHighResBannerCdn(canonical)) {
          return canonical;
        }
        if (_isHostSupportedByProxy(canonical)) {
          return _buildCurrentProxyUrl(canonical, base);
        }
      }
      return cached ?? '';
    }

    // If primary was rewritten/resolved once before and failed previously, caller
    // might invoke recoverCoverUrl on errorWidget. Otherwise prefer raw HTTP URL.
    return trimmed;
  }

  /// Attempts multi-source recovery when an anime image is missing or fails to load.
  Future<String?> recoverCoverUrl({
    required String title,
    String endpoint = '',
    String brokenUrl = '',
    String? activeBaseUrl,
  }) async {
    final key = _cacheKeyFor(title: title, endpoint: endpoint);
    final query = deriveSearchTitle(title: title, endpoint: endpoint);
    if (query.isEmpty) return null;

    final base = (activeBaseUrl ?? RemoteConfigService.baseUrl)
        .replaceAll(RegExp(r'/+$'), '');

    // Stage 0: Check cached recovery (skip if identical to failed brokenUrl).
    final existing = getCachedRecoveredUrl(title: title, endpoint: endpoint);
    if (existing != null &&
        existing.isNotEmpty &&
        existing != brokenUrl.trim()) {
      return existing;
    }

    // Stage 1: If brokenUrl wraps a proxy-supported CDN directly without proxy,
    // route it through the current active API proxy first (0 external calls).
    final canonical = extractCanonicalSourceUrl(brokenUrl);
    if (canonical.isNotEmpty && _isHostSupportedByProxy(canonical)) {
      final migrated = BannerArtworkService.isHighResBannerCdn(canonical)
          ? canonical
          : _buildCurrentProxyUrl(canonical, base);
      if (migrated != brokenUrl.trim()) {
        _saveCachedUrl(key, migrated);
        return migrated;
      }
    }

    final dedupKey = key.isNotEmpty ? key : query.toLowerCase();
    final ongoingFuture = _inflight[dedupKey];
    if (ongoingFuture != null) return ongoingFuture;

    final future = _executeRecoveryCascade(
      cacheKey: key,
      query: query,
      brokenUrl: brokenUrl.trim(),
      activeBaseUrl: base,
    );
    _inflight[dedupKey] = future;
    try {
      return await future;
    } finally {
      _inflight.remove(dedupKey);
    }
  }

  Future<String?> _executeRecoveryCascade({
    required String cacheKey,
    required String query,
    required String brokenUrl,
    required String activeBaseUrl,
  }) async {
    // 1. AniList GraphQL coverImage (API-independent CDN)
    final anilistCover = await _fetchAniListCover(query);
    if (anilistCover != null &&
        anilistCover.isNotEmpty &&
        anilistCover != brokenUrl) {
      _saveCachedUrl(cacheKey, anilistCover);
      return anilistCover;
    }

    // 2. Active Anime API search (YLnime-API or future configured source)
    final apiCover = await _fetchActiveApiCover(query, activeBaseUrl);
    if (apiCover != null && apiCover.isNotEmpty && apiCover != brokenUrl) {
      _saveCachedUrl(cacheKey, apiCover);
      return apiCover;
    }

    // 3. Kitsu public fallback
    final kitsuCover = await _fetchKitsuCover(query);
    if (kitsuCover != null &&
        kitsuCover.isNotEmpty &&
        kitsuCover != brokenUrl) {
      _saveCachedUrl(cacheKey, kitsuCover);
      return kitsuCover;
    }

    return null;
  }

  Future<String?> _fetchAniListCover(String query) async {
    const gql = r'''
      query ($search: String) {
        Page(page: 1, perPage: 5) {
          media(search: $search, type: ANIME, sort: SEARCH_MATCH) {
            title { romaji english }
            synonyms
            coverImage { extraLarge large }
          }
        }
      }
    ''';

    try {
      final res = await _client
          .post(
            Uri.parse(_anilistEndpoint),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'query': gql,
              'variables': {'search': query},
            }),
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return null;
      final media = jsonDecode(res.body)?['data']?['Page']?['media'];
      if (media is! List || media.isEmpty) return null;

      String? bestUrl;
      double bestScore = -1;
      for (final item in media.whereType<Map>()) {
        final t = item['title'] is Map ? item['title'] as Map : const {};
        final synonyms = item['synonyms'] is List
            ? (item['synonyms'] as List).map((e) => e.toString())
            : const <String>[];
        final cover =
            item['coverImage'] is Map ? item['coverImage'] as Map : const {};
        final imgUrl =
            (cover['extraLarge'] ?? cover['large'] ?? '').toString().trim();
        if (imgUrl.isEmpty) continue;

        final candidates = [
          (t['romaji'] ?? '').toString(),
          (t['english'] ?? '').toString(),
          ...synonyms,
        ].where((s) => s.trim().isNotEmpty);

        var itemScore = 0.0;
        for (final cand in candidates) {
          final s = AniListDiscoveryService.titleSimilarity(query, cand);
          if (s > itemScore) itemScore = s;
        }
        if (itemScore > bestScore) {
          bestScore = itemScore;
          bestUrl = imgUrl;
        }
      }

      if (bestUrl != null && bestScore >= 0.45) {
        return bestUrl;
      }
      // If AniList SEARCH_MATCH still returned a single clear first hit with valid cover:
      final first = media.first;
      if (first is Map) {
        final cover = first['coverImage'];
        if (cover is Map) {
          final fallback =
              (cover['extraLarge'] ?? cover['large'] ?? '').toString().trim();
          if (fallback.isNotEmpty) return fallback;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _fetchActiveApiCover(String query, String baseUrl) async {
    try {
      final service = _animeService ?? AnimeService(baseUrl: baseUrl);
      final results = await service
          .searchAnime(query)
          .timeout(const Duration(seconds: 5));
      if (results.isEmpty) return null;

      final catalog = results
          .map((s) => (endpoint: s.endpoint, title: s.title, thumb: s.thumb))
          .toList();
      final hit =
          AniListDiscoveryService.findBestCatalogMatch([query], catalog) ??
              catalog.first;
      final thumb = hit.thumb.trim();
      if (!thumb.startsWith('http')) return null;
      return _buildCurrentProxyUrl(thumb, baseUrl);
    } catch (_) {
      return null;
    }
  }

  Future<String?> _fetchKitsuCover(String query) async {
    try {
      final uri = Uri.parse(_kitsuEndpoint).replace(
        queryParameters: {'filter[text]': query, 'page[limit]': '3'},
      );
      final res = await _client.get(uri).timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return null;
      final list = jsonDecode(res.body)?['data'];
      if (list is! List || list.isEmpty) return null;
      final first = list.first;
      if (first is Map) {
        final attrs = first['attributes'];
        if (attrs is Map) {
          final poster = attrs['posterImage'];
          if (poster is Map) {
            final url = (poster['large'] ??
                    poster['original'] ??
                    poster['medium'] ??
                    '')
                .toString()
                .trim();
            if (url.startsWith('http')) return url;
          }
        }
      }
    } catch (_) {}
    return null;
  }
}
