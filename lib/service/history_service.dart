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

    final user = _auth.currentUser;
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
    final user = _auth.currentUser;
    if (user == null) {
      debugPrint("⚠️ User belum login, histori tidak disimpan.");
      return;
    }

    final docRef = _firestore
        .collection('watch_history')
        .doc(user.uid)
        .collection('history')
        .doc(_safeDocId(episodeId));

    final safeThumb =
        ArtworkRecoveryService.extractCanonicalSourceUrl(thumbUrl);
    final cleanGenres = genres
        .map((g) => g.trim())
        .where((g) => g.isNotEmpty)
        .toSet()
        .toList();
    final cleanType = animeType.trim();

    try {
      final docPayload = <String, dynamic>{
        'episodeId': episodeId,
        'title': episodeTitle,
        'animeTitle': animeTitle,
        'thumb': safeThumb,
        'animeEndpoint': animeEndpoint,
        'isWatched': isWatched,
        'watchedAt': FieldValue.serverTimestamp(),
        if (cleanGenres.isNotEmpty) 'genres': cleanGenres,
        if (cleanType.isNotEmpty) 'animeType': cleanType,
      };
      await docRef.set(docPayload, SetOptions(merge: true));

      // Mirror ke public_history di users/{user.uid} agar profil publik dapat melihatnya
      try {
        final userDocRef = _firestore.collection('users').doc(user.uid);
        final userDoc = await userDocRef.get();
        final list = List<dynamic>.from(userDoc.data()?['public_history'] ?? []);
        list.removeWhere((item) => item is Map && (item['episodeId'] == episodeId || item['animeTitle'] == animeTitle));
        list.insert(0, {
          'episodeId': episodeId,
          'title': episodeTitle,
          'animeTitle': animeTitle,
          'thumb': safeThumb,
          'animeEndpoint': animeEndpoint,
          'isWatched': isWatched,
          'watchedAtMs': DateTime.now().millisecondsSinceEpoch,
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

  // Method lainnya tetap sama...
  Future<List<String>> getWatchedEpisodeIds() async {
    final user = _safeCurrentUser;
    if (user == null) {
      debugPrint("⚠️ User belum login, tidak ada histori.");
      return [];
    }

    try {
      final snapshot =
          await _firestore
              .collection('watch_history')
              .doc(user.uid)
              .collection('history')
              .where('isWatched', isEqualTo: true)
              .get();

      return snapshot.docs
          .map((doc) => (doc.data()['episodeId'] ?? doc.id).toString())
          .toList();
    } catch (e) {
      debugPrint("❌ Gagal mengambil histori: $e");
      return [];
    }
  }

  Future<void> toggleWatchStatus(String episodeId, bool isWatched) async {
    final user = _auth.currentUser;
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
    try {
      final snapshot = await _firestore
          .collection('watch_history')
          .doc(uid)
          .collection('history')
          .get();

      if (snapshot.docs.isNotEmpty) {
        final list = snapshot.docs.map((doc) => doc.data()).toList();
        list.sort((a, b) {
          final aTime = _parseDateTime(a['watchedAt'] ?? a['timestamp'] ?? a['createdAt']);
          final bTime = _parseDateTime(b['watchedAt'] ?? b['timestamp'] ?? b['createdAt']);
          if (aTime == null && bTime == null) return 0;
          if (aTime == null) return 1;
          if (bTime == null) return -1;
          return bTime.compareTo(aTime);
        });
        return list;
      }
    } catch (_) {}

    // Fallback: baca dari dokumen utama users/{uid}
    try {
      final userDoc = await _firestore.collection('users').doc(uid).get();
      if (userDoc.exists) {
        final data = userDoc.data();
        final publicHistory = data?['public_history'] ?? data?['recent_history'] ?? data?['history'];
        if (publicHistory is List && publicHistory.isNotEmpty) {
          return List<Map<String, dynamic>>.from(
            publicHistory.map((e) => Map<String, dynamic>.from(e as Map)),
          );
        }
      }
    } catch (_) {}

    return [];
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

