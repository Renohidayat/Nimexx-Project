import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class NotificationService {
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;
  FirebaseAuth get _auth => FirebaseAuth.instance;

  Future<void> sendReplyNotification({
    required String targetUserId,
    required String episodeId,
    required String commentId,
    required String episodeTitle,
    required String animeTitle,
    required String thumbUrl,
    String? animeEndpoint,
  }) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null || targetUserId == currentUser.uid) {
      return;
    }

    final String fromUsername = currentUser.displayName ?? 'Anonim';

    final Map<String, dynamic> notificationData = {
      'type': 'reply',
      'fromUserId': currentUser.uid,
      'fromUsername': fromUsername,
      'episodeId': episodeId,
      'episodeTitle': episodeTitle,
      'animeTitle': animeTitle,
      'animeEndpoint': (animeEndpoint ?? '').trim(),
      'thumbUrl': thumbUrl,
      'commentId': commentId,
      'message': '$fromUsername membalas komentar Anda',
      'timestamp': FieldValue.serverTimestamp(),
      'read': false,
    };

    try {
      await _firestore
          .collection('users')
          .doc(targetUserId)
          .collection('notifications')
          .add(notificationData);
    } catch (e) {
      print('Gagal mengirim notifikasi balasan: $e');
    }
  }

  /// Kirim notifikasi pesan chat pribadi antar teman (Global Chat tidak pernah mengirim notifikasi).
  Future<void> sendFriendChatNotification({
    required String targetUserId,
    required String roomId,
    required String messagePreview,
    String senderNameOverride = '',
    String senderAvatarOverride = '',
  }) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null ||
        targetUserId.isEmpty ||
        targetUserId == currentUser.uid) {
      return;
    }

    final cleanPreview = messagePreview.trim();
    if (cleanPreview.isEmpty) return;
    final fromUsername = senderNameOverride.trim().isNotEmpty
        ? senderNameOverride.trim()
        : (currentUser.displayName ?? 'Teman Nimexx');
    final fromPhotoUrl = senderAvatarOverride.trim().isNotEmpty
        ? senderAvatarOverride.trim()
        : (currentUser.photoURL ?? '');

    final notificationData = <String, dynamic>{
      'type': 'private_chat',
      'fromUserId': currentUser.uid,
      'senderId': currentUser.uid,
      'fromUsername': fromUsername,
      'fromPhotoUrl': fromPhotoUrl,
      'roomId': roomId,
      'message': cleanPreview.length > 120
          ? '${cleanPreview.substring(0, 120)}...'
          : cleanPreview,
      'timestamp': FieldValue.serverTimestamp(),
      'read': false,
    };

    try {
      await _firestore
          .collection('users')
          .doc(targetUserId)
          .collection('notifications')
          .add(notificationData);
    } catch (e) {
      print('Gagal mengirim notifikasi chat teman: $e');
    }
  }

  Future<void> sendFriendRequestNotification(String targetUserId) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null || targetUserId == currentUser.uid) return;

    final String fromUsername = currentUser.displayName ?? 'Anonim';
    final String fromPhotoUrl = currentUser.photoURL ?? '';

    final Map<String, dynamic> notificationData = {
      'type': 'friend_request',
      'fromUserId': currentUser.uid,
      'fromUsername': fromUsername,
      'fromPhotoUrl': fromPhotoUrl,
      'message': '$fromUsername mengirimkan permintaan pertemanan',
      'timestamp': FieldValue.serverTimestamp(),
      'read': false,
    };

    try {
      await _firestore
          .collection('users')
          .doc(targetUserId)
          .collection('notifications')
          .add(notificationData);
    } catch (e) {
      print('❌ Gagal mengirim notifikasi pertemanan: $e');
    }
  }
}
