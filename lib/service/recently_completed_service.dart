import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hive/hive.dart';
import '../model/ongoing_anime.dart';
import 'anilist_discovery_service.dart';
import 'anime_service.dart';

/// Aggregates current-year ex-ongoing series that recently finished airing by
/// combining live `(End)` transitions (`recently_completed_anime` Firestore),
/// YLnime `/api/v1/recently-completed`, and detail-verified AniList matches.
class RecentlyCompletedService {
  RecentlyCompletedService._();
  static final RecentlyCompletedService instance = RecentlyCompletedService._();

  static const String _cacheKey = 'recently_completed_anime_v2';
  static const int _ttlMs = 3 * 60 * 60 * 1000;

  final AnimeService _animeService = AnimeService();
  final AniListDiscoveryService _discoveryService = AniListDiscoveryService();

  static String normalizeSlug(String raw) =>
      raw.replaceAll(RegExp(r'/+$'), '').trim().toLowerCase();

  static int extractYear(String raw) {
    final m = RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(raw);
    return m != null ? int.tryParse(m.group(1)!) ?? 0 : 0;
  }

  Box? get _box => Hive.isBoxOpen('api_cache') ? Hive.box('api_cache') : null;

  @visibleForTesting
  static List<OngoingAnime> mergeSources({
    required List<OngoingAnime> firestoreItems,
    required List<OngoingAnime> apiItems,
    required List<OngoingAnime> anilistItems,
    List<OngoingAnime> catalogBackfill = const <OngoingAnime>[],
    Set<String> ongoingNormalizedSlugs = const <String>{},
    int? referenceYear,
  }) {
    final currentYear = referenceYear ?? DateTime.now().year;
    final minAcceptableYear = currentYear - 1;
    final seen = <String>{};
    final collected = <({OngoingAnime item, int year})>[];

    void addAll(List<OngoingAnime> source) {
      for (final item in source) {
        final norm = normalizeSlug(item.endpoint);
        if (norm.isEmpty ||
            item.title.trim().isEmpty ||
            ongoingNormalizedSlugs.contains(norm) ||
            !seen.add(norm)) {
          continue;
        }
        final yr = extractYear(item.updatedOn);
        if (yr > 0 && yr < minAcceptableYear) continue;
        collected.add((item: item, year: yr));
      }
    }

    addAll(firestoreItems);
    addAll(apiItems);
    addAll(anilistItems);
    if (collected.isEmpty && catalogBackfill.isNotEmpty) {
      addAll(catalogBackfill);
    }

    final currentYearOnly =
        collected.where((e) => e.year >= currentYear).toList();
    if (currentYearOnly.length >= 4) {
      return currentYearOnly.map((e) => e.item).toList();
    }
    return collected.map((e) => e.item).toList();
  }

  Future<List<OngoingAnime>> _loadFromFirestore() async {
    if (Firebase.apps.isEmpty) return const [];
    try {
      final snap = await FirebaseFirestore.instance
          .collection('recently_completed_anime')
          .orderBy('completedAtMs', descending: true)
          .limit(30)
          .get()
          .timeout(const Duration(seconds: 4));

      return snap.docs
          .map((d) {
            final m = d.data();
            final epCount = (m['episodeCount'] is num)
                ? (m['episodeCount'] as num).toInt()
                : 0;
            final lastTitle = (m['lastEpisodeTitle'] ?? '').toString().trim();
            final year = (m['year'] ?? '').toString().trim();
            final epLabel = epCount > 0
                ? 'Tamat · $epCount Eps'
                : (lastTitle.isNotEmpty ? lastTitle : 'Baru Tamat');
            return OngoingAnime(
              title: (m['title'] ?? '').toString().trim(),
              thumb: (m['thumb'] ?? '').toString().trim(),
              endpoint: (m['slug'] ?? '').toString().trim(),
              totalEpisode: epLabel,
              updatedOn: year.isNotEmpty ? 'Selesai $year' : 'Baru Tamat',
            );
          })
          .where((a) => a.endpoint.isNotEmpty && a.title.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  List<OngoingAnime>? _readHiveCache() {
    try {
      final raw = _box?.get(_cacheKey);
      if (raw is! Map) return null;
      final ts = raw['ts'] is int ? raw['ts'] as int : 0;
      if (DateTime.now().millisecondsSinceEpoch - ts > _ttlMs) return null;
      final items = raw['items'];
      if (items is! List) return null;
      final parsed = items
          .whereType<Map>()
          .map((e) => OngoingAnime.fromJson(Map<String, dynamic>.from(e)))
          .where((a) => a.endpoint.isNotEmpty && a.title.isNotEmpty)
          .toList();
      return parsed.isNotEmpty ? parsed : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeHiveCache(List<OngoingAnime> items) async {
    try {
      await _box?.put(_cacheKey, {
        'ts': DateTime.now().millisecondsSinceEpoch,
        'items': items
            .map((a) => {
                  'title': a.title,
                  'slug': a.endpoint,
                  'thumb': a.thumb,
                  'bannerImage': a.bannerImage,
                  'total_episode': a.totalEpisode,
                  'updated_on': a.updatedOn,
                })
            .toList(),
      });
    } catch (_) {}
  }

  /// Fetches current-year ex-ongoing recently completed series from cache or live sources.
  Future<List<OngoingAnime>> fetchRecentlyCompleted({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = _readHiveCache();
      if (cached != null) return cached;
    }

    final results = await Future.wait([
      _loadFromFirestore(),
      _animeService.fetchRecentlyCompletedAnime(forceRefresh: forceRefresh),
      _discoveryService
          .fetchRecentlyFinishedTvAnime()
          .catchError((_) => <DiscoveryAnimeCard>[]),
    ]);

    final firestoreItems = results[0] as List<OngoingAnime>;
    final apiItems = results[1] as List<OngoingAnime>;
    final anilistCards = results[2] as List<DiscoveryAnimeCard>;

    final anilistItems = anilistCards
        .where((c) => (c.ylnimeEndpoint ?? '').isNotEmpty)
        .map((c) {
          final eps = c.episodeCount != null && c.episodeCount! > 0
              ? 'Tamat · ${c.episodeCount} Eps'
              : 'Baru Tamat';
          return OngoingAnime(
            title: (c.ylnimeTitle ?? '').isNotEmpty ? c.ylnimeTitle! : c.title,
            thumb: c.imageUrl,
            bannerImage: c.bannerUrl,
            endpoint: c.ylnimeEndpoint!,
            totalEpisode: eps,
            updatedOn: c.endDateLabel.isNotEmpty
                ? 'Tamat ${c.endDateLabel}'
                : (c.seasonLabel.isNotEmpty ? c.seasonLabel : 'Baru Tamat'),
          );
        })
        .toList();

    final merged = mergeSources(
      firestoreItems: firestoreItems,
      apiItems: apiItems,
      anilistItems: anilistItems,
    );

    if (merged.isNotEmpty) {
      await _writeHiveCache(merged);
    }
    return merged;
  }

  @visibleForTesting
  Future<void> clearCacheForTesting() async {
    try {
      await _box?.delete(_cacheKey);
    } catch (_) {}
  }
}
