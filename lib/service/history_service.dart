import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'artwork_recovery_service.dart';

class PlaybackProgress {
  final int positionMs;
  final int durationMs;
  final String quality;
  final int updatedAtMs;

  const PlaybackProgress({
    required this.positionMs,
    required this.durationMs,
    this.quality = '',
    this.updatedAtMs = 0,
  });

  bool get isResumable =>
      positionMs >= 5000 && (durationMs <= 0 || positionMs < durationMs - 20000);
}

class HistoryService {
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;
  FirebaseAuth get _auth => FirebaseAuth.instance;

  User? get _safeCurrentUser {
    try {
      if (Firebase.apps.isEmpty) return null;
      return _auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  static const String _prefQualityKey = 'pref_stream_quality';
  static String _safeDocId(String raw) => raw.replaceAll('/', '__');
  static String _progressBoxKey(String episodeId) =>
      'playback_progress__${_safeDocId(episodeId)}';
  static String _localHistoryBoxKey(String uid) =>
      'watch_history_local_v1_$uid';

  static DateTime? _extractTimestamp(Map<String, dynamic> data) =>
      _parseDateTime(
        data['watchedAt'] ??
            data['watchedAtMs'] ??
            data['timestamp'] ??
            data['createdAt'],
      );

  /// Reads locally cached watch history entries (newest first).
  List<Map<String, dynamic>> getLocalWatchHistory(String uid) {
    if (uid.trim().isEmpty) return const [];
    try {
      if (!Hive.isBoxOpen('api_cache')) return const [];
      final raw = Hive.box('api_cache').get(_localHistoryBoxKey(uid));
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Stores a single watch record in local Hive cache (for instant display/offline fallback).
  Future<void> saveLocalWatchHistoryEntry({
    required String uid,
    required String episodeId,
    required String episodeTitle,
    required String animeTitle,
    required String thumbUrl,
    required String animeEndpoint,
    bool isWatched = true,
    List<String> genres = const [],
    String animeType = '',
    int? lastPositionMs,
    int? durationMs,
    int? watchedAtMs,
  }) async {
    if (uid.trim().isEmpty || episodeId.trim().isEmpty) return;
    try {
      if (!Hive.isBoxOpen('api_cache')) return;
      final existing = getLocalWatchHistory(uid).toList();
      final docKey = _safeDocId(episodeId);
      Map<String, dynamic>? prev;
      existing.removeWhere((item) {
        final itemEp = (item['episodeId'] ?? '').toString();
        final match = itemEp == episodeId || _safeDocId(itemEp) == docKey;
        if (match) prev ??= item;
        return match;
      });
      final nowMs = watchedAtMs ?? DateTime.now().millisecondsSinceEpoch;
      final cleanThumb =
          ArtworkRecoveryService.extractCanonicalSourceUrl(thumbUrl);
      final merged = <String, dynamic>{
        ...?prev,
        'episodeId': episodeId,
        'docId': docKey,
        if (episodeTitle.trim().isNotEmpty) 'title': episodeTitle.trim(),
        if (animeTitle.trim().isNotEmpty) 'animeTitle': animeTitle.trim(),
        if (cleanThumb.isNotEmpty) 'thumb': cleanThumb,
        if (animeEndpoint.trim().isNotEmpty)
          'animeEndpoint': animeEndpoint.trim(),
        'isWatched': isWatched,
        'watchedAtMs': nowMs,
        if (genres.isNotEmpty) 'genres': genres,
        if (animeType.trim().isNotEmpty) 'animeType': animeType.trim(),
        if (lastPositionMs != null) 'lastPositionMs': lastPositionMs,
        if (durationMs != null) 'durationMs': durationMs,
      };
      existing.insert(0, merged);
      if (existing.length > 200) {
        existing.removeRange(200, existing.length);
      }
      await Hive.box('api_cache').put(_localHistoryBoxKey(uid), existing);
    } catch (_) {}
  }

  /// Merges Firestore subcollection history, `users/{uid}.public_history`, and
  /// local Hive history into one deduplicated list ordered newest-first.
  static List<Map<String, dynamic>> mergeWatchHistorySources({
    required Iterable<Map<String, dynamic>> firestoreItems,
    Iterable<Map<String, dynamic>> publicItems = const [],
    Iterable<Map<String, dynamic>> localItems = const [],
  }) {
    final byKey = <String, Map<String, dynamic>>{};

    void ingest(Map<String, dynamic> raw, {bool preferNew = true}) {
      final copy = Map<String, dynamic>.from(raw);
      final epId = (copy['episodeId'] ?? copy['docId'] ?? '').toString().trim();
      final animeTitle = (copy['animeTitle'] ?? '').toString().trim();
      final title = (copy['title'] ?? '').toString().trim();
      if (epId.isEmpty && animeTitle.isEmpty && title.isEmpty) return;
      final key = epId.isNotEmpty
          ? _safeDocId(epId)
          : '${animeTitle.toLowerCase()}__${title.toLowerCase()}';
      copy['docId'] ??= key;

      final existing = byKey[key];
      if (existing == null) {
        byKey[key] = copy;
        return;
      }

      // Preserve non-empty fields from whichever source has richer metadata/progress.
      final merged = Map<String, dynamic>.from(existing);
      copy.forEach((k, v) {
        if (v == null) return;
        if (v is String && v.trim().isEmpty) return;
        if (v is List && v.isEmpty) return;
        if (preferNew || !merged.containsKey(k)) {
          merged[k] = v;
        }
      });
      final oldTime = _extractTimestamp(existing);
      final newTime = _extractTimestamp(copy);
      if (oldTime != null && (newTime == null || oldTime.isAfter(newTime))) {
        merged['watchedAt'] = existing['watchedAt'];
        if (existing['watchedAtMs'] != null) {
          merged['watchedAtMs'] = existing['watchedAtMs'];
        }
      }
      byKey[key] = merged;
    }

    for (final item in localItems) {
      ingest(item, preferNew: true);
    }
    for (final item in publicItems) {
      ingest(item, preferNew: true);
    }
    for (final item in firestoreItems) {
      ingest(item, preferNew: true);
    }

    final result = byKey.values.toList();
    result.sort((a, b) {
      final aTime = _extractTimestamp(a);
      final bTime = _extractTimestamp(b);
      if (aTime == null && bTime == null) return 0;
      if (aTime == null) return 1;
      if (bTime == null) return -1;
      return bTime.compareTo(aTime);
    });
    return result;
  }

  String getPreferredQuality() {
    try {
      if (!Hive.isBoxOpen('api_cache')) return 'auto';
      final box = Hive.box('api_cache');
      final val = (box.get(_prefQualityKey) ?? 'auto').toString().toLowerCase();
      if (const ['auto', '360p', '480p', '720p', '1080p'].contains(val)) {
        return val;
      }
    } catch (_) {}
    return 'auto';
  }

  Future<void> setPreferredQuality(String quality) async {
    final normalized = quality.trim().toLowerCase();
    if (!const ['auto', '360p', '480p', '720p', '1080p'].contains(normalized)) {
      return;
    }
    try {
      if (!Hive.isBoxOpen('api_cache')) return;
      await Hive.box('api_cache').put(_prefQualityKey, normalized);
    } catch (_) {}
  }

  Future<void> savePlaybackPosition({
    required String episodeId,
    required String episodeTitle,
    required String animeTitle,
    required String thumbUrl,
    required String animeEndpoint,
    required int positionMs,
    required int durationMs,
    String quality = '',
    bool syncCloud = false,
  }) async {
    if (episodeId.trim().isEmpty) return;

    final int effectivePos = (durationMs > 0 && positionMs >= durationMs - 20000)
        ? 0
        : positionMs.clamp(0, durationMs > 0 ? durationMs : positionMs);
    final int nowMs = DateTime.now().millisecondsSinceEpoch;

    try {
      if (Hive.isBoxOpen('api_cache')) {
        await Hive.box('api_cache').put(_progressBoxKey(episodeId), {
          'episodeId': episodeId,
          'positionMs': effectivePos,
          'durationMs': durationMs,
          'quality': quality,
          'updatedAt': nowMs,
        });
      }
    } catch (_) {}

    if (!syncCloud) return;
    final user = _safeCurrentUser;
    if (user == null) return;

    await saveLocalWatchHistoryEntry(
      uid: user.uid,
      episodeId: episodeId,
      episodeTitle: episodeTitle,
      animeTitle: animeTitle,
      thumbUrl: thumbUrl,
      animeEndpoint: animeEndpoint,
      lastPositionMs: effectivePos,
      durationMs: durationMs,
      watchedAtMs: nowMs,
    );

    try {
      final docRef = _firestore
          .collection('watch_history')
          .doc(user.uid)
          .collection('history')
          .doc(_safeDocId(episodeId));

      final safeThumb =
          ArtworkRecoveryService.extractCanonicalSourceUrl(thumbUrl);
      await docRef.set({
        'episodeId': episodeId,
        'title': episodeTitle,
        'animeTitle': animeTitle,
        'thumb': safeThumb,
        'animeEndpoint': animeEndpoint,
        'isWatched': true,
        'lastPositionMs': effectivePos,
        'durationMs': durationMs,
        'watchedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<PlaybackProgress?> getSavedPlaybackPosition(String episodeId) async {
    if (episodeId.trim().isEmpty) return null;

    PlaybackProgress? local;
    try {
      if (Hive.isBoxOpen('api_cache')) {
        final raw = Hive.box('api_cache').get(_progressBoxKey(episodeId));
        if (raw is Map) {
          final pos = (raw['positionMs'] as num?)?.toInt() ?? 0;
          final dur = (raw['durationMs'] as num?)?.toInt() ?? 0;
          final updated = (raw['updatedAt'] as num?)?.toInt() ?? 0;
          final qual = (raw['quality'] ?? '').toString();
          final candidate = PlaybackProgress(
            positionMs: pos,
            durationMs: dur,
            quality: qual,
            updatedAtMs: updated,
          );
          if (candidate.isResumable) {
            local = candidate;
          }
        }
      }
    } catch (_) {}

    final user = _safeCurrentUser;
    if (local != null || user == null) {
      return local;
    }

    try {
      final snap = await _firestore
          .collection('watch_history')
          .doc(user.uid)
          .collection('history')
          .doc(_safeDocId(episodeId))
          .get()
          .timeout(const Duration(seconds: 3));
      if (!snap.exists) return null;
      final data = snap.data();
      if (data == null) return null;
      final pos = (data['lastPositionMs'] as num?)?.toInt() ?? 0;
      final dur = (data['durationMs'] as num?)?.toInt() ?? 0;
      final cloud = PlaybackProgress(positionMs: pos, durationMs: dur);
      return cloud.isResumable ? cloud : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveWatchHistory({
    required String episodeId,
    required String episodeTitle,
    required String animeTitle,
    required String thumbUrl,
    required String animeEndpoint,
    bool isWatched = true,
    List<String> genres = const [],
    String animeType = '',
    int streakDays = 0,
  }) async {
    final user = _safeCurrentUser;
    if (user == null) {
      debugPrint("⚠️ User belum login, histori tidak disimpan.");
      return;
    }
    if (episodeId.trim().isEmpty) return;

    final safeThumb =
        ArtworkRecoveryService.extractCanonicalSourceUrl(thumbUrl);
    final cleanGenres = genres
        .map((g) => g.trim())
        .where((g) => g.isNotEmpty)
        .toSet()
        .toList();
    final cleanType = animeType.trim();
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // Selalu simpan ke cache lokal Hive terlebih dahulu agar riwayat muncul instan/offline.
    await saveLocalWatchHistoryEntry(
      uid: user.uid,
      episodeId: episodeId,
      episodeTitle: episodeTitle,
      animeTitle: animeTitle,
      thumbUrl: safeThumb,
      animeEndpoint: animeEndpoint,
      isWatched: isWatched,
      genres: cleanGenres,
      animeType: cleanType,
      watchedAtMs: nowMs,
    );

    final docRef = _firestore
        .collection('watch_history')
        .doc(user.uid)
        .collection('history')
        .doc(_safeDocId(episodeId));

    try {
      final docPayload = <String, dynamic>{
        'episodeId': episodeId,
        'title': episodeTitle,
        'animeTitle': animeTitle,
        'thumb': safeThumb,
        'animeEndpoint': animeEndpoint,
        'isWatched': isWatched,
        'watchedAt': FieldValue.serverTimestamp(),
        'watchedAtMs': nowMs,
        if (cleanGenres.isNotEmpty) 'genres': cleanGenres,
        if (cleanType.isNotEmpty) 'animeType': cleanType,
      };
      await docRef.set(docPayload, SetOptions(merge: true));

      // Mirror ke public_history di users/{user.uid} agar profil publik dapat melihatnya
      try {
        final userDocRef = _firestore.collection('users').doc(user.uid);
        final userDoc = await userDocRef.get();
        final list = List<dynamic>.from(userDoc.data()?['public_history'] ?? []);
        list.removeWhere(
          (item) =>
              item is Map &&
              (item['episodeId'] == episodeId ||
                  _safeDocId((item['episodeId'] ?? '').toString()) ==
                      _safeDocId(episodeId) ||
                  (animeTitle.trim().isNotEmpty &&
                      item['animeTitle'] == animeTitle)),
        );
        list.insert(0, {
          'episodeId': episodeId,
          'title': episodeTitle,
          'animeTitle': animeTitle,
          'thumb': safeThumb,
          'animeEndpoint': animeEndpoint,
          'isWatched': isWatched,
          'watchedAtMs': nowMs,
          if (cleanGenres.isNotEmpty) 'genres': cleanGenres,
          if (cleanType.isNotEmpty) 'animeType': cleanType,
        });
        if (list.length > 50) list.removeLast();
        await userDocRef.set({
          'public_history': list,
          'synced_episodes': FieldValue.increment(1),
          if (streakDays > 0) 'watchStreakDays': streakDays,
        }, SetOptions(merge: true));
      } catch (_) {}

      debugPrint("✅ Histori berhasil disimpan: $animeTitle - $episodeTitle");
    } catch (e) {
      debugPrint("❌ Gagal menyimpan histori: $e");
    }
  }

  /// Removes a single history record from Firestore subcollection, `public_history`, and Hive cache.
  Future<void> removeHistoryEntry({
    required String uid,
    required String docId,
    String? episodeId,
  }) async {
    final targetEp = (episodeId ?? '').trim();
    final safeTargetDoc = docId.trim().isNotEmpty
        ? docId.trim()
        : _safeDocId(targetEp);

    try {
      if (Hive.isBoxOpen('api_cache')) {
        final local = getLocalWatchHistory(uid).toList();
        local.removeWhere((item) {
          final itemEp = (item['episodeId'] ?? '').toString();
          final itemDoc = (item['docId'] ?? _safeDocId(itemEp)).toString();
          return itemDoc == safeTargetDoc ||
              (targetEp.isNotEmpty && itemEp == targetEp);
        });
        await Hive.box('api_cache').put(_localHistoryBoxKey(uid), local);
      }
    } catch (_) {}

    if (Firebase.apps.isEmpty) return;

    if (safeTargetDoc.isNotEmpty) {
      await _firestore
          .collection('watch_history')
          .doc(uid)
          .collection('history')
          .doc(safeTargetDoc)
          .delete();
    }

    try {
      final userRef = _firestore.collection('users').doc(uid);
      final snap = await userRef.get();
      final pub = snap.data()?['public_history'];
      if (pub is List) {
        final filtered = List<dynamic>.from(pub)
          ..removeWhere((item) {
            if (item is! Map) return false;
            final itemEp = (item['episodeId'] ?? '').toString();
            return _safeDocId(itemEp) == safeTargetDoc ||
                (targetEp.isNotEmpty && itemEp == targetEp);
          });
        await userRef.set({'public_history': filtered}, SetOptions(merge: true));
      }
    } catch (_) {}
  }

  /// Clears all watch history for [uid] across Firestore, `public_history`, and Hive cache.
  Future<void> clearAllHistory(String uid) async {
    try {
      if (Hive.isBoxOpen('api_cache')) {
        await Hive.box('api_cache').delete(_localHistoryBoxKey(uid));
      }
    } catch (_) {}

    if (Firebase.apps.isEmpty) return;

    final historyRef = _firestore
        .collection('watch_history')
        .doc(uid)
        .collection('history');
    final snapshots = await historyRef.get();
    final batch = _firestore.batch();
    for (final doc in snapshots.docs) {
      batch.delete(doc.reference);
    }
    await batch.commit();

    try {
      await _firestore
          .collection('users')
          .doc(uid)
          .set({'public_history': <dynamic>[]}, SetOptions(merge: true));
    } catch (_) {}
  }

  // Method lainnya tetap sama...
  Future<List<String>> getWatchedEpisodeIds() async {
    final user = _safeCurrentUser;
    if (user == null) {
      debugPrint("⚠️ User belum login, tidak ada histori.");
      return [];
    }

    final ids = <String>{
      for (final item in getLocalWatchHistory(user.uid))
        if (item['isWatched'] != false &&
            (item['episodeId'] ?? '').toString().trim().isNotEmpty)
          item['episodeId'].toString(),
    };

    try {
      final snapshot = await _firestore
          .collection('watch_history')
          .doc(user.uid)
          .collection('history')
          .where('isWatched', isEqualTo: true)
          .get();

      for (final doc in snapshot.docs) {
        final id = (doc.data()['episodeId'] ?? doc.id).toString().trim();
        if (id.isNotEmpty) ids.add(id);
      }
    } catch (e) {
      debugPrint("❌ Gagal mengambil histori: $e");
    }

    return ids.toList();
  }

  Future<void> toggleWatchStatus(String episodeId, bool isWatched) async {
    final user = _safeCurrentUser;
    if (user == null) {
      debugPrint("⚠️ User belum login.");
      return;
    }

    try {
      final docRef = _firestore
          .collection('watch_history')
          .doc(user.uid)
          .collection('history')
          .doc(_safeDocId(episodeId));

      await docRef.set({'isWatched': isWatched}, SetOptions(merge: true));

      debugPrint("✅ Progress updated untuk episode $episodeId => $isWatched");
    } catch (e) {
      debugPrint("❌ Gagal update progress: $e");
    }
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> getUserWatchHistoryStream(String uid) {
    return _firestore
        .collection('watch_history')
        .doc(uid)
        .collection('history')
        .snapshots();
  }

  Future<List<Map<String, dynamic>>> getUserWatchHistory(String uid) async {
    final localItems = getLocalWatchHistory(uid);
    List<Map<String, dynamic>> firestoreItems = const [];
    List<Map<String, dynamic>> publicItems = const [];

    try {
      final snapshot = await _firestore
          .collection('watch_history')
          .doc(uid)
          .collection('history')
          .get();
      firestoreItems = snapshot.docs
          .map((doc) => <String, dynamic>{'docId': doc.id, ...doc.data()})
          .toList();
    } catch (_) {}

    // Fallback: baca dari dokumen utama users/{uid}
    try {
      final userDoc = await _firestore.collection('users').doc(uid).get();
      if (userDoc.exists) {
        final data = userDoc.data();
        final publicHistory =
            data?['public_history'] ?? data?['recent_history'] ?? data?['history'];
        if (publicHistory is List && publicHistory.isNotEmpty) {
          publicItems = publicHistory
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
    } catch (_) {}

    return mergeWatchHistorySources(
      firestoreItems: firestoreItems,
      publicItems: publicItems,
      localItems: localItems,
    );
  }

  static DateTime? _parseDateTime(dynamic val) {
    if (val == null) return null;
    if (val is Timestamp) return val.toDate();
    if (val is int) return DateTime.fromMillisecondsSinceEpoch(val);
    if (val is DateTime) return val;
    if (val is String) return DateTime.tryParse(val);
    return null;
  }
}

