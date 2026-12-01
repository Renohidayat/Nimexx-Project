import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import '../model/ongoing_anime.dart';

/// Input descriptor for batched AniList / Kitsu banner artwork lookup.
class BannerLookupInput {
  final String key;
  final String title;
  final String cleanedTitle;
  final int? anilistId;

  const BannerLookupInput({
    required this.key,
    required this.title,
    required this.cleanedTitle,
    this.anilistId,
  });
}

/// Candidate image URLs extracted from AniList Media result.
class AniListArtworkMatch {
  final int id;
  final String bannerImage;
  final String coverExtraLarge;

  const AniListArtworkMatch({
    required this.id,
    this.bannerImage = '',
    this.coverExtraLarge = '',
  });
}

/// Resolves sharp HD widescreen landscape banner artwork for popular anime titles
/// using batched AniList GraphQL (`bannerImage`) and Kitsu (`coverImage`) fallback.
class BannerArtworkService {
  static const String _anilistEndpoint = 'https://graphql.anilist.co';
  static const String _kitsuEndpoint = 'https://kitsu.io/api/edge/anime';
  static const String _cachePrefix = 'banner_artwork_v1__';
  static const int _cacheTtlMs = 24 * 60 * 60 * 1000; // 24 hours

  static final Map<String, String> _memoryCache = <String, String>{};
  static final RegExp _noiseTagRegex = RegExp(
    r'\s*[\(\[]\s*(?:fix|hd|bd|reupload|remake|batch|uncensored|sub\s*indo|subtitle\s*indonesia|end|tamat)\s*[\)\]]',
    caseSensitive: false,
  );
  static final RegExp _trailingSubRegex = RegExp(
    r'\s*[-–|]?\s*(?:subtitle\s+indonesia|sub\s+indo)\b.*$',
    caseSensitive: false,
  );
  static final RegExp _anilistIdRegex = RegExp(
    r'anilist-(\d+)',
    caseSensitive: false,
  );

  final http.Client _client;

  BannerArtworkService({http.Client? client})
      : _client = client ?? http.Client();

  /// Strips YLnime upload tags like `(Fix)`, `(HD)`, `Sub Indo` so metadata
  /// APIs return accurate canonical anime matches.
  static String cleanAnimeSearchTitle(String title) {
    final original = title.trim();
    if (original.isEmpty) return '';
    var cleaned = original
        .replaceAll(_noiseTagRegex, ' ')
        .replaceAll(_trailingSubRegex, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isEmpty ? original : cleaned;
  }

  /// Extracts an embedded AniList ID from YLnime cover filenames such as
  /// `series-1581-anilist-918-xxxxx.png`.
  static int? extractAnilistIdFromThumb(String thumb) {
    if (thumb.isEmpty) return null;
    final match = _anilistIdRegex.firstMatch(thumb);
    if (match == null) return null;
    return int.tryParse(match.group(1) ?? '');
  }

  /// Returns true if [url] points to a public AniList/Kitsu CDN that serves
  /// crisp widescreen assets with CORS/mobile TLS support.
  static bool isHighResBannerCdn(String url) {
    final lower = url.toLowerCase();
    return lower.contains('anilist.co') ||
        lower.contains('kitsu.app') ||
        lower.contains('kitsu.io');
  }

  static String _normalizeForCompare(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static int _scoreTitleSimilarity(String queryNorm, Map<String, dynamic> media) {
    if (queryNorm.isEmpty) return 0;
    final titleObj = media['title'];
    if (titleObj is! Map) return 0;

    int best = 0;
    for (final field in const ['romaji', 'english', 'native']) {
      final raw = (titleObj[field] ?? '').toString().trim();
      final candNorm = _normalizeForCompare(raw);
      if (candNorm.isEmpty) continue;
      if (candNorm == queryNorm) {
        best = best < 100 ? 100 : best;
      } else if (candNorm.startsWith(queryNorm) || queryNorm.startsWith(candNorm)) {
        final diff = (candNorm.length - queryNorm.length).abs().clamp(0, 35);
        final score = 60 - diff;
        if (score > best) best = score;
      } else if (candNorm.contains(queryNorm) || queryNorm.contains(candNorm)) {
        final diff = (candNorm.length - queryNorm.length).abs().clamp(0, 25);
        final score = 40 - diff;
        if (score > best) best = score;
      }
    }
    return best;
  }

  /// Picks the closest AniList Media entry from candidate list, favoring
  /// exact title match first and `bannerImage` presence as tiebreaker.
  @visibleForTesting
  static AniListArtworkMatch? pickBestAniListMedia(
    List<dynamic> candidates,
    String cleanedTitle,
  ) {
    if (candidates.isEmpty) return null;
    final queryNorm = _normalizeForCompare(cleanedTitle);

    Map<String, dynamic>? bestMap;
    int bestScore = -1;

    for (final raw in candidates) {
      if (raw is! Map) continue;
      final media = Map<String, dynamic>.from(raw);
      final titleScore = _scoreTitleSimilarity(queryNorm, media);
      final hasBanner = (media['bannerImage'] ?? '').toString().trim().isNotEmpty;
      final totalScore = titleScore + (hasBanner ? 15 : 0);
      if (totalScore > bestScore) {
        bestScore = totalScore;
        bestMap = media;
      }
    }

    if (bestMap == null) return null;
    return _mediaToMatch(bestMap);
  }

  static AniListArtworkMatch _mediaToMatch(Map<String, dynamic> media) {
    final cover = media['coverImage'] is Map
        ? Map<String, dynamic>.from(media['coverImage'] as Map)
        : const <String, dynamic>{};
    final idRaw = media['id'];
    final id = idRaw is int ? idRaw : int.tryParse((idRaw ?? '').toString()) ?? 0;
    return AniListArtworkMatch(
      id: id,
      bannerImage: (media['bannerImage'] ?? '').toString().trim(),
      coverExtraLarge:
          (cover['extraLarge'] ?? cover['large'] ?? '').toString().trim(),
    );
  }

  /// Parses a batched AniList GraphQL response payload into keyed matches.
  @visibleForTesting
  static Map<String, AniListArtworkMatch> parseAniListBatchResponse(
    Map<String, dynamic> payload,
    List<BannerLookupInput> inputs,
  ) {
    final data = payload['data'];
    if (data is! Map) return const {};

    final result = <String, AniListArtworkMatch>{};
    for (int i = 0; i < inputs.length; i++) {
      final input = inputs[i];
      final node = data['m$i'];
      if (node is! Map) continue;
      final nodeMap = Map<String, dynamic>.from(node);

      if (input.anilistId != null && nodeMap.containsKey('id')) {
        result[input.key] = _mediaToMatch(nodeMap);
      } else if (nodeMap['media'] is List) {
        final picked = pickBestAniListMedia(
          nodeMap['media'] as List<dynamic>,
          input.cleanedTitle,
        );
        if (picked != null) {
          result[input.key] = picked;
        }
      }
    }
    return result;
  }

  static String _cacheKeyFor(OngoingAnime anime) {
    final slug = anime.endpoint.trim().toLowerCase();
    if (slug.isNotEmpty) return slug;
    return cleanAnimeSearchTitle(anime.title).toLowerCase();
  }

  static String? _readCachedUrl(String key) {
    final mem = _memoryCache[key];
    if (mem != null && mem.isNotEmpty) return mem;

    if (!Hive.isBoxOpen('api_cache')) return null;
    try {
      final box = Hive.box('api_cache');
      final raw = box.get('$_cachePrefix$key');
      if (raw is Map) {
        final ts = raw['timestamp'] as int? ?? 0;
        final url = (raw['url'] ?? '').toString().trim();
        if (url.isNotEmpty &&
            DateTime.now().millisecondsSinceEpoch - ts < _cacheTtlMs) {
          _memoryCache[key] = url;
          return url;
        }
      }
    } catch (_) {}
    return null;
  }

  static void _writeCachedUrl(String key, String url) {
    if (key.isEmpty || url.isEmpty) return;
    _memoryCache[key] = url;
    if (!Hive.isBoxOpen('api_cache')) return;
    try {
      final box = Hive.box('api_cache');
      box.put('$_cachePrefix$key', {
        'url': url,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (_) {}
  }

  /// Enriches [items] in order with high-resolution landscape banner URLs
  /// from AniList/Kitsu, never throwing on network failure.
  Future<List<OngoingAnime>> enrichPopularBanners(
    List<OngoingAnime> items, {
    int maxItems = 15,
  }) async {
    if (items.isEmpty) return items;

    final pendingInputs = <BannerLookupInput>[];
    final cachedUrls = <String, String>{};
    final limit = items.length < maxItems ? items.length : maxItems;

    for (int i = 0; i < limit; i++) {
      final item = items[i];
      if (item.bannerImage.trim().isNotEmpty) continue;
      final key = _cacheKeyFor(item);
      if (key.isEmpty) continue;

      final cached = _readCachedUrl(key);
      if (cached != null) {
        cachedUrls[key] = cached;
        continue;
      }

      if (pendingInputs.any((e) => e.key == key)) continue;
      final cleaned = cleanAnimeSearchTitle(item.title);
      if (cleaned.isEmpty) continue;

      pendingInputs.add(
        BannerLookupInput(
          key: key,
          title: item.title,
          cleanedTitle: cleaned,
          anilistId: extractAnilistIdFromThumb(item.thumb),
        ),
      );
    }

    if (pendingInputs.isNotEmpty) {
      final anilistMatches = await _fetchAniListBatch(pendingInputs);
      final kitsuTasks = <Future<void>>[];

      for (final input in pendingInputs) {
        final match = anilistMatches[input.key];
        if (match != null && match.bannerImage.isNotEmpty) {
          cachedUrls[input.key] = match.bannerImage;
          _writeCachedUrl(input.key, match.bannerImage);
          continue;
        }

        // Only hit Kitsu if AniList has no widescreen bannerImage.
        kitsuTasks.add(() async {
          final kitsuBanner = await _fetchKitsuCoverBanner(input.cleanedTitle);
          final resolved = (kitsuBanner != null && kitsuBanner.isNotEmpty)
              ? kitsuBanner
              : (match?.coverExtraLarge ?? '');
          if (resolved.isNotEmpty) {
            cachedUrls[input.key] = resolved;
            _writeCachedUrl(input.key, resolved);
          }
        }());
      }

      if (kitsuTasks.isNotEmpty) {
        await Future.wait(kitsuTasks).timeout(
          const Duration(seconds: 4),
          onTimeout: () => const [],
        );
      }
    }

    if (cachedUrls.isEmpty) return items;

    return items.map((item) {
      if (item.bannerImage.trim().isNotEmpty) return item;
      final resolved = cachedUrls[_cacheKeyFor(item)];
      if (resolved == null || resolved.isEmpty) return item;
      return item.copyWith(bannerImage: resolved);
    }).toList();
  }

  Future<Map<String, AniListArtworkMatch>> _fetchAniListBatch(
    List<BannerLookupInput> inputs,
  ) async {
    try {
      final variableDefs = <String>[];
      final variables = <String, dynamic>{};
      final fields = <String>[];

      for (int i = 0; i < inputs.length; i++) {
        final input = inputs[i];
        if (input.anilistId != null) {
          fields.add(
            'm$i: Media(id: ${input.anilistId}, type: ANIME) { id title { romaji english native } bannerImage coverImage { extraLarge large } }',
          );
        } else {
          final varName = 'q$i';
          variableDefs.add('\$$varName: String');
          variables[varName] = input.cleanedTitle;
          fields.add(
            'm$i: Page(page: 1, perPage: 4) { media(search: \$$varName, type: ANIME) { id title { romaji english native } bannerImage coverImage { extraLarge large } } }',
          );
        }
      }

      final varHeader =
          variableDefs.isEmpty ? '' : '(${variableDefs.join(', ')})';
      final query = 'query $varHeader { ${fields.join('\n')} }';

      final response = await _client
          .post(
            Uri.parse(_anilistEndpoint),
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'query': query,
              'variables': variables,
            }),
          )
          .timeout(const Duration(seconds: 4));

      if (response.statusCode != 200) return const {};
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return const {};
      return parseAniListBatchResponse(decoded, inputs);
    } catch (e) {
      debugPrint('BannerArtworkService AniList error: $e');
      return const {};
    }
  }

  Future<String?> _fetchKitsuCoverBanner(String cleanedTitle) async {
    try {
      final uri = Uri.parse(_kitsuEndpoint).replace(
        queryParameters: {
          'filter[text]': cleanedTitle,
          'page[limit]': '2',
        },
      );
      final response = await _client
          .get(uri, headers: const {'Accept': 'application/vnd.api+json'})
          .timeout(const Duration(seconds: 3));
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      final list = decoded['data'];
      if (list is! List) return null;

      for (final entry in list) {
        if (entry is! Map) continue;
        final attrs = entry['attributes'];
        if (attrs is! Map) continue;
        final cover = attrs['coverImage'];
        if (cover is! Map) continue;
        final banner =
            (cover['original'] ?? cover['large'] ?? '').toString().trim();
        if (banner.isNotEmpty) return banner;
      }
    } catch (_) {}
    return null;
  }
}
