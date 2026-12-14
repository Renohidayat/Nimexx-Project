import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'device_platform_service.dart';

class VoicePeer {
  final String uid;
  final String name;
  final bool muted;
  final int joinedAtMs;

  const VoicePeer({
    required this.uid,
    required this.name,
    required this.muted,
    required this.joinedAtMs,
  });

  factory VoicePeer.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const <String, dynamic>{};
    return VoicePeer(
      uid: (d['uid'] ?? doc.id).toString(),
      name: (d['name'] ?? 'Penonton').toString(),
      muted: d['muted'] == true,
      joinedAtMs: (d['joinedAtMs'] is num)
          ? (d['joinedAtMs'] as num).toInt()
          : int.tryParse((d['joinedAtMs'] ?? 0).toString()) ?? 0,
    );
  }
}

class _PeerSession {
  final String peerUid;
  final String callId;
  final bool isCaller;
  int sessionId;
  RTCPeerConnection? pc;
  bool remoteDescriptionSet = false;
  final List<RTCIceCandidate> pendingRemoteCandidates = [];
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? callDocSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? candidatesSub;

  _PeerSession({
    required this.peerUid,
    required this.callId,
    required this.isCaller,
    required this.sessionId,
  });
}

/// Real-time P2P WebRTC Open Voice chat for Watch Party (Nobar) rooms using
/// Cloud Firestore for signaling and public STUN servers.
class WatchPartyVoiceService extends ChangeNotifier {
  WatchPartyVoiceService._();
  static final WatchPartyVoiceService instance = WatchPartyVoiceService._();

  static const int _maxMeshPeers = 8;
  static const Map<String, dynamic> _rtcConfig = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {'urls': 'stun:stun2.l.google.com:19302'},
      {'urls': 'stun:stun.cloudflare.com:3478'},
    ],
    'sdpSemantics': 'unified-plan',
  };

  String? _observedRoomId;
  String? _voiceRoomId;
  bool _isJoining = false;
  bool _isVoiceJoined = false;
  bool _isMicMuted = false;
  bool _isSpeakerOn = true;
  String? _lastError;
  List<VoicePeer> _peers = const [];
  final Map<String, RTCPeerConnectionState> _peerConnStates = {};
  final Map<String, _PeerSession> _sessions = {};
  final Map<String, int> _lastHandledOfferSession = {};

  MediaStream? _localStream;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _peersSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _incomingCallsSub;

  String? get observedRoomId => _observedRoomId;
  String? get voiceRoomId => _voiceRoomId;
  bool get isJoining => _isJoining;
  bool get isVoiceJoined => _isVoiceJoined;
  bool get isMicMuted => _isMicMuted;
  bool get isSpeakerOn => _isSpeakerOn;
  String? get lastError => _lastError;
  List<VoicePeer> get peers => _peers;
  int get connectedPeerCount => _peerConnStates.values
      .where((s) => s == RTCPeerConnectionState.RTCPeerConnectionStateConnected)
      .length;

  /// Deterministic pair document ID using `__` so caller/callee rules validate
  /// reliably without ambiguity.
  @visibleForTesting
  static String buildCallDocId(String callerUid, String calleeUid) =>
      '${callerUid}__$calleeUid';

  @visibleForTesting
  static bool shouldBeCaller(String myUid, String peerUid) =>
      myUid.compareTo(peerUid) < 0;

  void observeRoom(String roomId) {
    final clean = roomId.trim().toUpperCase();
    if (clean.isEmpty || Firebase.apps.isEmpty) return;
    if (_observedRoomId == clean && _peersSub != null) return;

    if (_voiceRoomId != null && _voiceRoomId != clean) {
      unawaited(leaveVoice());
    }

    _peersSub?.cancel();
    _observedRoomId = clean;
    _peersSub = FirebaseFirestore.instance
        .collection('watch_parties')
        .doc(clean)
        .collection('voice_peers')
        .snapshots()
        .listen((qs) {
      _peers = qs.docs.map(VoicePeer.fromDoc).toList()
        ..sort((a, b) => a.joinedAtMs.compareTo(b.joinedAtMs));
      if (_isVoiceJoined && _voiceRoomId == clean) {
        unawaited(_reconcileMeshPeers());
      }
      notifyListeners();
    }, onError: (_) {});
  }

  Future<bool> joinVoice({String? roomId}) async {
    if (Firebase.apps.isEmpty) return false;
    final targetRoom = (roomId ?? _observedRoomId ?? '').trim().toUpperCase();
    final user = FirebaseAuth.instance.currentUser;
    if (targetRoom.isEmpty || user == null) {
      _lastError = 'Masuk akun & gabung room Nobar terlebih dahulu.';
      notifyListeners();
      return false;
    }
    if (_isJoining) return false;
    if (_isVoiceJoined && _voiceRoomId == targetRoom) return true;

    if (kIsWeb) {
      _lastError = 'Open Voice saat ini tersedia di aplikasi Android.';
      notifyListeners();
      return false;
    }

    _isJoining = true;
    _lastError = null;
    notifyListeners();

    try {
      observeRoom(targetRoom);

      var hasPerm = await DevicePlatformService.instance.hasAudioPermission();
      if (!hasPerm) {
        hasPerm = await DevicePlatformService.instance.requestAudioPermission();
      }
      if (!hasPerm) {
        _lastError = 'Izin mikrofon ditolak. Aktifkan izin mic di pengaturan.';
        return false;
      }

      if (defaultTargetPlatform == TargetPlatform.android) {
        await Helper.setAndroidAudioConfiguration(
          AndroidAudioConfiguration(
            manageAudioFocus: false,
            androidAudioMode: AndroidAudioMode.inCommunication,
            androidAudioFocusMode: AndroidAudioFocusMode.gainTransientMayDuck,
            androidAudioStreamType: AndroidAudioStreamType.voiceCall,
            androidAudioAttributesUsageType:
                AndroidAudioAttributesUsageType.voiceCommunication,
            androidAudioAttributesContentType:
                AndroidAudioAttributesContentType.speech,
            forceHandleAudioRouting: true,
          ),
        );
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        await Helper.setAppleAudioConfiguration(
          AppleAudioConfiguration(
            appleAudioCategory: AppleAudioCategory.playAndRecord,
            appleAudioCategoryOptions: {
              AppleAudioCategoryOption.mixWithOthers,
              AppleAudioCategoryOption.defaultToSpeaker,
              AppleAudioCategoryOption.allowBluetooth,
            },
            appleAudioMode: AppleAudioMode.voiceChat,
          ),
        );
      }

      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': false,
      });

      _isMicMuted = false;
      _isSpeakerOn = true;
      await _applySpeakerRouting();

      _voiceRoomId = targetRoom;
      _isVoiceJoined = true;

      await FirebaseFirestore.instance
          .collection('watch_parties')
          .doc(targetRoom)
          .collection('voice_peers')
          .doc(user.uid)
          .set({
        'uid': user.uid,
        'name': user.displayName?.isNotEmpty == true ? user.displayName : 'User',
        'muted': false,
        'joinedAtMs': DateTime.now().millisecondsSinceEpoch,
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      });

      _subscribeIncomingCalls(targetRoom, user.uid);
      await _reconcileMeshPeers();
      return true;
    } catch (e) {
      _lastError = 'Gagal mengaktifkan Open Voice: $e';
      await leaveVoice();
      return false;
    } finally {
      _isJoining = false;
      notifyListeners();
    }
  }

  Future<void> toggleMicMute() async {
    if (!_isVoiceJoined) return;
    _isMicMuted = !_isMicMuted;
    final tracks = _localStream?.getAudioTracks() ?? const [];
    for (final t in tracks) {
      t.enabled = !_isMicMuted;
      if (!kIsWeb) {
        try {
          await Helper.setMicrophoneMute(_isMicMuted, t);
        } catch (_) {}
      }
    }
    notifyListeners();

    final room = _voiceRoomId;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (room != null && uid != null && Firebase.apps.isNotEmpty) {
      try {
        await FirebaseFirestore.instance
            .collection('watch_parties')
            .doc(room)
            .collection('voice_peers')
            .doc(uid)
            .update({
          'muted': _isMicMuted,
          'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
        });
      } catch (_) {}
    }
  }

  Future<void> toggleSpeaker() async {
    if (!_isVoiceJoined || kIsWeb) return;
    _isSpeakerOn = !_isSpeakerOn;
    await _applySpeakerRouting();
    notifyListeners();
  }

  Future<void> _applySpeakerRouting() async {
    if (kIsWeb) return;
    try {
      if (_isSpeakerOn) {
        await Helper.setSpeakerphoneOnButPreferBluetooth();
      } else {
        await Helper.setSpeakerphoneOn(false);
      }
    } catch (_) {}
  }

  void _subscribeIncomingCalls(String roomId, String myUid) {
    _incomingCallsSub?.cancel();
    _incomingCallsSub = FirebaseFirestore.instance
        .collection('watch_parties')
        .doc(roomId)
        .collection('voice_calls')
        .where('calleeUid', isEqualTo: myUid)
        .snapshots()
        .listen((qs) {
      for (final doc in qs.docs) {
        final d = doc.data();
        final callerUid = (d['callerUid'] ?? '').toString();
        final sessionId = (d['callerSessionMs'] is num)
            ? (d['callerSessionMs'] as num).toInt()
            : 0;
        final offer = d['offer'];
        if (callerUid.isEmpty || sessionId <= 0 || offer is! Map) continue;
        if (_lastHandledOfferSession[callerUid] == sessionId) continue;

        final peerActive = _peers.any((p) => p.uid == callerUid);
        if (!peerActive) continue;

        _lastHandledOfferSession[callerUid] = sessionId;
        unawaited(
          _acceptIncomingOffer(
            roomId: roomId,
            myUid: myUid,
            callerUid: callerUid,
            callId: doc.id,
            sessionId: sessionId,
            offerMap: Map<String, dynamic>.from(offer),
          ),
        );
      }
    }, onError: (_) {});
  }

  Future<void> _reconcileMeshPeers() async {
    final roomId = _voiceRoomId;
    final myUid = FirebaseAuth.instance.currentUser?.uid;
    if (!_isVoiceJoined || roomId == null || myUid == null) return;

    final activeOtherUids = _peers
        .where((p) => p.uid != myUid)
        .take(_maxMeshPeers - 1)
        .map((p) => p.uid)
        .toSet();

    // Tear down sessions whose peer left voice
    final removed = _sessions.keys.where((k) => !activeOtherUids.contains(k)).toList();
    for (final uid in removed) {
      await _disposeSession(uid);
    }

    // As Caller (myUid < peerUid), initiate connection if none active
    for (final peerUid in activeOtherUids) {
      if (shouldBeCaller(myUid, peerUid) && !_sessions.containsKey(peerUid)) {
        unawaited(_initiateCall(roomId: roomId, myUid: myUid, calleeUid: peerUid));
      }
    }
  }

  Future<void> _initiateCall({
    required String roomId,
    required String myUid,
    required String calleeUid,
  }) async {
    if (_sessions.containsKey(calleeUid)) return;
    final callId = buildCallDocId(myUid, calleeUid);
    final sessionId = DateTime.now().millisecondsSinceEpoch;
    final session = _PeerSession(
      peerUid: calleeUid,
      callId: callId,
      isCaller: true,
      sessionId: sessionId,
    );
    _sessions[calleeUid] = session;

    try {
      final pc = await _createAndWirePeerConnection(
        roomId: roomId,
        peerUid: calleeUid,
        session: session,
      );
      if (pc == null || !_sessions.containsKey(calleeUid)) return;

      final offer = await pc.createOffer({
        'offerToReceiveAudio': 1,
        'offerToReceiveVideo': 0,
      });
      await pc.setLocalDescription(offer);

      final callRef = FirebaseFirestore.instance
          .collection('watch_parties')
          .doc(roomId)
          .collection('voice_calls')
          .doc(callId);

      await callRef.set({
        'callerUid': myUid,
        'calleeUid': calleeUid,
        'callerSessionMs': sessionId,
        'offer': {'sdp': offer.sdp, 'type': offer.type},
        'answer': null,
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      });

      session.callDocSub = callRef.snapshots().listen((snap) async {
        final data = snap.data();
        if (data == null) return;
        final ans = data['answer'];
        final ansSession = (data['callerSessionMs'] is num)
            ? (data['callerSessionMs'] as num).toInt()
            : 0;
        if (ansSession == sessionId &&
            ans is Map &&
            !session.remoteDescriptionSet) {
          final sdp = (ans['sdp'] ?? '').toString();
          final type = (ans['type'] ?? '').toString();
          if (sdp.isNotEmpty && type.isNotEmpty) {
            try {
              await pc.setRemoteDescription(RTCSessionDescription(sdp, type));
              session.remoteDescriptionSet = true;
              await _drainPendingCandidates(session);
            } catch (_) {}
          }
        }
      }, onError: (_) {});

      session.candidatesSub = callRef
          .collection('calleeCandidates')
          .where('sessionId', isEqualTo: sessionId)
          .snapshots()
          .listen((qs) {
        for (final ch in qs.docChanges) {
          if (ch.type == DocumentChangeType.added) {
            final d = ch.doc.data();
            if (d != null) unawaited(_addRemoteIceCandidate(session, d));
          }
        }
      }, onError: (_) {});
    } catch (_) {
      await _disposeSession(calleeUid);
    }
  }

  Future<void> _acceptIncomingOffer({
    required String roomId,
    required String myUid,
    required String callerUid,
    required String callId,
    required int sessionId,
    required Map<String, dynamic> offerMap,
  }) async {
    await _disposeSession(callerUid);

    final session = _PeerSession(
      peerUid: callerUid,
      callId: callId,
      isCaller: false,
      sessionId: sessionId,
    );
    _sessions[callerUid] = session;

    try {
      final pc = await _createAndWirePeerConnection(
        roomId: roomId,
        peerUid: callerUid,
        session: session,
      );
      if (pc == null || !_sessions.containsKey(callerUid)) return;

      final offerSdp = (offerMap['sdp'] ?? '').toString();
      final offerType = (offerMap['type'] ?? '').toString();
      if (offerSdp.isEmpty || offerType.isEmpty) {
        await _disposeSession(callerUid);
        return;
      }

      await pc.setRemoteDescription(RTCSessionDescription(offerSdp, offerType));
      session.remoteDescriptionSet = true;
      await _drainPendingCandidates(session);

      final answer = await pc.createAnswer({
        'offerToReceiveAudio': 1,
        'offerToReceiveVideo': 0,
      });
      await pc.setLocalDescription(answer);

      final callRef = FirebaseFirestore.instance
          .collection('watch_parties')
          .doc(roomId)
          .collection('voice_calls')
          .doc(callId);

      await callRef.update({
        'answer': {'sdp': answer.sdp, 'type': answer.type},
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      });

      session.candidatesSub = callRef
          .collection('callerCandidates')
          .where('sessionId', isEqualTo: sessionId)
          .snapshots()
          .listen((qs) {
        for (final ch in qs.docChanges) {
          if (ch.type == DocumentChangeType.added) {
            final d = ch.doc.data();
            if (d != null) unawaited(_addRemoteIceCandidate(session, d));
          }
        }
      }, onError: (_) {});
    } catch (_) {
      await _disposeSession(callerUid);
    }
  }

  Future<RTCPeerConnection?> _createAndWirePeerConnection({
    required String roomId,
    required String peerUid,
    required _PeerSession session,
  }) async {
    final pc = await createPeerConnection(_rtcConfig);
    session.pc = pc;

    final local = _localStream;
    if (local != null) {
      for (final track in local.getAudioTracks()) {
        await pc.addTrack(track, local);
      }
    }

    pc.onConnectionState = (state) {
      _peerConnStates[peerUid] = state;
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        // Attempt clean recovery on reconnect if still in room
      }
      notifyListeners();
    };

    pc.onTrack = (event) async {
      if (event.track.kind == 'audio') {
        event.track.enabled = true;
        if (!kIsWeb) {
          try {
            await Helper.setVolume(1.0, event.track);
          } catch (_) {}
        }
      }
    };

    final targetCandColl =
        session.isCaller ? 'callerCandidates' : 'calleeCandidates';
    final callRef = FirebaseFirestore.instance
        .collection('watch_parties')
        .doc(roomId)
        .collection('voice_calls')
        .doc(session.callId);

    pc.onIceCandidate = (candidate) {
      final candStr = candidate.candidate;
      if (candStr == null || candStr.isEmpty) return;
      unawaited(
        callRef
            .collection(targetCandColl)
            .add({
              'sessionId': session.sessionId,
              'candidate': candStr,
              'sdpMid': candidate.sdpMid,
              'sdpMLineIndex': candidate.sdpMLineIndex,
            })
            .then<void>((_) {}, onError: (_) {}),
      );
    };

    return pc;
  }

  Future<void> _addRemoteIceCandidate(
    _PeerSession session,
    Map<String, dynamic> data,
  ) async {
    final cand = (data['candidate'] ?? '').toString();
    if (cand.isEmpty) return;
    final ice = RTCIceCandidate(
      cand,
      data['sdpMid']?.toString(),
      (data['sdpMLineIndex'] is num)
          ? (data['sdpMLineIndex'] as num).toInt()
          : null,
    );
    if (!session.remoteDescriptionSet || session.pc == null) {
      session.pendingRemoteCandidates.add(ice);
      return;
    }
    try {
      await session.pc!.addCandidate(ice);
    } catch (_) {}
  }

  Future<void> _drainPendingCandidates(_PeerSession session) async {
    final pc = session.pc;
    if (pc == null || session.pendingRemoteCandidates.isEmpty) return;
    final queued = List<RTCIceCandidate>.from(session.pendingRemoteCandidates);
    session.pendingRemoteCandidates.clear();
    for (final ice in queued) {
      try {
        await pc.addCandidate(ice);
      } catch (_) {}
    }
  }

  Future<void> _disposeSession(String peerUid) async {
    final s = _sessions.remove(peerUid);
    _peerConnStates.remove(peerUid);
    _lastHandledOfferSession.remove(peerUid);
    if (s == null) return;
    await s.callDocSub?.cancel();
    await s.candidatesSub?.cancel();
    try {
      await s.pc?.close();
      await s.pc?.dispose();
    } catch (_) {}
  }

  Future<void> leaveVoice() async {
    final prevRoom = _voiceRoomId;
    final uid = Firebase.apps.isNotEmpty
        ? FirebaseAuth.instance.currentUser?.uid
        : null;

    await _incomingCallsSub?.cancel();
    _incomingCallsSub = null;

    final sessionKeys = _sessions.keys.toList();
    for (final k in sessionKeys) {
      await _disposeSession(k);
    }
    _sessions.clear();
    _peerConnStates.clear();
    _lastHandledOfferSession.clear();

    final local = _localStream;
    _localStream = null;
    if (local != null) {
      for (final track in local.getTracks()) {
        try {
          await track.stop();
        } catch (_) {}
      }
      try {
        await local.dispose();
      } catch (_) {}
    }

    _isVoiceJoined = false;
    _isJoining = false;
    _isMicMuted = false;
    _voiceRoomId = null;

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await Helper.clearAndroidCommunicationDevice();
        await Helper.setAndroidAudioConfiguration(AndroidAudioConfiguration.media);
      } catch (_) {}
    } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        await Helper.setAppleAudioConfiguration(
          AppleAudioConfiguration(
            appleAudioCategory: AppleAudioCategory.playback,
            appleAudioCategoryOptions: {
              AppleAudioCategoryOption.allowAirPlay,
              AppleAudioCategoryOption.allowBluetoothA2DP,
            },
            appleAudioMode: AppleAudioMode.moviePlayback,
          ),
        );
      } catch (_) {}
    }

    if (prevRoom != null && uid != null && Firebase.apps.isNotEmpty) {
      try {
        await FirebaseFirestore.instance
            .collection('watch_parties')
            .doc(prevRoom)
            .collection('voice_peers')
            .doc(uid)
            .delete();
      } catch (_) {}
    }

    notifyListeners();
  }

  Future<void> stopAndLeave() async {
    await leaveVoice();
    await _peersSub?.cancel();
    _peersSub = null;
    _observedRoomId = null;
    _peers = const [];
    notifyListeners();
  }
}
