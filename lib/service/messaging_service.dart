import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, Uint8List, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import '../firebase_options.dart';
import '../pages/anime_detail_page.dart';
import '../pages/episode_page.dart';
import '../pages/private_chat_page.dart';
import 'device_platform_service.dart';
import 'remote_config_service.dart';
import 'schedule_reminder_service.dart';
import 'watch_party_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
  } catch (_) {}
  debugPrint('Handling background message: ${message.messageId}');
}

class MessagingService {
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();
  static final FirebaseMessaging _firebaseMessaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  static const String animeChannelId = 'nimexx_channel_premium_v1';
  static const String chatChannelId = 'nimexx_channel_chat_v1';

  static bool _initialized = false;
  static bool _isHomeReady = false;
  static Map<String, dynamic>? _pendingPayload;
  static String? activePrivateChatRoomId;

  static StreamSubscription<User?>? _authSub;
  static StreamSubscription<String>? _tokenRefreshSub;
  static StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      _friendChatNotifSub;
  static bool _friendNotifWarm = false;
  static final Set<String> _seenFriendNotifIds = <String>{};

  /// Normalize and validate an anime/episode slug from notification payloads.
  static String sanitizeEndpoint(String raw) {
    var s = raw.trim();
    if (s.isEmpty || s.length > 200 || s.contains(RegExp(r'[\s\r\n\0]'))) {
      return '';
    }
    if (s.startsWith('http://') || s.startsWith('https://')) {
      final uri = Uri.tryParse(s);
      if (uri == null) return '';
      final seriesParam = uri.queryParameters['series'];
      if (seriesParam != null && seriesParam.trim().isNotEmpty) {
        s = seriesParam.trim();
      } else {
        s = uri.path;
      }
    }
    s = s.replaceAll(RegExp(r'^/+|/+$'), '');
    if (s.isEmpty || s.length > 160 || s.contains(RegExp(r'[\s\r\n\0]'))) {
      return '';
    }
    return s;
  }

  /// Global Chat never emits push or popup notifications; private friend chats do.
  @visibleForTesting
  static bool isAllowedNotificationType(String? rawType) {
    final t = (rawType ?? '').trim().toLowerCase();
    return t != 'global_chat';
  }

  /// Mark UI navigator ready for deep-link navigation and flush any queued payload.
  static void markHomeReady() {
    _isHomeReady = true;
    final pending = _pendingPayload;
    _pendingPayload = null;
    if (pending != null) {
      Future<void>.microtask(() => _handleNotificationPayload(pending));
    }
  }

  static void _dispatchOrQueuePayload(Map<String, dynamic> rawData) {
    if (rawData.isEmpty) return;
    final data = Map<String, dynamic>.from(rawData);
    final type = data['type']?.toString();
    if (!isAllowedNotificationType(type)) return;

    if (_isHomeReady && navigatorKey.currentState != null) {
      _handleNotificationPayload(data);
    } else {
      _pendingPayload = data;
    }
  }

  static void _dispatchDeepLinkUri(String uriText) {
    final uri = Uri.tryParse(uriText.trim());
    if (uri == null || uri.scheme != 'nimexx') return;
    if (uri.host == 'party' && uri.pathSegments.isNotEmpty) {
      final code = uri.pathSegments.first.trim().toUpperCase();
      if (code.isNotEmpty) {
        _dispatchOrQueuePayload({'type': 'watch_party', 'partyCode': code});
      }
    } else if (uri.host == 'schedule') {
      _dispatchOrQueuePayload({
        'type': 'schedule_reminder',
        'openRoute': '/schedule',
      });
    } else if (uri.host == 'award') {
      _dispatchOrQueuePayload({
        'type': 'award_recap',
        'openRoute': '/profile',
      });
    }
  }

  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    try {
      await _firebaseMessaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
    } catch (e) {
      debugPrint('Notification permission request failed: $e');
    }

    const initializationSettingsAndroid =
        AndroidInitializationSettings('@drawable/ic_notification');
    const initializationSettingsIOS = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsIOS,
    );

    await _localNotificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) {
          try {
            final decoded = jsonDecode(payload);
            if (decoded is Map<String, dynamic>) {
              _dispatchOrQueuePayload(decoded);
            }
          } catch (_) {}
        }
      },
    );

    if (!kIsWeb) {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        try {
          await _localNotificationsPlugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, badge: true, sound: true);
        } catch (_) {}
      }
      final androidImpl = _localNotificationsPlugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          animeChannelId,
          'Anime Updates',
          description: 'Notifikasi update episode anime terbaru',
          importance: Importance.max,
          playSound: true,
          sound: RawResourceAndroidNotificationSound('notification'),
        ),
      );
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          chatChannelId,
          'Pesan Teman',
          description: 'Notifikasi pesan pribadi dari teman Nimexx',
          importance: Importance.high,
          playSound: true,
        ),
      );

      await ensureAnimeUpdatesSubscription();

      // Terminated local notification cold launch support
      try {
        final launchDetails =
            await _localNotificationsPlugin.getNotificationAppLaunchDetails();
        final payload = launchDetails?.notificationResponse?.payload;
        if ((launchDetails?.didNotificationLaunchApp ?? false) &&
            payload != null &&
            payload.isNotEmpty) {
          final decoded = jsonDecode(payload);
          if (decoded is Map<String, dynamic>) {
            _dispatchOrQueuePayload(decoded);
          }
        }
      } catch (_) {}

      // Android native Intent extras & nimexx:// deep-link fallback
      DevicePlatformService.instance.onNotificationExtrasReceived = (extras) {
        _dispatchOrQueuePayload(extras);
      };
      DevicePlatformService.instance.onDeepLinkReceived = (uri) {
        _dispatchDeepLinkUri(uri);
      };
      DevicePlatformService.instance.onBackgroundRefreshRequested = () async {
        await Future.wait([
          ScheduleReminderService.instance.checkOngoingUpdatesAndNotify(),
          ScheduleReminderService.instance.syncTodayWidgetAndReminders(),
        ]);
      };

      try {
        final launchPayload =
            await DevicePlatformService.instance.consumePendingLaunchPayload();
        final extras = launchPayload['extras'];
        if (extras is Map) {
          final map = <String, dynamic>{};
          extras.forEach((k, v) {
            if (k != null && v != null) map[k.toString()] = v;
          });
          _dispatchOrQueuePayload(map);
        }
        final deepLink = launchPayload['deepLink']?.toString();
        if (deepLink != null && deepLink.isNotEmpty) {
          _dispatchDeepLinkUri(deepLink);
        }
      } catch (_) {}
    }

    // Foreground FCM notifications
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      if (!isAllowedNotificationType(message.data['type']?.toString())) return;
      if (message.notification != null || message.data.isNotEmpty) {
        unawaited(_showNotification(message));
      }
    });

    // Background-to-foreground FCM click
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      final merged = _extractMergedMessagePayload(message);
      _dispatchOrQueuePayload(merged);
    });

    // Terminated FCM cold start
    try {
      final initialMsg = await FirebaseMessaging.instance.getInitialMessage();
      if (initialMsg != null) {
        final merged = _extractMergedMessagePayload(initialMsg);
        _dispatchOrQueuePayload(merged);
      }
    } catch (_) {}

    // Token sync & Friend-only foreground chat popup alerts
    await syncUserFcmToken();
    _tokenRefreshSub?.cancel();
    _tokenRefreshSub = _firebaseMessaging.onTokenRefresh.listen((token) {
      unawaited(ensureAnimeUpdatesSubscription());
      unawaited(_persistTokenForCurrentUser(token));
    });

    _authSub?.cancel();
    _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null) {
        unawaited(syncUserFcmToken());
        _bindFriendChatNotificationListener(user.uid);
      } else {
        _friendChatNotifSub?.cancel();
        _friendChatNotifSub = null;
        _friendNotifWarm = false;
        _seenFriendNotifIds.clear();
      }
    });

    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser != null) {
      _bindFriendChatNotificationListener(currentUser.uid);
    }
  }

  static Map<String, dynamic> _extractMergedMessagePayload(RemoteMessage msg) {
    final merged = Map<String, dynamic>.from(msg.data);
    final img = msg.notification?.android?.imageUrl ??
        msg.notification?.apple?.imageUrl;
    if (img != null &&
        img.isNotEmpty &&
        (merged['thumbUrl'] == null ||
            merged['thumbUrl'].toString().isEmpty)) {
      merged['thumbUrl'] = img;
    }
    return merged;
  }

  /// Ensures this device has an active FCM token and is subscribed to `anime_updates`.
  static Future<void> ensureAnimeUpdatesSubscription() async {
    if (kIsWeb) return;
    for (int attempt = 0; attempt < 2; attempt++) {
      try {
        await _firebaseMessaging.getToken();
        await _firebaseMessaging.subscribeToTopic('anime_updates');
        return;
      } catch (e) {
        debugPrint('Subscribe anime_updates failed (attempt ${attempt + 1}): $e');
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 1200));
        }
      }
    }
  }

  static const String _webVapidKey = String.fromEnvironment(
    'FIREBASE_WEB_VAPID_KEY',
  );

  static Future<void> syncUserFcmToken() async {
    if (kIsWeb) {
      await _syncWebPushToken();
      return;
    }
    await ensureAnimeUpdatesSubscription();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final token = await _firebaseMessaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _persistTokenForCurrentUser(token);
      }
    } catch (_) {}
  }

  /// Syncs Web/Safari iOS 16.4+ PWA push token when `FIREBASE_WEB_VAPID_KEY` is configured.
  static Future<void> _syncWebPushToken() async {
    if (_webVapidKey.trim().isEmpty) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final settings = await _firebaseMessaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        return;
      }
      final token = await _firebaseMessaging.getToken(
        vapidKey: _webVapidKey.trim(),
      );
      if (token != null && token.isNotEmpty) {
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'webFcmToken': token,
          'webFcmUpdatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    } catch (_) {}
  }

  static Future<void> _persistTokenForCurrentUser(String token) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || token.isEmpty) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'fcmToken': token,
        'fcmUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  static void _bindFriendChatNotificationListener(String uid) {
    if (kIsWeb) return;
    _friendChatNotifSub?.cancel();
    _friendNotifWarm = false;
    _seenFriendNotifIds.clear();

    _friendChatNotifSub = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('notifications')
        .orderBy('timestamp', descending: true)
        .limit(12)
        .snapshots()
        .listen(
      (snapshot) {
        if (!_friendNotifWarm) {
          for (final doc in snapshot.docs) {
            _seenFriendNotifIds.add(doc.id);
          }
          _friendNotifWarm = true;
          return;
        }

        for (final change in snapshot.docChanges) {
          if (change.type != DocumentChangeType.added) continue;
          final doc = change.doc;
          if (!_seenFriendNotifIds.add(doc.id)) continue;

          final data = doc.data();
          if (data == null) continue;
          final type = (data['type'] ?? '').toString();
          if (type != 'private_chat') continue; // Friend chat ONLY
          if (data['read'] == true) continue;

          final roomId = (data['roomId'] ?? '').toString();
          if (roomId.isNotEmpty && roomId == activePrivateChatRoomId) continue;

          unawaited(_showFriendChatLocalNotification(doc.id, data));
        }
      },
      onError: (_) {},
    );
  }

  static Future<void> _showFriendChatLocalNotification(
    String docId,
    Map<String, dynamic> data,
  ) async {
    final senderName = (data['fromUsername'] ?? 'Teman Nimexx').toString();
    final senderId =
        (data['senderId'] ?? data['fromUserId'] ?? '').toString();
    final senderAvatar = (data['fromPhotoUrl'] ?? '').toString();
    final messageText = (data['message'] ?? 'Pesan baru').toString();

    final avatarBytes = await _downloadImageBytes(senderAvatar);
    final androidDetails = AndroidNotificationDetails(
      chatChannelId,
      'Pesan Teman',
      channelDescription: 'Notifikasi pesan pribadi dari teman Nimexx',
      icon: '@drawable/ic_notification',
      importance: Importance.high,
      priority: Priority.high,
      color: const Color(0xFFE54B3C),
      largeIcon:
          avatarBytes != null ? ByteArrayAndroidBitmap(avatarBytes) : null,
      styleInformation: BigTextStyleInformation(
        messageText,
        contentTitle: senderName,
      ),
    );

    final payloadMap = {
      'type': 'private_chat',
      'senderId': senderId,
      'senderName': senderName,
      'senderAvatar': senderAvatar,
      'roomId': (data['roomId'] ?? '').toString(),
    };

    try {
      await _localNotificationsPlugin.show(
        id: docId.hashCode,
        title: senderName,
        body: messageText,
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: jsonEncode(payloadMap),
      );
    } catch (_) {}
  }

  static Future<void> _handleNotificationPayload(
    Map<String, dynamic> data,
  ) async {
    final nav = navigatorKey.currentState;
    if (nav == null) {
      _pendingPayload = Map<String, dynamic>.from(data);
      return;
    }

    final type = (data['type'] ?? '').toString().trim();
    if (!isAllowedNotificationType(type)) return;

    if (type == 'schedule_reminder' || data['openRoute'] == '/schedule') {
      nav.pushNamed('/schedule');
      return;
    }

    if (type == 'award_recap' || data['openRoute'] == '/profile') {
      nav.pushNamed('/profile');
      return;
    }

    if (type == 'watch_party' || data.containsKey('partyCode')) {
      final code = (data['partyCode'] ?? '').toString().trim().toUpperCase();
      if (code.isEmpty) return;
      try {
        final room = await WatchPartyService.instance.joinRoom(code);
        if (room != null && room.episodeId.isNotEmpty) {
          nav.push(
            MaterialPageRoute(
              builder: (_) => EpisodePage(
                endpoint: room.episodeId,
                episodeTitle: room.episodeTitle.isNotEmpty
                    ? room.episodeTitle
                    : room.episodeId,
                animeTitle: room.animeTitle,
                thumbUrl: '',
                animeEndpoint: room.animeEndpoint,
              ),
            ),
          );
        }
      } catch (_) {}
      return;
    }

    if (type == 'private_chat') {
      final peerId =
          (data['senderId'] ?? data['fromUserId'] ?? data['peerId'] ?? '')
              .toString()
              .trim();
      if (peerId.isEmpty) return;
      final peerName =
          (data['senderName'] ?? data['fromUsername'] ?? 'Teman').toString();
      final peerAvatar =
          (data['senderAvatar'] ?? data['fromPhotoUrl'] ?? '').toString();
      nav.push(
        MaterialPageRoute(
          builder: (_) => PrivateChatPage(
            peerId: peerId,
            peerName: peerName,
            peerAvatar: peerAvatar,
          ),
        ),
      );
      return;
    }

    if (type == 'friend_request') {
      final fromUserId = (data['fromUserId'] ?? '').toString().trim();
      if (fromUserId.isNotEmpty) {
        nav.pushNamed('/public_profile', arguments: fromUserId);
      }
      return;
    }

    if (type == 'reply') {
      final episodeId = (data['episodeId'] ?? '').toString().trim();
      if (episodeId.isNotEmpty) {
        final animeEp = sanitizeEndpoint(
          (data['animeEndpoint'] ?? '').toString(),
        );
        nav.pushNamed(
          '/episode',
          arguments: {
            'endpoint': episodeId,
            'episodeTitle': data['episodeTitle']?.toString() ?? '',
            'animeTitle': data['animeTitle']?.toString() ?? '',
            'thumbUrl': data['thumbUrl']?.toString() ?? '',
            'highlightCommentId': data['commentId']?.toString(),
            'animeEndpoint': animeEp.isNotEmpty ? animeEp : null,
          },
        );
      }
      return;
    }

    if (type == 'new_episode' ||
        type == 'new_series' ||
        data.containsKey('animeEndpoint') ||
        data.containsKey('endpoint')) {
      final raw = (data['animeEndpoint'] ?? data['endpoint'] ?? '').toString();
      final endpoint = sanitizeEndpoint(raw);
      if (endpoint.isEmpty) return;

      nav.push(
        MaterialPageRoute(
          builder: (_) => AnimeDetailPage(
            endpoint: endpoint,
            title: data['animeTitle']?.toString(),
          ),
        ),
      );
    }
  }

  static Future<Uint8List?> _downloadImageBytes(String rawUrl) async {
    final clean = rawUrl.trim();
    if (!clean.startsWith('http://') && !clean.startsWith('https://')) {
      return null;
    }

    Future<Uint8List?> fetchUrl(String url) async {
      try {
        final res = await http
            .get(Uri.parse(url))
            .timeout(const Duration(milliseconds: 2500));
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          return res.bodyBytes;
        }
      } catch (_) {}
      return null;
    }

    final direct = await fetchUrl(clean);
    if (direct != null) return direct;

    // Fallback via YLnime-API proxy-image for hotlink-protected covers
    final base = RemoteConfigService.baseUrl.replaceAll(RegExp(r'/+$'), '');
    if (base.startsWith('http')) {
      final proxied = base.endsWith('/api/v1')
          ? '$base/proxy-image?url=${Uri.encodeComponent(clean)}'
          : '$base/api/v1/proxy-image?url=${Uri.encodeComponent(clean)}';
      return fetchUrl(proxied);
    }
    return null;
  }

  static Future<void> _showNotification(RemoteMessage message) async {
    final type = (message.data['type'] ?? '').toString();
    if (!isAllowedNotificationType(type)) return;

    if (type == 'private_chat') {
      final roomId = (message.data['roomId'] ?? '').toString();
      if (roomId.isNotEmpty && roomId == activePrivateChatRoomId) return;
    }

    final title =
        message.notification?.title ??
        message.data['animeTitle']?.toString() ??
        'Nimexx';
    final body =
        message.notification?.body ??
        message.data['episodeTitle']?.toString() ??
        message.data['message']?.toString() ??
        'Ada pembaruan baru di Nimexx!';
    final thumbUrl =
        (message.data['thumbUrl'] ??
                message.notification?.android?.imageUrl ??
                message.notification?.apple?.imageUrl ??
                '')
            .toString()
            .trim();

    final Uint8List? imageBytes = await _downloadImageBytes(thumbUrl);
    final StyleInformation styleInfo = imageBytes != null
        ? BigPictureStyleInformation(
            ByteArrayAndroidBitmap(imageBytes),
            largeIcon: ByteArrayAndroidBitmap(imageBytes),
            contentTitle: title,
            summaryText: body,
            hideExpandedLargeIcon: false,
          )
        : BigTextStyleInformation(body, contentTitle: title);

    final Int64List vibrationPattern =
        Int64List.fromList([0, 600, 300, 600]);

    final isChat = type == 'private_chat';
    final androidPlatformChannelSpecifics = AndroidNotificationDetails(
      isChat ? chatChannelId : animeChannelId,
      isChat ? 'Pesan Teman' : 'Anime Updates',
      channelDescription: isChat
          ? 'Notifikasi pesan pribadi dari teman Nimexx'
          : 'Notifikasi update episode anime terbaru',
      icon: '@drawable/ic_notification',
      importance: Importance.max,
      priority: Priority.high,
      sound: isChat
          ? null
          : const RawResourceAndroidNotificationSound('notification'),
      playSound: true,
      enableVibration: true,
      vibrationPattern: vibrationPattern,
      color: const Color(0xFFE54B3C),
      largeIcon:
          imageBytes != null ? ByteArrayAndroidBitmap(imageBytes) : null,
      styleInformation: styleInfo,
    );

    final platformChannelSpecifics = NotificationDetails(
      android: androidPlatformChannelSpecifics,
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    String? payload;
    try {
      payload = jsonEncode(_extractMergedMessagePayload(message));
    } catch (_) {}

    await _localNotificationsPlugin.show(
      id: message.hashCode,
      title: title,
      body: body,
      notificationDetails: platformChannelSpecifics,
      payload: payload,
    );
  }
}
