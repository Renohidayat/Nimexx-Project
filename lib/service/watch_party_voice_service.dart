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

class _PendingIncomingOffer {
  final String callerUid;
  final String callId;
  final int sessionId;
  final Map<String, dynamic> offerMap;

  const _PendingIncomingOffer({
    required this.callerUid,
    required this.callId,
    required this.sessionId,
    required this.offerMap,
  });
}

class _PeerSession {
  final String peerUid;
  final String callId;
  final bool isCaller;
  int sessionId;
  int restartAttempts = 0;
  bool iceRestartInFlight = false;
  bool remoteDescriptionSet = false;
  bool speakerReappliedForRemote = false;
  RTCPeerConnection? pc;
  Timer? disconnectTimer;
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
/// Cloud Firestore for signaling, default STUN servers, and optional TURN
/// servers loaded from `--dart-define` or Firestore `app_config/voice`.
class WatchPartyVoiceService extends ChangeNotifier {
  WatchPartyVoiceService._();
  static final WatchPartyVoiceService instance = WatchPartyVoiceService._();

  static const int _maxMeshPeers = 8;
  static const int _maxIceRestarts = 1;
  static const Duration _iceConfigCacheTtl = Duration(minutes: 5);
  static const Duration _disconnectGrace = Duration(seconds: 4);

  static const String _envTurnUrl = String.fromEnvironment('NIMEXX_TURN_URL');
  static const String _envTurnUsername =
      String.fromEnvironment('NIMEXX_TURN_USERNAME');
  static const String _envTurnCredential =
      String.fromEnvironment('NIMEXX_TURN_CREDENTIAL');

  static const List<Map<String, dynamic>> _defaultStunServers = [
    {'urls': 'stun:stun.l.google.com:19302'},
    {'urls': 'stun:stun1.l.google.com:19302'},
    {'urls': 'stun:stun2.l.google.com:19302'},
    {'urls': 'stun:stun.cloudflare.com:3478'},
  ];

  String? _observedRoomId;
  String? _voiceRoomId;
  bool _isJoining = false;
  bool _isVoiceJoined = false;
  bool _isMicMuted = false;
  bool _isSpeakerOn = true;
  String? _lastError;
  List<VoicePeer> _peers = const [];
  final Map<String, RTCPeerConnectionState> _peerConnStates = {};
  final Map<String, RTCIceConnectionState> _peerIceStates = {};
  final Map<String, _PeerSession> _sessions = {};
  final Map<String, int> _lastHandledOfferSession = {};
  final Map<String, _PendingIncomingOffer> _pendingIncomingOffers = {};
  final Map<String, MediaStreamTrack> _remoteAudioTracks = {};

  List<Map<String, dynamic>>? _cachedIceServers;
  DateTime? _iceServersFetchedAt;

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

  int get otherPeerCount {
    final myUid = Firebase.apps.isNotEmpty
        ? FirebaseAuth.instance.currentUser?.uid
        : null;
    if (myUid == null) return _peers.length;
    return _peers.where((p) => p.uid != myUid).length;
  }

  int get connectedPeerCount {
    final peerIds = <String>{
      ..._peerConnStates.keys,
      ..._peerIceStates.keys,
    };
    int count = 0;
    for (final uid in peerIds) {
      final pcState = _peerConnStates[uid];
      final iceState = _peerIceStates[uid];
      final connected =
          pcState == RTCPeerConnectionState.RTCPeerConnectionStateConnected ||
              iceState == RTCIceConnectionState.RTCIceConnectionStateConnected ||
              iceState == RTCIceConnectionState.RTCIceConnectionStateCompleted;
      if (connected) count++;
    }
    return count;
  }

  int get failedPeerCount {
    final peerIds = <String>{
      ..._peerConnStates.keys,
      ..._peerIceStates.keys,
    };
    int count = 0;
    for (final uid in peerIds) {
      final pcState = _peerConnStates[uid];
      final iceState = _peerIceStates[uid];
      final connected =
          pcState == RTCPeerConnectionState.RTCPeerConnectionStateConnected ||
              iceState == RTCIceConnectionState.RTCIceConnectionStateConnected ||
              iceState == RTCIceConnectionState.RTCIceConnectionStateCompleted;
      if (connected) continue;
      final failed =
          pcState == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
              iceState == RTCIceConnectionState.RTCIceConnectionStateFailed;
      if (failed) count++;
    }
    return count;
  }

  bool get hasFailedPeer => failedPeerCount > 0;

  bool get isConnectingPeers =>
      _isVoiceJoined &&
      otherPeerCount > 0 &&
      connectedPeerCount == 0 &&
      !hasFailedPeer;

  String statusLabel({bool compact = false}) => formatVoiceStatus(
        isVoiceJoined: _isVoiceJoined,
        totalPeers: _peers.length,
        otherPeers: otherPeerCount,
        connectedPeers: connectedPeerCount,
        failedPeers: failedPeerCount,
        compact: compact,
      );

  @visibleForTesting
  static String formatVoiceStatus({
    required bool isVoiceJoined,
    required int totalPeers,
    required int otherPeers,
    required int connectedPeers,
    required int failedPeers,
    bool compact = false,
  }) {
    if (!isVoiceJoined) {
      return compact
          ? 'Open Voice ($totalPeers aktif)'
          : 'Open Voice ($totalPeers bergabung)';
    }
    if (otherPeers <= 0) {
      return compact ? 'Menunggu teman...' : 'Open Voice Aktif • Menunggu teman';
    }
    if (connectedPeers > 0) {
      return compact
          ? 'Terhubung ($connectedPeers/$otherPeers)'
          : 'Voice Terhubung • $connectedPeers/$otherPeers teman';
    }
    if (failedPeers > 0) {
      return compact ? 'Voice Gagal' : 'Voice Gagal Terhubung';
    }
    return compact ? 'Menyambung...' : 'Menyambungkan suara...';
  }

  void clearError() {
    if (_lastError == null) return;
    _lastError = null;
    notifyListeners();
  }

  /// Deterministic pair document ID using `__` so caller/callee rules validate
  /// reliably without ambiguity.
  @visibleForTesting
  static String buildCallDocId(String callerUid, String calleeUid) =>
      '${callerUid}__$calleeUid';

  @visibleForTesting
  static bool shouldBeCaller(String myUid, String peerUid) =>
      myUid.compareTo(peerUid) < 0;

  /// Returns whether an incoming offer with [sessionId] should be processed,
  /// queued while waiting for the peer doc, or ignored as already handled.
  @visibleForTesting
  static String classifyIncomingOffer({
    required int sessionId,
    required int? lastHandledSessionId,
    required bool peerActive,
  }) {
    if (sessionId <= 0) return 'ignore';
    if (lastHandledSessionId != null && sessionId <= lastHandledSessionId) {
      return 'ignore';
    }
    return peerActive ? 'accept' : 'queue';
  }

  /// Parses Firestore `app_config/voice.iceServers` entries safely.
  @visibleForTesting
  static List<Map<String, dynamic>> parseIceServers(Object? raw) {
    if (raw is! List) return const [];
    final out = <Map<String, dynamic>>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final urlsRaw = item['urls'];
      Object? normalizedUrls;
      if (urlsRaw is String && urlsRaw.trim().isNotEmpty) {
        normalizedUrls = urlsRaw.trim();
      } else if (urlsRaw is List) {
        final list = urlsRaw
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .toList();
        if (list.isNotEmpty) {
          normalizedUrls = list;
        }
      }
      if (normalizedUrls == null) continue;
      final entry = <String, dynamic>{'urls': normalizedUrls};
      final username = item['username']?.toString().trim() ?? '';
      final credential = item['credential']?.toString().trim() ?? '';
      if (username.isNotEmpty) entry['username'] = username;
      if (credential.isNotEmpty) entry['credential'] = credential;
      out.add(entry);
    }
    return out;
  }

  /// Combines default STUN servers with optional TURN servers from
  /// `--dart-define` and Firestore `app_config/voice`.
  @visibleForTesting
  static List<Map<String, dynamic>> buildIceServers({
    Object? remoteIceServers,
    String turnUrl = '',
    String turnUsername = '',
    String turnCredential = '',
  }) {
    final result = <Map<String, dynamic>>[
      ..._defaultStunServers,
    ];
    final cleanTurn = turnUrl.trim();
    if (cleanTurn.isNotEmpty) {
      final urls = cleanTurn
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      if (urls.isNotEmpty) {
        final entry = <String, dynamic>{
          'urls': urls.length == 1 ? urls.first : urls,
        };
        if (turnUsername.trim().isNotEmpty) {
          entry['username'] = turnUsername.trim();
        }
        if (turnCredential.trim().isNotEmpty) {
          entry['credential'] = turnCredential.trim();
        }
        result.add(entry);
      }
    }
    result.addAll(parseIceServers(remoteIceServers));
    return result;
  }

  Future<Map<String, dynamic>> _loadRtcConfig() async {
    final now = DateTime.now();
    if (_cachedIceServers != null &&
        _iceServersFetchedAt != null &&
        now.difference(_iceServersFetchedAt!) < _iceConfigCacheTtl) {
      return {
        'iceServers': _cachedIceServers!,
        'sdpSemantics': 'unified-plan',
      };
    }

    Object? remoteIce;
    if (Firebase.apps.isNotEmpty) {
      try {
        final snap = await FirebaseFirestore.instance
            .collection('app_config')
            .doc('voice')
            .get()
            .timeout(const Duration(seconds: 4));
        remoteIce = snap.data()?['iceServers'];
      } catch (e) {
        debugPrint('[WatchPartyVoice] app_config/voice skipped: $e');
      }
    }

    final servers = buildIceServers(
      remoteIceServers: remoteIce,
      turnUrl: _envTurnUrl,
      turnUsername: _envTurnUsername,
      turnCredential: _envTurnCredential,
    );
    _cachedIceServers = servers;
    _iceServersFetchedAt = now;
    return {
      'iceServers': servers,
      'sdpSemantics': 'unified-plan',
    };
  }

  String _friendlyError(String prefix, Object error) {
    final text = error.toString();
    if (text.contains('permission-denied')) {
      return '$prefix: izin Firestore ditolak (pastikan firestore.rules sudah ter-deploy & kamu sudah masuk room).';
    }
    return '$prefix: $text';
  }

  void _recordError(String prefix, Object error, {bool notify = true}) {
    final msg = _friendlyError(prefix, error);
    debugPrint('[WatchPartyVoice] $msg');
    _lastError = msg;
    if (notify) notifyListeners();
  }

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
        .listen(
      (qs) {
        _peers = qs.docs.map(VoicePeer.fromDoc).toList()
          ..sort((a, b) => a.joinedAtMs.compareTo(b.joinedAtMs));
        if (_isVoiceJoined && _voiceRoomId == clean) {
          unawaited(_reconcileMeshPeers());
        }
        notifyListeners();
      },
      onError: (Object err) {
        _recordError('Gagal membaca peserta voice', err);
      },
    );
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
      _lastError = 'Open Voice tersedia di aplikasi Android dan iOS.';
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
        final ok = await DevicePlatformService.instance
            .setVoiceAudioRoute(speaker: true);
        if (!ok) {
          await Helper.setAppleAudioConfiguration(
            AppleAudioConfiguration(
              appleAudioCategory: AppleAudioCategory.playAndRecord,
              appleAudioCategoryOptions: {
                AppleAudioCategoryOption.mixWithOthers,
                AppleAudioCategoryOption.defaultToSpeaker,
                AppleAudioCategoryOption.allowBluetooth,
                AppleAudioCategoryOption.allowBluetoothA2DP,
                AppleAudioCategoryOption.allowAirPlay,
              },
              appleAudioMode: AppleAudioMode.voiceChat,
            ),
          );
        }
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

      // Publish our presence before flipping _isVoiceJoined so UI never shows
      // green/active if Firestore rejects the write.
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

      _voiceRoomId = targetRoom;
      _isVoiceJoined = true;

      _subscribeIncomingCalls(targetRoom, user.uid);
      await _reconcileMeshPeers();
      return true;
    } catch (e) {
      _recordError('Gagal mengaktifkan Open Voice', e, notify: false);
      await leaveVoice(clearError: false);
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
        } catch (e) {
          debugPrint('[WatchPartyVoice] setMicrophoneMute error: $e');
        }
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
      } catch (e) {
        debugPrint('[WatchPartyVoice] mute status update error: $e');
      }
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
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final ok = await DevicePlatformService.instance
            .setVoiceAudioRoute(speaker: _isSpeakerOn);
        if (ok) return;
        // Fallback when running against an older iOS runner without the
        // native route helper: keep mixWithOthers & bluetooth options intact.
        await Helper.setAppleAudioConfiguration(
          AppleAudioConfiguration(
            appleAudioCategory: AppleAudioCategory.playAndRecord,
            appleAudioCategoryOptions: {
              AppleAudioCategoryOption.mixWithOthers,
              if (_isSpeakerOn) AppleAudioCategoryOption.defaultToSpeaker,
              AppleAudioCategoryOption.allowBluetooth,
              AppleAudioCategoryOption.allowBluetoothA2DP,
              AppleAudioCategoryOption.allowAirPlay,
            },
            appleAudioMode: AppleAudioMode.voiceChat,
          ),
        );
        return;
      }

      if (_isSpeakerOn) {
        await Helper.setSpeakerphoneOnButPreferBluetooth();
      } else {
        await Helper.setSpeakerphoneOn(false);
      }
    } catch (e) {
      debugPrint('[WatchPartyVoice] speaker routing error: $e');
    }
  }

  void _subscribeIncomingCalls(String roomId, String myUid) {
    _incomingCallsSub?.cancel();
    _incomingCallsSub = FirebaseFirestore.instance
        .collection('watch_parties')
        .doc(roomId)
        .collection('voice_calls')
        .where('calleeUid', isEqualTo: myUid)
        .snapshots()
        .listen(
      (qs) {
        for (final doc in qs.docs) {
          final d = doc.data();
          final callerUid = (d['callerUid'] ?? '').toString();
          final sessionId = (d['callerSessionMs'] is num)
              ? (d['callerSessionMs'] as num).toInt()
              : 0;
          final offer = d['offer'];
          if (callerUid.isEmpty || offer is! Map) continue;

          final peerActive = _peers.any((p) => p.uid == callerUid);
          final action = classifyIncomingOffer(
            sessionId: sessionId,
            lastHandledSessionId: _lastHandledOfferSession[callerUid],
            peerActive: peerActive,
          );
          if (action == 'ignore') continue;

          final offerMap = Map<String, dynamic>.from(offer);
          if (action == 'queue') {
            debugPrint(
              '[WatchPartyVoice] queueing offer from $callerUid (session=$sessionId) until peer doc arrives',
            );
            _pendingIncomingOffers[callerUid] = _PendingIncomingOffer(
              callerUid: callerUid,
              callId: doc.id,
              sessionId: sessionId,
              offerMap: offerMap,
            );
            continue;
          }

          _pendingIncomingOffers.remove(callerUid);
          _lastHandledOfferSession[callerUid] = sessionId;
          unawaited(
            _acceptIncomingOffer(
              roomId: roomId,
              myUid: myUid,
              callerUid: callerUid,
              callId: doc.id,
              sessionId: sessionId,
              offerMap: offerMap,
            ),
          );
        }
      },
      onError: (Object err) {
        _recordError('Gagal menerima panggilan voice', err);
      },
    );
  }

  void _processPendingIncomingOffers({
    required String roomId,
    required String myUid,
    required Set<String> activeOtherUids,
  }) {
    final readyCallers = _pendingIncomingOffers.keys
        .where(activeOtherUids.contains)
        .toList();
    for (final callerUid in readyCallers) {
      final pending = _pendingIncomingOffers.remove(callerUid);
      if (pending == null) continue;
      final action = classifyIncomingOffer(
        sessionId: pending.sessionId,
        lastHandledSessionId: _lastHandledOfferSession[callerUid],
        peerActive: true,
      );
      if (action != 'accept') continue;
      _lastHandledOfferSession[callerUid] = pending.sessionId;
      unawaited(
        _acceptIncomingOffer(
          roomId: roomId,
          myUid: myUid,
          callerUid: callerUid,
          callId: pending.callId,
          sessionId: pending.sessionId,
          offerMap: pending.offerMap,
        ),
      );
    }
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
    final removed =
        _sessions.keys.where((k) => !activeOtherUids.contains(k)).toList();
    for (final uid in removed) {
      await _disposeSession(uid);
    }
    _pendingIncomingOffers.removeWhere((uid, _) => !activeOtherUids.contains(uid));

    // Process offers that arrived before the caller's voice_peers snapshot
    _processPendingIncomingOffers(
      roomId: roomId,
      myUid: myUid,
      activeOtherUids: activeOtherUids,
    );

    // As Caller (myUid < peerUid), initiate connection if none active
    for (final peerUid in activeOtherUids) {
      if (shouldBeCaller(myUid, peerUid) && !_sessions.containsKey(peerUid)) {
        unawaited(
          _initiateCall(roomId: roomId, myUid: myUid, calleeUid: peerUid),
        );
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
        'participants': [myUid, calleeUid],
        'callerSessionMs': sessionId,
        'offer': {'sdp': offer.sdp, 'type': offer.type},
        'answer': null,
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      });

      session.callDocSub = callRef.snapshots().listen(
        (snap) async {
          final data = snap.data();
          if (data == null) return;
          final ans = data['answer'];
          final ansSession = (data['callerSessionMs'] is num)
              ? (data['callerSessionMs'] as num).toInt()
              : 0;
          if (ansSession == session.sessionId &&
              ans is Map &&
              !session.remoteDescriptionSet) {
            final sdp = (ans['sdp'] ?? '').toString();
            final type = (ans['type'] ?? '').toString();
            if (sdp.isNotEmpty && type.isNotEmpty) {
              try {
                await pc.setRemoteDescription(RTCSessionDescription(sdp, type));
                session.remoteDescriptionSet = true;
                await _drainPendingCandidates(session);
              } catch (e) {
                _recordError('Gagal memproses jawaban voice', e);
              }
            }
          }
        },
        onError: (Object err) {
          _recordError('Koneksi signaling voice terganggu', err);
        },
      );

      _subscribeRemoteCandidates(
        callRef: callRef,
        collName: 'calleeCandidates',
        session: session,
      );
    } catch (e) {
      _recordError('Gagal memulai sambungan suara', e);
      await _disposeSession(calleeUid);
    }
  }

  Future<void> _restartIceForCaller(
    String roomId,
    _PeerSession session,
  ) async {
    if (!session.isCaller || session.iceRestartInFlight) return;
    final pc = session.pc;
    final myUid = FirebaseAuth.instance.currentUser?.uid;
    if (pc == null || myUid == null || !_isVoiceJoined) return;

    session.iceRestartInFlight = true;
    session.restartAttempts++;
    final newSessionId = DateTime.now().millisecondsSinceEpoch > session.sessionId
        ? DateTime.now().millisecondsSinceEpoch
        : session.sessionId + 1;
    session.sessionId = newSessionId;
    session.remoteDescriptionSet = false;
    session.pendingRemoteCandidates.clear();

    debugPrint(
      '[WatchPartyVoice] attempting ICE restart for ${session.peerUid} (session=$newSessionId)',
    );

    try {
      final callRef = FirebaseFirestore.instance
          .collection('watch_parties')
          .doc(roomId)
          .collection('voice_calls')
          .doc(session.callId);

      await session.candidatesSub?.cancel();
      _subscribeRemoteCandidates(
        callRef: callRef,
        collName: 'calleeCandidates',
        session: session,
      );

      final offer = await pc.createOffer({
        'iceRestart': true,
        'offerToReceiveAudio': 1,
        'offerToReceiveVideo': 0,
      });
      await pc.setLocalDescription(offer);

      await callRef.update({
        'callerSessionMs': newSessionId,
        'offer': {'sdp': offer.sdp, 'type': offer.type},
        'answer': null,
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (e) {
      _recordError('Gagal menyambungkan ulang suara', e);
    } finally {
      session.iceRestartInFlight = false;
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
    await _disposeSession(callerUid, clearHandledSession: false);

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

      _subscribeRemoteCandidates(
        callRef: callRef,
        collName: 'callerCandidates',
        session: session,
      );
    } catch (e) {
      _recordError('Gagal menerima sambungan suara', e);
      await _disposeSession(callerUid);
    }
  }

  void _subscribeRemoteCandidates({
    required DocumentReference<Map<String, dynamic>> callRef,
    required String collName,
    required _PeerSession session,
  }) {
    session.candidatesSub = callRef
        .collection(collName)
        .where('sessionId', isEqualTo: session.sessionId)
        .snapshots()
        .listen(
      (qs) {
        for (final ch in qs.docChanges) {
          if (ch.type == DocumentChangeType.added) {
            final d = ch.doc.data();
            if (d != null) unawaited(_addRemoteIceCandidate(session, d));
          }
        }
      },
      onError: (Object err) {
        _recordError('Gagal membaca rute jaringan voice ($collName)', err);
      },
    );
  }

  void _handleConnectionFailure(String roomId, _PeerSession session) {
    if (session.iceRestartInFlight) return;
    if (session.isCaller && session.restartAttempts < _maxIceRestarts) {
      unawaited(_restartIceForCaller(roomId, session));
      return;
    }
    if (session.isCaller &&
        session.restartAttempts >= _maxIceRestarts &&
        !session.remoteDescriptionSet) {
      // Wait for the restarted offer's answer instead of flashing a false fail.
      return;
    }
    _lastError =
        'Koneksi suara gagal (kemungkinan jaringan/NAT memblokir P2P). Coba Wi-Fi yang sama atau tambahkan server TURN di app_config/voice.';
    notifyListeners();
  }

  Future<RTCPeerConnection?> _createAndWirePeerConnection({
    required String roomId,
    required String peerUid,
    required _PeerSession session,
  }) async {
    final rtcConfig = await _loadRtcConfig();
    final pc = await createPeerConnection(rtcConfig);
    session.pc = pc;

    final local = _localStream;
    if (local != null) {
      for (final track in local.getAudioTracks()) {
        await pc.addTrack(track, local);
      }
    }

    pc.onIceConnectionState = (state) {
      debugPrint('[WatchPartyVoice] ICE($peerUid) -> $state');
      _peerIceStates[peerUid] = state;
      if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        session.disconnectTimer?.cancel();
        if (!hasFailedPeer) _lastError = null;
      } else if (state ==
          RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
        session.disconnectTimer?.cancel();
        session.disconnectTimer = Timer(_disconnectGrace, () {
          if (_sessions[peerUid] == session &&
              _peerIceStates[peerUid] ==
                  RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
            _handleConnectionFailure(roomId, session);
          }
        });
      } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        session.disconnectTimer?.cancel();
        _handleConnectionFailure(roomId, session);
      }
      notifyListeners();
    };

    pc.onConnectionState = (state) {
      debugPrint('[WatchPartyVoice] PC($peerUid) -> $state');
      _peerConnStates[peerUid] = state;
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        session.disconnectTimer?.cancel();
        if (!hasFailedPeer) _lastError = null;
      } else if (state ==
          RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        session.disconnectTimer?.cancel();
        session.disconnectTimer = Timer(_disconnectGrace, () {
          if (_sessions[peerUid] == session &&
              _peerConnStates[peerUid] ==
                  RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
            _handleConnectionFailure(roomId, session);
          }
        });
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        session.disconnectTimer?.cancel();
        _handleConnectionFailure(roomId, session);
      }
      notifyListeners();
    };

    pc.onTrack = (event) async {
      if (event.track.kind == 'audio') {
        event.track.enabled = true;
        _remoteAudioTracks[peerUid] = event.track;
        if (!kIsWeb) {
          try {
            await Helper.setVolume(1.0, event.track);
          } catch (e) {
            debugPrint('[WatchPartyVoice] setVolume error: $e');
          }
          if (!session.speakerReappliedForRemote && _isSpeakerOn) {
            session.speakerReappliedForRemote = true;
            unawaited(_applySpeakerRouting());
          }
        }
        debugPrint('[WatchPartyVoice] remote audio track active from $peerUid');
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
            .then<void>(
              (_) {},
              onError: (Object err) {
                debugPrint('[WatchPartyVoice] add ICE candidate failed: $err');
              },
            ),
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
    } catch (e) {
      debugPrint('[WatchPartyVoice] addCandidate error: $e');
    }
  }

  Future<void> _drainPendingCandidates(_PeerSession session) async {
    final pc = session.pc;
    if (pc == null || session.pendingRemoteCandidates.isEmpty) return;
    final queued = List<RTCIceCandidate>.from(session.pendingRemoteCandidates);
    session.pendingRemoteCandidates.clear();
    for (final ice in queued) {
      try {
        await pc.addCandidate(ice);
      } catch (e) {
        debugPrint('[WatchPartyVoice] drainCandidate error: $e');
      }
    }
  }

  Future<void> _disposeSession(
    String peerUid, {
    bool clearHandledSession = true,
  }) async {
    final s = _sessions.remove(peerUid);
    _peerConnStates.remove(peerUid);
    _peerIceStates.remove(peerUid);
    _remoteAudioTracks.remove(peerUid);
    if (clearHandledSession) {
      _lastHandledOfferSession.remove(peerUid);
    }
    if (s == null) return;
    s.disconnectTimer?.cancel();
    await s.callDocSub?.cancel();
    await s.candidatesSub?.cancel();
    try {
      await s.pc?.close();
      await s.pc?.dispose();
    } catch (_) {}
  }

  Future<void> leaveVoice({bool clearError = true}) async {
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
    _peerIceStates.clear();
    _remoteAudioTracks.clear();
    _lastHandledOfferSession.clear();
    _pendingIncomingOffers.clear();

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
    if (clearError) {
      _lastError = null;
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await Helper.clearAndroidCommunicationDevice();
        await Helper.setAndroidAudioConfiguration(AndroidAudioConfiguration.media);
      } catch (_) {}
    } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        final ok = await DevicePlatformService.instance
            .restorePlaybackAudioRoute();
        if (!ok) {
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
        }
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
      } catch (e) {
        debugPrint('[WatchPartyVoice] delete peer doc error: $e');
      }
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
