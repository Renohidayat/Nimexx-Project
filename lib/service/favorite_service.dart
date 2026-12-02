import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

class FavoriteService {
  static final _firestore = FirebaseFirestore.instance;
  static final _auth = FirebaseAuth.instance;

  static String safeDocId(String raw) => raw.replaceAll('/', '__');

  /// Konversi slug anime ke nama FCM topic yang valid ([a-zA-Z0-9_], max 490 char)
  static String _topicSafe(String slug) {
    final safe = slug.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
    return safe.length > 490 ? safe.substring(0, 490) : safe;
  }

  /// Nama topik FCM resmi untuk anime tertentu
  static String topicForAnime(String slug) => 'anime_${_topicSafe(slug)}';

  /// Sinkronisasi topik FCM untuk semua anime favorit user yang sudah tersimpan sebelumnya.
  static Future<void> syncFavoriteTopics() async {
    if (kIsWeb) return;
    final user = _auth.currentUser;
    if (user == null) return;
    try {
      final favorites = await getUserFavorites(user.uid);
      for (final fav in favorites) {
        final slug = (fav['endpoint'] ?? '').toString().trim();
        if (slug.isEmpty) continue;
        try {
          await FirebaseMessaging.instance.subscribeToTopic(topicForAnime(slug));
        } catch (_) {}
      }
    } catch (_) {}
  }

  static Future<bool> isSaved(String endpoint) async {
    final user = _auth.currentUser;
    if (user == null) return false;

    final doc =
        await _firestore
            .collection('users')
            .doc(user.uid)
            .collection('favorites')
            .doc(safeDocId(endpoint))
            .get();

    return doc.exists;
  }

  static Future<void> toggleFavorite({
    required String endpoint,
    required String title,
    required String imageUrl,
  }) async {
    final user = _auth.currentUser;
    if (user == null) return;

    final docRef = _firestore
        .collection('users')
        .doc(user.uid)
        .collection('favorites')
        .doc(safeDocId(endpoint));

    final userDocRef = _firestore.collection('users').doc(user.uid);
    final doc = await docRef.get();

    if (doc.exists) {
      await docRef.delete();
      // Unsubscribe dari FCM topic anime ini
      if (!kIsWeb) {
        try {
          await FirebaseMessaging.instance.unsubscribeFromTopic(topicForAnime(endpoint));
        } catch (_) {}
      }
      try {
        final userDoc = await userDocRef.get();
        if (userDoc.exists) {
          final list = List<dynamic>.from(userDoc.data()?['public_favorites'] ?? []);
          list.removeWhere((item) => item is Map && item['endpoint'] == endpoint);
          await userDocRef.update({
            'public_favorites': list,
            'synced_favorites': list.length,
          });
        }
      } catch (_) {}
    } else {
      await docRef.set({
        'title': title,
        'endpoint': endpoint,
        'thumb': imageUrl,
        'savedAt': FieldValue.serverTimestamp(),
      });
      // Subscribe ke FCM topic anime ini agar dapat notif episode baru
      if (!kIsWeb) {
        try {
          await FirebaseMessaging.instance.subscribeToTopic(topicForAnime(endpoint));
        } catch (_) {}
      }
      try {
        final userDoc = await userDocRef.get();
        final list = List<dynamic>.from(userDoc.data()?['public_favorites'] ?? []);
        list.removeWhere((item) => item is Map && item['endpoint'] == endpoint);
        list.insert(0, {
          'title': title,
          'endpoint': endpoint,
          'thumb': imageUrl,
        });
        if (list.length > 50) list.removeLast();
        await userDocRef.set({
          'public_favorites': list,
          'synced_favorites': list.length,
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  static Future<List<Map<String, dynamic>>> getFavorites() async {
    final user = _auth.currentUser;
    if (user == null) return [];
    return getUserFavorites(user.uid);
  }

  static Future<List<Map<String, dynamic>>> getUserFavorites(String uid) async {
    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(uid)
          .collection('favorites')
          .get();

      if (snapshot.docs.isNotEmpty) {
        final list = snapshot.docs.map((doc) => doc.data()).toList();
        list.sort((a, b) {
          final aTime = _parseDateTime(a['savedAt'] ?? a['timestamp'] ?? a['createdAt']);
          final bTime = _parseDateTime(b['savedAt'] ?? b['timestamp'] ?? b['createdAt']);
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
        final publicFavs = data?['public_favorites'] ?? data?['favorites'] ?? data?['my_favorites'];
        if (publicFavs is List && publicFavs.isNotEmpty) {
          return List<Map<String, dynamic>>.from(
            publicFavs.map((e) => Map<String, dynamic>.from(e as Map)),
          );
        }
      }
    } catch (_) {}

    return [];
  }

  static Stream<QuerySnapshot<Map<String, dynamic>>> getUserFavoritesStream(String uid) {
    return _firestore
        .collection('users')
        .doc(uid)
        .collection('favorites')
        .snapshots();
  }

  static const List<String> watchlistStatuses = [
    'watching',
    'plan_to_watch',
    'completed',
    'on_hold',
  ];

  static String watchlistLabel(String status) {
    switch (status) {
      case 'watching':
        return 'Sedang Ditonton';
      case 'plan_to_watch':
        return 'Rencana Tonton';
      case 'completed':
        return 'Tamat';
      case 'on_hold':
        return 'Ditunda';
      default:
        return 'Semua';
    }
  }

  /// Updates structured watchlist folder status & episode progress on a favorite entry.
  static Future<void> setWatchlistStatus({
    required String endpoint,
    required String status,
    int? currentEp,
    int? totalEp,
  }) async {
    final user = _auth.currentUser;
    if (user == null) return;
    final payload = <String, dynamic>{
      'watchStatus': status,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (currentEp != null) payload['currentEp'] = currentEp;
    if (totalEp != null) payload['totalEp'] = totalEp;
    await _firestore
        .collection('users')
        .doc(user.uid)
        .collection('favorites')
        .doc(safeDocId(endpoint))
        .set(payload, SetOptions(merge: true));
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

