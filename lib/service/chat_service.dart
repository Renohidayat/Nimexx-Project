import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'notification_service.dart';

class ChatUserProfile {
  final String uid;
  final String displayName;
  final String photoUrl;
  final DateTime? lastSeen;

  const ChatUserProfile({
    required this.uid,
    required this.displayName,
    required this.photoUrl,
    this.lastSeen,
  });

  bool get isOnline {
    if (lastSeen == null) return false;
    return DateTime.now().difference(lastSeen!).inMinutes <= 4;
  }

  factory ChatUserProfile.fromMap(String uid, Map<String, dynamic> data) {
    final rawName = (data['displayName'] ?? data['username'] ?? '').toString().trim();
    return ChatUserProfile(
      uid: uid,
      displayName: rawName.isNotEmpty ? rawName : 'Pengguna',
      photoUrl: (data['photoUrl'] ?? data['photoURL'] ?? '').toString().trim(),
      lastSeen: (data['lastSeen'] as Timestamp?)?.toDate(),
    );
  }
}

class ChatService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final NotificationService _notificationService = NotificationService();

  static final Map<String, ChatUserProfile> _userCache = {};
  static final Map<String, DateTime> _userCacheTimes = {};
  static const Duration _userCacheTtl = Duration(minutes: 5);

  @visibleForTesting
  static String roomIdFor(String userId1, String userId2) {
    final ids = [userId1.trim(), userId2.trim()]..sort();
    return ids.join('_');
  }

  @visibleForTesting
  static int countUnreadForUser(
    Iterable<Map<String, dynamic>> roomDocs,
    String uid,
  ) {
    var total = 0;
    for (final room in roomDocs) {
      final counts = room['unreadCounts'];
      if (counts is Map && counts[uid] is num) {
        total += (counts[uid] as num).toInt().clamp(0, 999);
      }
    }
    return total;
  }

  String getRoomId(String peerId) {
    final uid = _auth.currentUser?.uid ?? '';
    return roomIdFor(uid, peerId);
  }

  // ---------------------------------------------------------------------------
  // User Profile Cache (eliminates N+1 Firestore reads in ChatHistory & Friends)
  // ---------------------------------------------------------------------------

  ChatUserProfile? getCachedUser(String uid) => _userCache[uid];

  Future<void> prefetchUsers(Iterable<String> uids) async {
    final now = DateTime.now();
    final staleIds = uids
        .map((e) => e.trim())
        .where((id) => id.isNotEmpty)
        .where((id) {
          final ts = _userCacheTimes[id];
          return ts == null || now.difference(ts) > _userCacheTtl;
        })
        .toSet()
        .toList();

    if (staleIds.isEmpty) return;

    // Firestore whereIn supports up to 10 values per query
    for (var i = 0; i < staleIds.length; i += 10) {
      final chunk = staleIds.sublist(
        i,
        (i + 10 < staleIds.length) ? i + 10 : staleIds.length,
      );
      try {
        final snap = await _firestore
            .collection('users')
            .where(FieldPath.documentId, whereIn: chunk)
            .get();
        for (final doc in snap.docs) {
          _userCache[doc.id] = ChatUserProfile.fromMap(doc.id, doc.data());
          _userCacheTimes[doc.id] = now;
        }
        // Record missing UIDs briefly so we don't repeatedly re-query
        for (final id in chunk) {
          _userCacheTimes.putIfAbsent(id, () => now);
        }
      } catch (_) {}
    }
  }

  Stream<ChatUserProfile?> getPeerProfileStream(String peerId) {
    if (peerId.isEmpty) return const Stream.empty();
    return _firestore
        .collection('users')
        .doc(peerId)
        .snapshots()
        .map((doc) {
      if (!doc.exists || doc.data() == null) return null;
      final profile = ChatUserProfile.fromMap(doc.id, doc.data()!);
      _userCache[doc.id] = profile;
      _userCacheTimes[doc.id] = DateTime.now();
      return profile;
    });
  }

  Future<void> touchMyPresence() async {
    final user = _auth.currentUser;
    if (user == null) return;
    try {
      await _firestore.collection('users').doc(user.uid).set({
        'lastSeen': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Global Chat (explicitly NEVER sends push or friend chat notifications)
  // ---------------------------------------------------------------------------

  Stream<QuerySnapshot> getGlobalChatStream({int limit = 60}) {
    return _firestore
        .collection('global_chat')
        .orderBy('timestamp', descending: true)
        .limit(limit)
        .snapshots();
  }

  Future<void> sendGlobalMessage(
    String text, {
    String? replyToMessageId,
    Map<String, String>? replyPreview,
    Map<String, dynamic>? tagData,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('Harus login untuk mengirim pesan');

    var cached = _userCache[user.uid];
    if (cached == null) {
      final userDoc = await _firestore.collection('users').doc(user.uid).get();
      if (userDoc.exists && userDoc.data() != null) {
        cached = ChatUserProfile.fromMap(user.uid, userDoc.data()!);
        _userCache[user.uid] = cached;
        _userCacheTimes[user.uid] = DateTime.now();
      }
    }

    final displayName = cached?.displayName ?? user.displayName ?? 'Anonim';
    final photoUrl = cached?.photoUrl ?? user.photoURL ?? '';

    final payload = <String, dynamic>{
      'senderId': user.uid,
      'senderName': displayName,
      'senderPhotoUrl': photoUrl,
      'text': text.trim(),
      'timestamp': FieldValue.serverTimestamp(),
      'replyToMessageId': replyToMessageId,
    };

    if (replyPreview != null && replyPreview.isNotEmpty) {
      payload['replyPreview'] = replyPreview;
    }
    if (tagData != null) {
      payload['tagData'] = tagData;
    }

    await _firestore.collection('global_chat').add(payload);
    unawaited(touchMyPresence());
  }

  Future<void> editGlobalMessage(String messageId, String newText) async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _firestore.collection('global_chat').doc(messageId).update({
      'text': newText.trim(),
      'isEdited': true,
    });
  }

  Future<void> deleteGlobalMessage(String messageId) async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _firestore.collection('global_chat').doc(messageId).delete();
  }

  Future<void> toggleGlobalReaction(
    String messageId,
    String emoji,
    Map<String, dynamic> currentReactions,
  ) async {
    final user = _auth.currentUser;
    if (user == null) return;
    final ref = _firestore.collection('global_chat').doc(messageId);
    if (currentReactions[user.uid] == emoji) {
      await ref.update({'reactions.${user.uid}': FieldValue.delete()});
    } else {
      await ref.update({'reactions.${user.uid}': emoji});
    }
  }

  // ---------------------------------------------------------------------------
  // Private Friend Chat (with read receipts, typing, unread badge & notifications)
  // ---------------------------------------------------------------------------

  Stream<QuerySnapshot> getChatHistoryStream() {
    final user = _auth.currentUser;
    if (user == null) throw Exception('Harus login');

    return _firestore
        .collection('private_chats')
        .where('participants', arrayContains: user.uid)
        .orderBy('lastTimestamp', descending: true)
        .snapshots();
  }

  Stream<int> getTotalUnreadFriendMessagesStream() {
    final user = _auth.currentUser;
    if (user == null) return Stream.value(0);
    return _firestore
        .collection('private_chats')
        .where('participants', arrayContains: user.uid)
        .snapshots()
        .map((snap) {
      return countUnreadForUser(
        snap.docs.map((d) => d.data()),
        user.uid,
      );
    });
  }

  Stream<DocumentSnapshot<Map<String, dynamic>>> getPrivateChatRoomStream(
    String peerId,
  ) {
    final user = _auth.currentUser;
    if (user == null) return const Stream.empty();
    final roomId = roomIdFor(user.uid, peerId);
    return _firestore.collection('private_chats').doc(roomId).snapshots();
  }

  Stream<QuerySnapshot> getPrivateChatStream(String peerId, {int limit = 60}) {
    final user = _auth.currentUser;
    if (user == null) return const Stream.empty();

    final roomId = roomIdFor(user.uid, peerId);
    return _firestore
        .collection('private_chats')
        .doc(roomId)
        .collection('messages')
        .orderBy('timestamp', descending: true)
        .limit(limit)
        .snapshots();
  }

  Future<void> markRoomAsRead(String peerId) async {
    final user = _auth.currentUser;
    if (user == null || peerId.isEmpty) return;

    final roomId = roomIdFor(user.uid, peerId);
    try {
      await _firestore.collection('private_chats').doc(roomId).set({
        'unreadCounts.${user.uid}': 0,
        'lastReadAt.${user.uid}': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      final unreadNotifs = await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('notifications')
          .where('roomId', isEqualTo: roomId)
          .where('read', isEqualTo: false)
          .limit(20)
          .get();

      if (unreadNotifs.docs.isNotEmpty) {
        final batch = _firestore.batch();
        for (final doc in unreadNotifs.docs) {
          batch.update(doc.reference, {'read': true});
        }
        await batch.commit();
      }
    } catch (_) {}
  }

  Future<void> setTyping(String peerId, bool isTyping) async {
    final user = _auth.currentUser;
    if (user == null || peerId.isEmpty) return;
    final roomId = roomIdFor(user.uid, peerId);
    try {
      await _firestore.collection('private_chats').doc(roomId).set({
        'participants': [user.uid, peerId],
        'typing.${user.uid}': isTyping,
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<void> sendPrivateMessage(
    String peerId,
    String text, {
    String? replyToMessageId,
    Map<String, String>? replyPreview,
    Map<String, dynamic>? tagData,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('Harus login untuk mengirim pesan');

    final cleanText = text.trim();
    final roomId = roomIdFor(user.uid, peerId);

    final payload = <String, dynamic>{
      'senderId': user.uid,
      'text': cleanText,
      'timestamp': FieldValue.serverTimestamp(),
      'replyToMessageId': replyToMessageId,
    };

    if (replyPreview != null && replyPreview.isNotEmpty) {
      payload['replyPreview'] = replyPreview;
    }
    if (tagData != null) {
      payload['tagData'] = tagData;
    }

    final lastMsgPreview = cleanText.isNotEmpty
        ? cleanText
        : (tagData?['type'] == 'watch_party'
            ? 'Undangan Nonton Bareng: ${tagData?['seriesTitle'] ?? ''}'.trim()
            : (tagData?['seriesTitle']?.toString().isNotEmpty == true
                ? 'Tag anime: ${tagData!['seriesTitle']}'
                : 'Mengirim tag anime'));

    final batch = _firestore.batch();
    final roomRef = _firestore.collection('private_chats').doc(roomId);
    final messageRef = roomRef.collection('messages').doc();

    final Map<String, dynamic> roomData = {
      'participants': peerId == user.uid ? [user.uid] : [user.uid, peerId],
      'lastMessage': lastMsgPreview,
      'lastTimestamp': FieldValue.serverTimestamp(),
      'lastSenderId': user.uid,
      'typing.${user.uid}': false,
      'lastReadAt.${user.uid}': FieldValue.serverTimestamp(),
      'unreadCounts.${user.uid}': 0,
    };
    if (peerId != user.uid) {
      roomData['unreadCounts.$peerId'] = FieldValue.increment(1);
    }

    batch.set(roomRef, roomData, SetOptions(merge: true));

    batch.set(messageRef, payload);
    await batch.commit();

    unawaited(touchMyPresence());
    if (peerId != user.uid) {
      unawaited(
        _notificationService.sendFriendChatNotification(
          targetUserId: peerId,
          roomId: roomId,
          messagePreview: lastMsgPreview,
        ),
      );
    }
  }

  Future<void> editPrivateMessage(
    String peerId,
    String messageId,
    String newText,
  ) async {
    final user = _auth.currentUser;
    if (user == null) return;

    final roomId = roomIdFor(user.uid, peerId);
    await _firestore
        .collection('private_chats')
        .doc(roomId)
        .collection('messages')
        .doc(messageId)
        .update({
      'text': newText.trim(),
      'isEdited': true,
    });
  }

  Future<void> deletePrivateMessage(String peerId, String messageId) async {
    final user = _auth.currentUser;
    if (user == null) return;

    final roomId = roomIdFor(user.uid, peerId);
    await _firestore
        .collection('private_chats')
        .doc(roomId)
        .collection('messages')
        .doc(messageId)
        .delete();
  }

  Future<void> togglePrivateReaction(
    String peerId,
    String messageId,
    String emoji,
    Map<String, dynamic> currentReactions,
  ) async {
    final user = _auth.currentUser;
    if (user == null) return;
    final roomId = roomIdFor(user.uid, peerId);
    final ref = _firestore
        .collection('private_chats')
        .doc(roomId)
        .collection('messages')
        .doc(messageId);
    if (currentReactions[user.uid] == emoji) {
      await ref.update({'reactions.${user.uid}': FieldValue.delete()});
    } else {
      await ref.update({'reactions.${user.uid}': emoji});
    }
  }
}
