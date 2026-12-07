import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import '../model/episode_detail.dart';
import 'anilist_discovery_service.dart';
import 'mp4_intro_detector.dart';

enum SkipSegmentType { intro, outro, recap }

/// Represents a detected skip interval (opening intro, ending outro, or recap).
class SkipSegment {
  final SkipSegmentType type;
  final Duration start;
  final Duration end;
  final double episodeLengthSec;
  final String skipTypeRaw;

  const SkipSegment({
    required this.type,
    required this.start,
    required this.end,
    this.episodeLengthSec = 0,
    this.skipTypeRaw = '',
  });

  Duration get length => end > start ? end - start : Duration.zero;

  /// True while playback [position] is inside this segment and has not yet
  /// practically reached its end.
  bool isActiveAt(Duration position) {
    final safeStart = start > const Duration(seconds: 1)
        ? start - const Duration(seconds: 1)
        : Duration.zero;
    final safeEnd = end > const Duration(seconds: 2)
        ? end - const Duration(seconds: 2)
        : end;
    return position >= safeStart && position < safeEnd;
  }

  Map<String, dynamic> toMap() => {
        'type': type.name,
        'startMs': start.inMilliseconds,
        'endMs': end.inMilliseconds,
        'episodeLengthSec': episodeLengthSec,
        'skipTypeRaw': skipTypeRaw,
      };

  factory SkipSegment.fromMap(Map<dynamic, dynamic> map) {
    final typeName = (map['type'] ?? 'intro').toString();
    final type = SkipSegmentType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => SkipSegmentType.intro,
    );
    return SkipSegment(
      type: type,
      start: Duration(milliseconds: _asInt(map['startMs'])),
      end: Duration(milliseconds: _asInt(map['endMs'])),
      episodeLengthSec: _asDouble(map['episodeLengthSec']),
      skipTypeRaw: (map['skipTypeRaw'] ?? '').toString(),
    );
  }

  static int _asInt(dynamic v) =>
      v is int ? v : int.tryParse((v ?? 0).toString()) ?? 0;

  static double _asDouble(dynamic v) =>
      v is num ? v.toDouble() : double.tryParse((v ?? 0).toString()) ?? 0.0;
}

/// Resolved skip metadata for an anime episode.
class EpisodeSkipTimes {
  final int? malId;
  final int? episodeNumber;
  final SkipSegment? intro;
  final SkipSegment? outro;
  final SkipSegment? recap;
  final int? learnedIntroDurationSec;

  const EpisodeSkipTimes({
    this.malId,
    this.episodeNumber,
    this.intro,
    this.outro,
    this.recap,
    this.learnedIntroDurationSec,
  });

  bool get hasExactIntro => intro != null && intro!.length >= const Duration(seconds: 5);
  bool get hasExactOutro => outro != null && outro!.length >= const Duration(seconds: 5);

  Map<String, dynamic> toMap() => {
        'malId': malId,
        'episodeNumber': episodeNumber,
        if (intro != null) 'intro': intro!.toMap(),
        if (outro != null) 'outro': outro!.toMap(),
        if (recap != null) 'recap': recap!.toMap(),
        if (learnedIntroDurationSec != null)
          'learnedIntroDurationSec': learnedIntroDurationSec,
      };

  factory EpisodeSkipTimes.fromMap(Map<dynamic, dynamic> map) {
    return EpisodeSkipTimes(
      malId: map['malId'] is int
          ? map['malId'] as int
          : int.tryParse((map['malId'] ?? '').toString()),
      episodeNumber: map['episodeNumber'] is int
          ? map['episodeNumber'] as int
          : int.tryParse((map['episodeNumber'] ?? '').toString()),
      intro: map['intro'] is Map ? SkipSegment.fromMap(map['intro'] as Map) : null,
      outro: map['outro'] is Map ? SkipSegment.fromMap(map['outro'] as Map) : null,
      recap: map['recap'] is Map ? SkipSegment.fromMap(map['recap'] as Map) : null,
      learnedIntroDurationSec: map['learnedIntroDurationSec'] is int
          ? map['learnedIntroDurationSec'] as int
          : int.tryParse((map['learnedIntroDurationSec'] ?? '').toString()),
    );
  }
}

/// Automatically detects exact anime Opening (Intro) and Ending (Outro)
/// timestamps per anime & episode by resolving the series' MyAnimeList ID
/// (via AniList GraphQL with Jikan fallback) and querying AniSkip v2, with
/// Hive caching and adjacent-episode OP duration learning fallback.
class IntroSkipService {
  IntroSkipService({http.Client? client}) : _client = client ?? http.Client();

  static final IntroSkipService instance = IntroSkipService();

  static const String _anilistUrl = 'https://graphql.anilist.co';
  static const String _jikanUrl = 'https://api.jikan.moe/v4/anime';
  static const String _aniSkipBase = 'https://api.aniskip.com/v2/skip-times';
  static const String _animeSkipUrl = 'https://api.anime-skip.com/graphql';
  static const int _malCacheTtlMs = 30 * 24 * 60 * 60 * 1000;
  static const int _skipCacheTtlMs = 7 * 24 * 60 * 60 * 1000;
  static const int _missRetryTtlMs = 6 * 60 * 60 * 1000;

  final http.Client _client;
  final Map<String, Future<EpisodeSkipTimes>> _inflight = {};

  Box? get _box => Hive.isBoxOpen('api_cache') ? Hive.box('api_cache') : null;

  /// Extracts numeric episode number from YLnime episode titles/labels/IDs while
  /// ignoring video resolution tags (`720p`) and season qualifiers (`Season 2`).
  @visibleForTesting
  static int? extractEpisodeNumber({
    required String episodeTitle,
    String episodeLabel = '',
    String episodeId = '',
  }) {
    String cleanNoise(String raw) {
      var s = raw.toLowerCase();
      s = s.replaceAll(RegExp(r'\b(360p|480p|720p|1080p|2160p|4k)\b'), ' ');
      s = s.replaceAll(RegExp(r'\b\d+(?:st|nd|rd|th)\s+season\b'), ' ');
      s = s.replaceAll(RegExp(r'\b(?:season|part|cour)\s*\d+\b'), ' ');
      return s;
    }

    final candidates = [episodeLabel, episodeTitle, episodeId];
    for (final raw in candidates) {
      final s = cleanNoise(raw).trim();
      if (s.isEmpty) continue;

      // 1. Explicit "Episode 12", "Ep. 12", "Eps 12", "E12"
      final explicit = RegExp(
        r'\b(?:episode|eps?|e)\s*[:.#\-_]?\s*0*(\d{1,4})\b',
      ).firstMatch(s);
      if (explicit != null) {
        final n = int.tryParse(explicit.group(1) ?? '');
        if (n != null && n > 0 && n <= 3000) return n;
      }

      // 2. Numeric label or episodeId (e.g. "12", "12 End", "12 (Final)")
      if (!identical(raw, episodeTitle)) {
        final directNum = RegExp(r'^0*(\d{1,4})(?:\b|$)').firstMatch(s);
        if (directNum != null) {
          final n = int.tryParse(directNum.group(1) ?? '');
          if (n != null && n > 0 && n <= 3000) return n;
        }
      }
    }

    // 3. Trailing " - 12" or " 12 End" on title
    final cleanedTitle = cleanNoise(episodeTitle)
        .replaceAll(RegExp(r'\b(?:sub\s*indo|end|tamat|final|ova|ona)\b'), ' ')
        .trim();
    final trailing = RegExp(r'(?:-|–|\s)0*(\d{1,4})\s*$').firstMatch(cleanedTitle);
    if (trailing != null) {
      final n = int.tryParse(trailing.group(1) ?? '');
      // Guard against years like 2024/2025/2026 accidentally appearing at the end
      if (n != null && n > 0 && (n < 1980 || n > 2100)) return n;
    }

    return null;
  }

  /// Resolves skip metadata for a given anime episode across:
  /// 1. AniSkip v2 (MAL ID + episode number),
  /// 2. Anime-Skip GraphQL (AniList ID / title fallback), and
  /// 3. Cross-episode MP4 `moov` visual bitrate fingerprinting via [Mp4IntroDetector].
  ///
  /// Emits partial fast cloud results via [onProgress] before slow MP4 probing completes.
  Future<EpisodeSkipTimes> getSkipTimes({
    required String animeTitle,
    String seriesSlug = '',
    required String episodeTitle,
    String episodeLabel = '',
    String episodeId = '',
    EpisodeDetail? episodeDetail,
    void Function(EpisodeSkipTimes result)? onProgress,
  }) {
    final epNum = extractEpisodeNumber(
      episodeTitle: episodeTitle,
      episodeLabel: episodeLabel,
      episodeId: episodeId,
    );
    final key =
        '${seriesSlug.trim().toLowerCase()}|${animeTitle.trim().toLowerCase()}|${epNum ?? episodeId}|${episodeDetail?.id ?? ''}';
    return _inflight.putIfAbsent(key, () async {
      try {
        return await _resolveInternal(
          animeTitle: animeTitle,
          seriesSlug: seriesSlug,
          episodeNumber: epNum,
          episodeId: episodeId,
          episodeDetail: episodeDetail,
          onProgress: onProgress,
        );
      } catch (_) {
        return EpisodeSkipTimes(episodeNumber: epNum);
      } finally {
        _inflight.remove(key);
      }
    });
  }

  Future<EpisodeSkipTimes> _resolveInternal({
    required String animeTitle,
    required String seriesSlug,
    required int? episodeNumber,
    required String episodeId,
    EpisodeDetail? episodeDetail,
    void Function(EpisodeSkipTimes result)? onProgress,
  }) async {
    if (animeTitle.trim().isEmpty && seriesSlug.trim().isEmpty) {
      return EpisodeSkipTimes(episodeNumber: episodeNumber);
    }

    final titleToSearch = animeTitle.trim().isNotEmpty
        ? animeTitle.trim()
        : seriesSlug.replaceAll('-', ' ').trim();

    final ids = await resolveSeriesIds(
      animeTitle: titleToSearch,
      seriesSlug: seriesSlug,
    );
    final malId = ids.malId;
    final anilistId = ids.anilistId;

    var current = EpisodeSkipTimes(malId: malId, episodeNumber: episodeNumber);
    final String? cloudCacheKey = (malId != null && malId > 0 && episodeNumber != null && episodeNumber > 0)
        ? 'intro_skip_v3_${malId}_ep_$episodeNumber'
        : null;

    if (cloudCacheKey != null) {
      final cached = _readCachedMap(cloudCacheKey);
      if (cached != null) {
        current = EpisodeSkipTimes.fromMap(cached);
      } else {
        // Layer 1: AniSkip v2
        var parsed = await _queryAniSkip(malId!, episodeNumber!);

        // Layer 2: Anime-Skip GraphQL if AniSkip lacks intro or outro
        if (!parsed.hasExactIntro || !parsed.hasExactOutro) {
          final asRes = await _queryAnimeSkipGraphql(
            anilistId: anilistId,
            animeTitle: titleToSearch,
            episodeNumber: episodeNumber,
            malId: malId,
          );
          if (asRes != null) {
            parsed = EpisodeSkipTimes(
              malId: malId,
              episodeNumber: episodeNumber,
              intro: parsed.hasExactIntro ? parsed.intro : asRes.intro,
              outro: parsed.hasExactOutro ? parsed.outro : asRes.outro,
              recap: parsed.recap ?? asRes.recap,
            );
          }
        }

        // Learn typical series OP length from sibling AniSkip episode if needed
        int? learnedLen = parsed.intro?.length.inSeconds;
        if (!parsed.hasExactIntro && episodeNumber > 1) {
          for (final probeEp in [episodeNumber - 1, if (episodeNumber > 2) 1]) {
            final probe = await _queryAniSkip(malId, probeEp);
            if (probe.hasExactIntro) {
              final secs = probe.intro!.length.inSeconds;
              if (secs >= 45 && secs <= 135) {
                learnedLen = secs;
                break;
              }
            }
          }
          parsed = EpisodeSkipTimes(
            malId: parsed.malId,
            episodeNumber: parsed.episodeNumber,
            intro: parsed.intro,
            outro: parsed.outro,
            recap: parsed.recap,
            learnedIntroDurationSec: learnedLen,
          );
        }

        final ttl = parsed.hasExactIntro ? _skipCacheTtlMs : _missRetryTtlMs;
        await _writeCachedMap(cloudCacheKey, parsed.toMap(), ttlMs: ttl);
        current = parsed;
      }
    }

    onProgress?.call(current);

    // Layer 3: Cross-episode MP4 `moov` signature matching whenever cloud DBs
    // lack exact OP or ED timestamps (e.g. brand-new episodes or missing shows).
    if ((!current.hasExactIntro || !current.hasExactOutro) &&
        episodeDetail != null) {
      final fp = await Mp4IntroDetector.instance.detectAgainstSibling(
        episode: episodeDetail,
        seriesSlug: seriesSlug,
        episodeId: episodeId,
      );
      if (fp.intro != null || fp.outro != null) {
        final alignedIntro = (current.hasExactIntro && fp.intro != null)
            ? (_segmentsRoughlyAlign(current.intro!, fp.intro!)
                ? current.intro
                : fp.intro)
            : (current.hasExactIntro ? current.intro : fp.intro);
        final alignedOutro = (current.hasExactOutro && fp.outro != null)
            ? (_segmentsRoughlyAlign(current.outro!, fp.outro!)
                ? current.outro
                : fp.outro)
            : (current.hasExactOutro ? current.outro : fp.outro);
        current = EpisodeSkipTimes(
          malId: current.malId,
          episodeNumber: current.episodeNumber,
          intro: alignedIntro,
          outro: alignedOutro,
          recap: current.recap,
          learnedIntroDurationSec:
              current.learnedIntroDurationSec ?? fp.intro?.length.inSeconds,
        );
        onProgress?.call(current);
      }
    }

    return current;
  }

  static bool _segmentsRoughlyAlign(SkipSegment a, SkipSegment b) {
    final overlapStart = a.start > b.start ? a.start : b.start;
    final overlapEnd = a.end < b.end ? a.end : b.end;
    if (overlapEnd <= overlapStart) return false;
    return (overlapEnd - overlapStart).inSeconds >= 25;
  }

  Future<int?> resolveMalId({
    required String animeTitle,
    String seriesSlug = '',
  }) async {
    final ids = await resolveSeriesIds(
      animeTitle: animeTitle,
      seriesSlug: seriesSlug,
    );
    return ids.malId;
  }

  Future<({int? malId, int? anilistId})> resolveSeriesIds({
    required String animeTitle,
    String seriesSlug = '',
  }) async {
    final normKey = AniListDiscoveryService.normalizeTitleForMatch(
      seriesSlug.isNotEmpty ? seriesSlug : animeTitle,
    ).replaceAll(' ', '_');
    final seasonNum = AniListDiscoveryService.extractSeasonNumber(animeTitle);
    final cacheKey = 'intro_ids_v3_${normKey}_s$seasonNum';

    final cached = _readCachedMap(cacheKey);
    if (cached != null) {
      final mal = cached['malId'] is int ? cached['malId'] as int : null;
      final al = cached['anilistId'] is int ? cached['anilistId'] as int : null;
      return (
        malId: (mal != null && mal > 0) ? mal : null,
        anilistId: (al != null && al > 0) ? al : null,
      );
    }

    final fromAniList = await _lookupIdsViaAniList(animeTitle);
    if (fromAniList.malId != null && fromAniList.malId! > 0) {
      await _writeCachedMap(
        cacheKey,
        {
          'malId': fromAniList.malId,
          if (fromAniList.anilistId != null) 'anilistId': fromAniList.anilistId,
        },
        ttlMs: _malCacheTtlMs,
      );
      return fromAniList;
    }

    final malFromJikan = await _lookupMalIdViaJikan(animeTitle);
    if (malFromJikan != null && malFromJikan > 0) {
      await _writeCachedMap(
        cacheKey,
        {'malId': malFromJikan, if (fromAniList.anilistId != null) 'anilistId': fromAniList.anilistId},
        ttlMs: _malCacheTtlMs,
      );
      return (malId: malFromJikan, anilistId: fromAniList.anilistId);
    }

    await _writeCachedMap(
      cacheKey,
      {
        'malId': 0,
        if (fromAniList.anilistId != null) 'anilistId': fromAniList.anilistId,
      },
      ttlMs: _missRetryTtlMs,
    );
    return (malId: null, anilistId: fromAniList.anilistId);
  }

  Future<({int? malId, int? anilistId})> _lookupIdsViaAniList(
    String rawTitle,
  ) async {
    final queries = AniListDiscoveryService.buildSearchQueries(rawTitle);
    final targetSeason = AniListDiscoveryService.extractSeasonNumber(rawTitle);
    const gql = r'''
query ($search: String) {
  Page(page: 1, perPage: 12) {
    media(search: $search, type: ANIME, sort: POPULARITY_DESC) {
      id
      idMal
      format
      title { romaji english native }
      synonyms
    }
  }
}
''';

    for (final q in queries.take(2)) {
      try {
        final res = await _client
            .post(
              Uri.parse(_anilistUrl),
              headers: const {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
              body: jsonEncode({
                'query': gql,
                'variables': {'search': q},
              }),
            )
            .timeout(const Duration(seconds: 6));
        if (res.statusCode != 200) continue;

        final decoded = jsonDecode(res.body);
        final mediaList = decoded?['data']?['Page']?['media'];
        if (mediaList is! List || mediaList.isEmpty) continue;

        final candidates = mediaList
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
        final pickedMal = pickBestMalCandidate(
          rawTitle: rawTitle,
          targetSeason: targetSeason,
          candidates: candidates,
        );
        if (pickedMal != null && pickedMal > 0) {
          int? pickedAl;
          for (final c in candidates) {
            if (c['idMal'] == pickedMal && c['id'] is int) {
              pickedAl = c['id'] as int;
              break;
            }
          }
          return (malId: pickedMal, anilistId: pickedAl);
        }
      } catch (_) {}
    }
    return (malId: null, anilistId: null);
  }

  /// Scores AniList or Jikan candidate entries against [rawTitle] and [targetSeason].
  @visibleForTesting
  static int? pickBestMalCandidate({
    required String rawTitle,
    required int targetSeason,
    required List<Map<String, dynamic>> candidates,
  }) {
    int? bestMal;
    double bestScore = 0.0;

    for (final m in candidates) {
      final rawMal = m['idMal'] ?? m['mal_id'];
      final malId = rawMal is int ? rawMal : int.tryParse((rawMal ?? '').toString());
      if (malId == null || malId <= 0) continue;

      final titles = <String>[];
      final tObj = m['title'];
      if (tObj is Map) {
        for (final k in const ['romaji', 'english', 'native']) {
          final v = (tObj[k] ?? '').toString().trim();
          if (v.isNotEmpty) titles.add(v);
        }
      } else if (tObj is String && tObj.trim().isNotEmpty) {
        titles.add(tObj.trim());
      }
      final titleEn = (m['title_english'] ?? '').toString().trim();
      if (titleEn.isNotEmpty) titles.add(titleEn);
      if (m['synonyms'] is List) {
        for (final s in (m['synonyms'] as List).take(5)) {
          final v = s.toString().trim();
          if (v.isNotEmpty) titles.add(v);
        }
      }

      double localBest = 0.0;
      for (final candTitle in titles) {
        var score = AniListDiscoveryService.titleSimilarity(rawTitle, candTitle);
        if (score < 0.45) continue;
        final candSeason = AniListDiscoveryService.extractSeasonNumber(candTitle);
        if (targetSeason > 1) {
          score += (candSeason == targetSeason) ? 0.14 : -0.45;
        } else if (candSeason > 1) {
          score -= 0.40;
        }
        final format = (m['format'] ?? m['type'] ?? '').toString().toUpperCase();
        if (format == 'TV' || format == 'ONA' || format == 'TV_SHORT') {
          score += 0.04;
        } else if (format == 'MUSIC' || format == 'PV') {
          score -= 0.25;
        }
        if (score > localBest) localBest = score;
      }

      if (localBest > bestScore) {
        bestScore = localBest;
        bestMal = malId;
      }
    }

    return bestScore >= 0.62 ? bestMal : null;
  }

  Future<int?> _lookupMalIdViaJikan(String rawTitle) async {
    final queries = AniListDiscoveryService.buildSearchQueries(rawTitle);
    if (queries.isEmpty) return null;
    final targetSeason = AniListDiscoveryService.extractSeasonNumber(rawTitle);

    try {
      final uri = Uri.parse(_jikanUrl).replace(queryParameters: {
        'q': queries.first,
        'limit': '6',
      });
      final res = await _client.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      final data = decoded?['data'];
      if (data is! List || data.isEmpty) return null;

      return pickBestMalCandidate(
        rawTitle: rawTitle,
        targetSeason: targetSeason,
        candidates: data
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<EpisodeSkipTimes> _queryAniSkip(int malId, int episodeNumber) async {
    try {
      final uri = Uri.parse(
        '$_aniSkipBase/$malId/$episodeNumber'
        '?types=op&types=mixed-op&types=ed&types=mixed-ed&types=recap&episodeLength=0',
      );
      final res = await _client
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) {
        return EpisodeSkipTimes(malId: malId, episodeNumber: episodeNumber);
      }
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) {
        return EpisodeSkipTimes(malId: malId, episodeNumber: episodeNumber);
      }
      return parseAniSkipResponse(
        Map<String, dynamic>.from(decoded),
        malId: malId,
        episodeNumber: episodeNumber,
      );
    } catch (_) {
      return EpisodeSkipTimes(malId: malId, episodeNumber: episodeNumber);
    }
  }

  /// Parses an AniSkip v2 `/skip-times` JSON payload into normalized intro/outro/recap segments.
  @visibleForTesting
  static EpisodeSkipTimes parseAniSkipResponse(
    Map<String, dynamic> decoded, {
    required int malId,
    required int episodeNumber,
  }) {
    if (decoded['found'] != true || decoded['results'] is! List) {
      return EpisodeSkipTimes(malId: malId, episodeNumber: episodeNumber);
    }

    SkipSegment? op;
    SkipSegment? mixedOp;
    SkipSegment? ed;
    SkipSegment? mixedEd;
    SkipSegment? recap;

    for (final raw in decoded['results'] as List) {
      if (raw is! Map) continue;
      final skipType = (raw['skipType'] ?? '').toString().toLowerCase().trim();
      final interval = raw['interval'];
      if (interval is! Map) continue;

      final startSec = _toDouble(interval['startTime']);
      final endSec = _toDouble(interval['endTime']);
      final epLenSec = _toDouble(raw['episodeLength']);
      if (startSec < 0 || endSec - startSec < 5.0) continue;

      SkipSegment buildSeg(SkipSegmentType type) => SkipSegment(
            type: type,
            start: Duration(milliseconds: (startSec * 1000).round()),
            end: Duration(milliseconds: (endSec * 1000).round()),
            episodeLengthSec: epLenSec,
            skipTypeRaw: skipType,
          );

      switch (skipType) {
        case 'op':
          op ??= buildSeg(SkipSegmentType.intro);
          break;
        case 'mixed-op':
          mixedOp ??= buildSeg(SkipSegmentType.intro);
          break;
        case 'ed':
          ed ??= buildSeg(SkipSegmentType.outro);
          break;
        case 'mixed-ed':
          mixedEd ??= buildSeg(SkipSegmentType.outro);
          break;
        case 'recap':
          recap ??= buildSeg(SkipSegmentType.recap);
          break;
      }
    }

    return EpisodeSkipTimes(
      malId: malId,
      episodeNumber: episodeNumber,
      intro: op ?? mixedOp,
      outro: ed ?? mixedEd,
      recap: recap,
    );
  }

  Future<EpisodeSkipTimes?> _queryAnimeSkipGraphql({
    int? anilistId,
    required String animeTitle,
    required int episodeNumber,
    int? malId,
  }) async {
    try {
      String? showId;
      if (anilistId != null && anilistId > 0) {
        final showRes = await _client
            .post(
              Uri.parse(_animeSkipUrl),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'query':
                    'query (\$id: String!) { findShowsByExternalId(service: ANILIST, serviceId: \$id) { id name } }',
                'variables': {'id': '$anilistId'},
              }),
            )
            .timeout(const Duration(seconds: 5));
        if (showRes.statusCode == 200) {
          final shows = jsonDecode(showRes.body)?['data']?['findShowsByExternalId'];
          if (shows is List && shows.isNotEmpty && shows.first is Map) {
            showId = (shows.first['id'] ?? '').toString();
          }
        }
      }

      if (showId == null || showId.isEmpty) {
        final cleanQ = AniListDiscoveryService.buildSearchQueries(animeTitle);
        if (cleanQ.isEmpty) return null;
        final searchRes = await _client
            .post(
              Uri.parse(_animeSkipUrl),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'query':
                    'query (\$q: String!) { searchShows(search: \$q) { id name } }',
                'variables': {'q': cleanQ.first},
              }),
            )
            .timeout(const Duration(seconds: 5));
        if (searchRes.statusCode == 200) {
          final shows = jsonDecode(searchRes.body)?['data']?['searchShows'];
          if (shows is List) {
            showId = pickBestAnimeSkipShowId(
              animeTitle,
              shows
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList(),
            );
          }
        }
      }

      if (showId == null || showId.isEmpty) return null;

      final epRes = await _client
          .post(
            Uri.parse(_animeSkipUrl),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'query':
                  'query (\$id: ID!) { findEpisodesByShowId(showId: \$id) { number absoluteNumber timestamps { at type { name } } } }',
              'variables': {'id': showId},
            }),
          )
          .timeout(const Duration(seconds: 6));
      if (epRes.statusCode != 200) return null;

      final episodes = jsonDecode(epRes.body)?['data']?['findEpisodesByShowId'];
      if (episodes is! List) return null;

      for (final rawEp in episodes.whereType<Map>()) {
        final numVal = int.tryParse((rawEp['number'] ?? '').toString());
        final absVal = int.tryParse((rawEp['absoluteNumber'] ?? '').toString());
        if (numVal == episodeNumber || absVal == episodeNumber) {
          final ts = rawEp['timestamps'];
          if (ts is List && ts.isNotEmpty) {
            final parsed = parseAnimeSkipTimestamps(
              ts.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList(),
              malId: malId,
              episodeNumber: episodeNumber,
            );
            if (parsed.hasExactIntro || parsed.hasExactOutro) {
              return parsed;
            }
          }
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Selects the matching `anime-skip.com` show ID while strictly enforcing season
  /// equality so Season 2+ never inherits Season 1 OP/ED timestamps.
  @visibleForTesting
  static String? pickBestAnimeSkipShowId(
    String animeTitle,
    List<Map<String, dynamic>> shows,
  ) {
    String? bestId;
    double bestSim = 0.0;
    final targetSeason = AniListDiscoveryService.extractSeasonNumber(animeTitle);
    for (final s in shows) {
      final id = (s['id'] ?? '').toString().trim();
      final name = (s['name'] ?? '').toString().trim();
      if (id.isEmpty || name.isEmpty) continue;
      final candSeason = AniListDiscoveryService.extractSeasonNumber(name);
      if (candSeason != targetSeason) continue;
      final sim = AniListDiscoveryService.titleSimilarity(animeTitle, name);
      if (sim > bestSim && sim >= 0.72) {
        bestSim = sim;
        bestId = id;
      }
    }
    return bestId;
  }

  /// Parses an ordered `anime-skip.com` timestamp event list into Intro/Outro segments.
  @visibleForTesting
  static EpisodeSkipTimes parseAnimeSkipTimestamps(
    List<Map<String, dynamic>> rawTimestamps, {
    int? malId,
    int? episodeNumber,
  }) {
    final sorted = List<Map<String, dynamic>>.from(rawTimestamps)
      ..sort((a, b) => _toDouble(a['at']).compareTo(_toDouble(b['at'])));

    SkipSegment? intro;
    SkipSegment? outro;

    for (int i = 0; i < sorted.length; i++) {
      final curr = sorted[i];
      final atSec = _toDouble(curr['at']);
      if (atSec < 0) continue;
      final typeName = ((curr['type'] is Map ? curr['type']['name'] : '') ?? '')
          .toString()
          .toLowerCase()
          .trim();

      final double nextAt = (i + 1 < sorted.length)
          ? _toDouble(sorted[i + 1]['at'])
          : -1.0;

      if ((typeName == 'intro' || typeName == 'new intro') && intro == null) {
        final endSec = (nextAt > atSec + 5.0) ? nextAt : atSec + 90.0;
        intro = SkipSegment(
          type: SkipSegmentType.intro,
          start: Duration(milliseconds: (atSec * 1000).round()),
          end: Duration(milliseconds: (endSec * 1000).round()),
          skipTypeRaw: typeName,
        );
      } else if ((typeName == 'credits' || typeName == 'new credits') &&
          outro == null) {
        final endSec = (nextAt > atSec + 5.0) ? nextAt : atSec + 90.0;
        outro = SkipSegment(
          type: SkipSegmentType.outro,
          start: Duration(milliseconds: (atSec * 1000).round()),
          end: Duration(milliseconds: (endSec * 1000).round()),
          skipTypeRaw: typeName,
        );
      }
    }

    return EpisodeSkipTimes(
      malId: malId,
      episodeNumber: episodeNumber,
      intro: intro,
      outro: outro,
    );
  }

  static double _toDouble(dynamic v) =>
      v is num ? v.toDouble() : double.tryParse((v ?? '').toString()) ?? -1.0;

  Map<dynamic, dynamic>? _readCachedMap(String key) {
    final raw = _box?.get(key);
    if (raw is! Map) return null;
    final exp = raw['exp'];
    final data = raw['data'];
    if (exp is int &&
        exp > DateTime.now().millisecondsSinceEpoch &&
        data is Map) {
      return data;
    }
    return null;
  }

  Future<void> _writeCachedMap(
    String key,
    Map<String, dynamic> data, {
    required int ttlMs,
  }) async {
    await _box?.put(key, {
      'exp': DateTime.now().millisecondsSinceEpoch + ttlMs,
      'data': data,
    });
  }
}
