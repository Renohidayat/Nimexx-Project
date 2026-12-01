import 'dart:convert';
import 'dart:typed_data';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../pages/anime_detail_page.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Tangani pesan saat aplikasi di background
  debugPrint("Handling a background message: ${message.messageId}");
}

class MessagingService {
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  static final FirebaseMessaging _firebaseMessaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  static bool _isHomeReady = false;
  static Map<String, dynamic>? _pendingPayload;

  /// Tandai HomePage siap menerima navigasi deep-link dan jalankan payload yang tertunda.
  static void markHomeReady() {
    _isHomeReady = true;
    final pending = _pendingPayload;
    _pendingPayload = null;
    if (pending != null) {
      _handleNotificationPayload(pending);
    }
  }

  static Future<void> init() async {
    // Meminta izin untuk menampilkan notifikasi (diperlukan untuk iOS dan Android 13+)
    final NotificationSettings settings = await _firebaseMessaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    if (settings.authorizationStatus == AuthorizationStatus.authorized) {
      debugPrint('User granted permission for notifications');
    } else {
      debugPrint('User declined or has not accepted permission');
    }

    // Subscribe ke Topik Global (hanya didukung di Android/iOS, bukan Web)
    if (!kIsWeb) {
      try {
        await _firebaseMessaging.subscribeToTopic('anime_updates');
        debugPrint('✅ Berhasil subscribe ke topik: anime_updates');
      } catch (e) {
        debugPrint('❌ Gagal subscribe ke topik: $e');
      }
    }

    // Setup Local Notifications untuk menampilkan pop-up saat aplikasi terbuka (Foreground)
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const InitializationSettings initializationSettings =
        InitializationSettings(android: initializationSettingsAndroid);

    await _localNotificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) {
          try {
            _handleNotificationPayload(
              jsonDecode(payload) as Map<String, dynamic>,
            );
          } catch (_) {}
        }
      },
    );

    if (!kIsWeb) {
      final androidImpl = _localNotificationsPlugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          'nimexx_channel_premium_v1',
          'Anime Updates',
          description: 'Notifikasi update episode anime terbaru',
          importance: Importance.max,
          playSound: true,
          sound: RawResourceAndroidNotificationSound('notification'),
        ),
      );
    }

    // Menerima notifikasi saat aplikasi di Foreground
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      debugPrint('Got a message whilst in the foreground!');
      debugPrint('Message data: ${message.data}');

      if (message.notification != null) {
        debugPrint('Message also contained a notification: ${message.notification}');
        _showNotification(message);
      }
    });

    // Menerima notifikasi di Background
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

    // Menerima KLIK notifikasi saat aplikasi di background/ditutup
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      _handleNotificationClick(message);
    });

    // Menerima KLIK notifikasi saat aplikasi benar-benar mati (Terminated)
    FirebaseMessaging.instance.getInitialMessage().then((RemoteMessage? message) {
      if (message != null) {
        if (_isHomeReady && navigatorKey.currentState != null) {
          _handleNotificationClick(message);
        } else {
          _pendingPayload = Map<String, dynamic>.from(message.data);
        }
      }
    });
  }

  static void _handleNotificationClick(RemoteMessage message) {
    _handleNotificationPayload(message.data);
  }

  static void _handleNotificationPayload(Map<String, dynamic> data) {
    final type = data['type'];
    if (type == 'new_episode' ||
        data.containsKey('animeEndpoint') ||
        data.containsKey('endpoint')) {
      final rawEndpoint = (data['animeEndpoint'] ?? data['endpoint'])?.toString().trim() ?? '';
      // Reject malformed/control-char or overly long slugs from untrusted push payloads.
      if (rawEndpoint.isNotEmpty &&
          rawEndpoint.length <= 160 &&
          !rawEndpoint.contains(RegExp(r'[\s\r\n]'))) {
        navigatorKey.currentState?.push(
          MaterialPageRoute(
            builder: (_) => AnimeDetailPage(
              endpoint: rawEndpoint,
              title: data['animeTitle']?.toString(),
            ),
          ),
        );
      }
    }
  }

  static Future<void> _showNotification(RemoteMessage message) async {
    final Int64List vibrationPattern = Int64List.fromList([0, 1000, 500, 1000, 500, 1500]);

    final AndroidNotificationDetails androidPlatformChannelSpecifics =
        AndroidNotificationDetails(
      'nimexx_channel_premium_v1',
      'Anime Updates',
      channelDescription: 'Notifikasi update episode anime terbaru',
      importance: Importance.max,
      priority: Priority.high,
      sound: const RawResourceAndroidNotificationSound('notification'),
      playSound: true,
      enableVibration: true,
      vibrationPattern: vibrationPattern,
      color: Colors.amber,
    );
    final NotificationDetails platformChannelSpecifics =
        NotificationDetails(android: androidPlatformChannelSpecifics);

    // Encode message.data sebagai payload agar foreground tap bisa navigate
    String? payload;
    try {
      payload = jsonEncode(message.data);
    } catch (_) {}

    await _localNotificationsPlugin.show(
      id: message.hashCode,
      title: message.notification?.title,
      body: message.notification?.body,
      notificationDetails: platformChannelSpecifics,
      payload: payload,
    );
  }
}
