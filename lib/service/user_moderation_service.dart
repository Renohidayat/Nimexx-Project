import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

/// Manages user blocking and UGC content reporting with local Hive cache and
/// Firestore synchronization (`users/{uid}.blockedUsers` and `reports`).
class UserModerationService extends ChangeNotifier {
  UserModerationService._();
  static final UserModerationService instance = UserModerationService._();

  static const String _hivePrefix = 'blocked_users_v1_';

  final Set<String> _blockedUids = {};
  String? _loadedForUid;
  bool _syncedFromFirestore = false;

  Set<String> get blockedUids => Set<String>.unmodifiable(_blockedUids);

  bool isBlocked(String? uid) {
    final target = uid?.trim() ?? '';
    if (target.isEmpty) return false;
    _ensureLoadedForCurrentUser();
    return _blockedUids.contains(target);
  }

  String? _safeCurrentUid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  Box? get _box {
    try {
      return Hive.isBoxOpen('api_cache') ? Hive.box('api_cache') : null;
    } catch (_) {
      return null;
    }
  }

  void _ensureLoadedForCurrentUser() {
    final uid = _safeCurrentUid();
    if (uid == null) {
      if (_loadedForUid != null && _loadedForUid != '__test__') {
        _blockedUids.clear();
        _loadedForUid = null;
        _syncedFromFirestore = false;
      }
      return;
    }
    if (_loadedForUid == uid) return;
    _loadedForUid = uid;
    _syncedFromFirestore = false;
    _blockedUids.clear();
    final raw = _box?.get('$_hivePrefix$uid');
    if (raw is List) {
      for (final item in raw) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) _blockedUids.add(s);
      }
    }
  }

  void _saveToHive(String? uid) {
    if (uid == null || uid.isEmpty) return;
    try {
      _box?.put('$_hivePrefix$uid', _blockedUids.toList());
    } catch (_) {}
  }

  /// Fetches `users/{uid}.blockedUsers` once per session (or when forced).
  Future<void> syncFromFirestore({bool force = false}) async {
    final uid = _safeCurrentUid();
    if (uid == null) return;
    _ensureLoadedForCurrentUser();
    if (_syncedFromFirestore && !force) return;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();
      final remote = doc.data()?['blockedUsers'];
      if (remote is List) {
        _blockedUids
          ..clear()
          ..addAll(
            remote
                .map((e) => e?.toString().trim() ?? '')
                .where((s) => s.isNotEmpty && s != uid),
          );
        _saveToHive(uid);
        notifyListeners();
      }
      _syncedFromFirestore = true;
    } catch (e) {
      debugPrint('⚠️ syncFromFirestore moderation gagal: $e');
    }
  }

  /// Blocks [targetUid] locally and persists to `users/{uid}.blockedUsers`.
  Future<bool> blockUser(String targetUid) async {
    final target = targetUid.trim();
    final myUid = _safeCurrentUid();
    if (target.isEmpty || myUid == null || target == myUid) return false;

    _ensureLoadedForCurrentUser();
    final added = _blockedUids.add(target);
    _saveToHive(myUid);
    if (added) notifyListeners();

    try {
      await FirebaseFirestore.instance.collection('users').doc(myUid).set({
        'blockedUsers': FieldValue.arrayUnion([target]),
      }, SetOptions(merge: true));
      return true;
    } catch (e) {
      debugPrint('❌ Gagal memblokir user $target: $e');
      return false;
    }
  }

  /// Unblocks [targetUid] locally and updates `users/{uid}.blockedUsers`.
  Future<bool> unblockUser(String targetUid) async {
    final target = targetUid.trim();
    final myUid = _safeCurrentUid();
    if (target.isEmpty || myUid == null) return false;

    _ensureLoadedForCurrentUser();
    final removed = _blockedUids.remove(target);
    _saveToHive(myUid);
    if (removed) notifyListeners();

    try {
      await FirebaseFirestore.instance.collection('users').doc(myUid).set({
        'blockedUsers': FieldValue.arrayRemove([target]),
      }, SetOptions(merge: true));
      return true;
    } catch (e) {
      debugPrint('❌ Gagal membuka blokir user $target: $e');
      return false;
    }
  }

  /// Submits a structured UGC moderation report to Firestore `reports`.
  Future<bool> submitReport({
    required String targetUid,
    required String type,
    required String reason,
    String? targetName,
    String? contentId,
    String? episodeId,
    String? contentSnippet,
  }) async {
    final myUid = _safeCurrentUid();
    if (myUid == null || targetUid.trim().isEmpty) return false;
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) return false;

    final snippet = (contentSnippet ?? '').trim();
    final clippedSnippet =
        snippet.length > 500 ? snippet.substring(0, 500) : snippet;

    try {
      await FirebaseFirestore.instance.collection('reports').add({
        'uid': myUid,
        'reporterUid': myUid,
        'reportedUserId': targetUid.trim(),
        'reportedUid': targetUid.trim(),
        if (targetName != null && targetName.trim().isNotEmpty)
          'targetName': targetName.trim(),
        'type': type.trim(),
        'reason': cleanReason,
        if (contentId != null && contentId.trim().isNotEmpty)
          'commentId': contentId.trim(),
        if (episodeId != null && episodeId.trim().isNotEmpty)
          'episodeId': episodeId.trim(),
        if (clippedSnippet.isNotEmpty) 'commentContent': clippedSnippet,
        'reportedAt': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
      });
      return true;
    } catch (e) {
      debugPrint('❌ Gagal mengirim laporan: $e');
      return false;
    }
  }

  @visibleForTesting
  void setBlockedUidsForTesting(Iterable<String> uids) {
    _loadedForUid = '__test__';
    _blockedUids
      ..clear()
      ..addAll(uids.map((e) => e.trim()).where((e) => e.isNotEmpty));
    notifyListeners();
  }

  @visibleForTesting
  void resetForTesting() {
    _loadedForUid = null;
    _syncedFromFirestore = false;
    _blockedUids.clear();
    notifyListeners();
  }
}
