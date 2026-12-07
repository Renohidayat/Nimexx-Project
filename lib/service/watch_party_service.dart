import 'dart:async';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'active_player_service.dart';
import 'watch_party_voice_service.dart';

class WatchPartyMessage {
  final String id;
  final String uid;
  final String senderName;
  final String text;
  final int createdAtMs;

  const WatchPartyMessage({
    required this.id,
    required this.uid,
    required this.senderName,
    required this.text,
    required this.createdAtMs,
  });

  factory WatchPartyMessage.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return WatchPartyMessage(
      id: doc.id,
      uid: (data['uid'] ?? '').toString(),
      senderName: (data['senderName'] ?? 'Penonton').toString(),
      text: (data['text'] ?? '').toString(),
      createdAtMs: (data['createdAtMs'] is int)
          ? data['createdAtMs'] as int
          : int.tryParse((data['createdAtMs'] ?? 0).toString()) ?? 0,
    );
  }
}

class WatchPartyRoomState {
  final String roomId;
  final String hostUid;
  final String hostName;
  final String animeTitle;
  final String animeEndpoint;
  final String episodeId;
  final String episodeTitle;
  final bool isPlaying;
  final int positionSec;
  final int updatedAtMs;
  final List<String> participants;

  const WatchPartyRoomState({
    required this.roomId,
    required this.hostUid,
    required this.hostName,
    required this.animeTitle,
    required this.animeEndpoint,
    required this.episodeId,
    required this.episodeTitle,
    required this.isPlaying,
    required this.positionSec,
    this.updatedAtMs = 0,
    required this.participants,
  });

  factory WatchPartyRoomState.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const <String, dynamic>{};
    return WatchPartyRoomState(
      roomId: doc.id,
      hostUid: (d['hostUid'] ?? '').toString(),
      hostName: (d['hostName'] ?? 'Host').toString(),
      animeTitle: (d['animeTitle'] ?? '').toString(),
      animeEndpoint: (d['animeEndpoint'] ?? '').toString(),
      episodeId: (d['episodeId'] ?? '').toString(),
      episodeTitle: (d['episodeTitle'] ?? '').toString(),
      isPlaying: d['isPlaying'] == true,
      positionSec: (d['positionSec'] is int)
          ? d['positionSec'] as int
          : int.tryParse((d['positionSec'] ?? 0).toString()) ?? 0,
      updatedAtMs: (d['updatedAtMs'] is num)
          ? (d['updatedAtMs'] as num).toInt()
          : int.tryParse((d['updatedAtMs'] ?? 0).toString()) ?? 0,
      participants: (d['participants'] is List)
          ? (d['participants'] as List).map((e) => e.toString()).toList()
          : const [],
    );
  }
}

/// Real-time Watch Party room synchronization & live chat via Cloud Firestore.
class WatchPartyService extends ChangeNotifier {
  WatchPartyService._();
  static final WatchPartyService instance = WatchPartyService._();

  static const String _chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  WatchPartyRoomState? _room;
  List<WatchPartyMessage> _messages = const [];
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _roomSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _msgSub;
  Timer? _hostSyncTimer;

  WatchPartyRoomState? get room => _room;
  List<WatchPartyMessage> get messages => _messages;
  bool get isInRoom => _room != null;
  bool get isHost {
    if (Firebase.apps.isEmpty) return false;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return uid != null && _room != null && _room!.hostUid == uid;
  }

  static String generateRoomCode() {
    final rng = Random.secure();
    return List.generate(6, (_) => _chars[rng.nextInt(_chars.length)]).join();
  }

  Future<String?> createRoom({
    required String animeTitle,
    required String animeEndpoint,
    required String episodeId,
    required String episodeTitle,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;

    await leaveRoom();
    final roomId = generateRoomCode();
    final vc = ActivePlayerService.instance.controller;
    final posSec =
        (vc != null && vc.value.isInitialized) ? vc.value.position.inSeconds : 0;
    final playing = vc != null && vc.value.isInitialized && vc.value.isPlaying;

    await FirebaseFirestore.instance.collection('watch_parties').doc(roomId).set({
      'hostUid': user.uid,
      'hostName': user.displayName?.isNotEmpty == true ? user.displayName : 'Host',
      'animeTitle': animeTitle,
      'animeEndpoint': animeEndpoint,
      'episodeId': episodeId,
      'episodeTitle': episodeTitle,
      'isPlaying': playing,
      'positionSec': posSec,
      'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      'participants': [user.uid],
    });

    _subscribeRoom(roomId, asHost: true);
    return roomId;
  }

  Future<WatchPartyRoomState?> joinRoom(String rawCode) async {
    final user = FirebaseAuth.instance.currentUser;
    final roomId = rawCode.trim().toUpperCase();
    if (user == null || roomId.isEmpty) return null;

    final docRef = FirebaseFirestore.instance.collection('watch_parties').doc(roomId);
    final snap = await docRef.get();
    if (!snap.exists) return null;

    await leaveRoom();
    await docRef.update({
      'participants': FieldValue.arrayUnion([user.uid]),
    });

    final state = WatchPartyRoomState.fromDoc(snap);
    final amHost = state.hostUid == user.uid;
    _subscribeRoom(roomId, asHost: amHost);
    return state;
  }

  void _subscribeRoom(String roomId, {required bool asHost}) {
    WatchPartyVoiceService.instance.observeRoom(roomId);
    final docRef = FirebaseFirestore.instance.collection('watch_parties').doc(roomId);
    _roomSub = docRef.snapshots().listen((snap) {
      if (!snap.exists) {
        leaveRoom();
        return;
      }
      _room = WatchPartyRoomState.fromDoc(snap);
      if (!isHost) {
        unawaited(_applyGuestSync(_room!));
      }
      notifyListeners();
    });

    _msgSub = docRef
        .collection('messages')
        .orderBy('createdAtMs', descending: false)
        .limitToLast(50)
        .snapshots()
        .listen((qs) {
      _messages = qs.docs.map(WatchPartyMessage.fromDoc).toList();
      notifyListeners();
    });

    if (asHost) {
      _hostSyncTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        unawaited(broadcastHostPlayback());
      });
    }
  }

  Future<void> broadcastHostPlayback() async {
    final current = _room;
    if (current == null || !isHost) return;
    final vc = ActivePlayerService.instance.controller;
    if (vc == null || !vc.value.isInitialized) return;
    try {
      await FirebaseFirestore.instance
          .collection('watch_parties')
          .doc(current.roomId)
          .update({
        'isPlaying': vc.value.isPlaying,
        'positionSec': vc.value.position.inSeconds,
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (_) {}
  }

  Future<void> _applyGuestSync(WatchPartyRoomState state) async {
    final vc = ActivePlayerService.instance.controller;
    if (vc == null || !vc.value.isInitialized) return;
    if ((vc.value.position.inSeconds - state.positionSec).abs() >= 3) {
      try {
        await vc.seekTo(Duration(seconds: state.positionSec));
      } catch (_) {}
    }
    if (state.isPlaying && !vc.value.isPlaying) {
      await vc.play();
    } else if (!state.isPlaying && vc.value.isPlaying) {
      await vc.pause();
    }
  }

  Future<void> switchHostEpisode({
    required String episodeId,
    required String episodeTitle,
    String? animeTitle,
    String? animeEndpoint,
  }) async {
    final current = _room;
    if (current == null || !isHost || episodeId.isEmpty) return;
    try {
      await FirebaseFirestore.instance
          .collection('watch_parties')
          .doc(current.roomId)
          .update({
        'episodeId': episodeId,
        'episodeTitle': episodeTitle,
        if (animeTitle != null && animeTitle.isNotEmpty) 'animeTitle': animeTitle,
        if (animeEndpoint != null && animeEndpoint.isNotEmpty)
          'animeEndpoint': animeEndpoint,
        'positionSec': 0,
        'isPlaying': true,
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (_) {}
  }

  Future<void> sendMessage(String text) async {
    final current = _room;
    final user = FirebaseAuth.instance.currentUser;
    final clean = text.trim();
    if (current == null || user == null || clean.isEmpty) return;

    await FirebaseFirestore.instance
        .collection('watch_parties')
        .doc(current.roomId)
        .collection('messages')
        .add({
      'uid': user.uid,
      'senderName': user.displayName?.isNotEmpty == true ? user.displayName : 'User',
      'text': clean,
      'createdAtMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> leaveRoom() async {
    unawaited(WatchPartyVoiceService.instance.stopAndLeave());
    _hostSyncTimer?.cancel();
    _hostSyncTimer = null;
    await _roomSub?.cancel();
    _roomSub = null;
    await _msgSub?.cancel();
    _msgSub = null;

    final current = _room;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    _room = null;
    _messages = const [];
    notifyListeners();

    if (current != null && uid != null) {
      final docRef =
          FirebaseFirestore.instance.collection('watch_parties').doc(current.roomId);
      try {
        if (current.hostUid == uid) {
          await docRef.delete();
        } else {
          await docRef.update({
            'participants': FieldValue.arrayRemove([uid]),
          });
        }
      } catch (_) {}
    }
  }
}
