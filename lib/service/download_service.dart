import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'artwork_recovery_service.dart';
import 'device_platform_service.dart';

enum OfflineDownloadStatus { queued, downloading, paused, completed, failed }

class OfflineEpisodeItem {
  final String episodeId;
  final String episodeTitle;
  final String animeTitle;
  final String animeEndpoint;
  final String thumbUrl;
  final String quality;
  final String sourceUrl;
  final String filePath;
  final int bytesDownloaded;
  final int totalBytes;
  final OfflineDownloadStatus status;
  final int updatedAtMs;

  const OfflineEpisodeItem({
    required this.episodeId,
    required this.episodeTitle,
    required this.animeTitle,
    required this.animeEndpoint,
    required this.thumbUrl,
    required this.quality,
    required this.sourceUrl,
    required this.filePath,
    this.bytesDownloaded = 0,
    this.totalBytes = 0,
    this.status = OfflineDownloadStatus.queued,
    this.updatedAtMs = 0,
  });

  double get progress =>
      totalBytes > 0 ? (bytesDownloaded / totalBytes).clamp(0.0, 1.0) : 0.0;

  bool get isCompleted => status == OfflineDownloadStatus.completed;

  OfflineEpisodeItem copyWith({
    int? bytesDownloaded,
    int? totalBytes,
    OfflineDownloadStatus? status,
    int? updatedAtMs,
    String? filePath,
  }) {
    return OfflineEpisodeItem(
      episodeId: episodeId,
      episodeTitle: episodeTitle,
      animeTitle: animeTitle,
      animeEndpoint: animeEndpoint,
      thumbUrl: thumbUrl,
      quality: quality,
      sourceUrl: sourceUrl,
      filePath: filePath ?? this.filePath,
      bytesDownloaded: bytesDownloaded ?? this.bytesDownloaded,
      totalBytes: totalBytes ?? this.totalBytes,
      status: status ?? this.status,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }

  factory OfflineEpisodeItem.fromMap(Map<dynamic, dynamic> map) {
    final statusName = (map['status'] ?? 'queued').toString();
    final status = OfflineDownloadStatus.values.firstWhere(
      (s) => s.name == statusName,
      orElse: () => OfflineDownloadStatus.queued,
    );
    return OfflineEpisodeItem(
      episodeId: (map['episodeId'] ?? '').toString(),
      episodeTitle: (map['episodeTitle'] ?? '').toString(),
      animeTitle: (map['animeTitle'] ?? '').toString(),
      animeEndpoint: (map['animeEndpoint'] ?? '').toString(),
      thumbUrl: (map['thumbUrl'] ?? '').toString(),
      quality: (map['quality'] ?? '480p').toString(),
      sourceUrl: (map['sourceUrl'] ?? '').toString(),
      filePath: (map['filePath'] ?? '').toString(),
      bytesDownloaded: (map['bytesDownloaded'] is int)
          ? map['bytesDownloaded'] as int
          : int.tryParse((map['bytesDownloaded'] ?? 0).toString()) ?? 0,
      totalBytes: (map['totalBytes'] is int)
          ? map['totalBytes'] as int
          : int.tryParse((map['totalBytes'] ?? 0).toString()) ?? 0,
      status: status,
      updatedAtMs: (map['updatedAtMs'] is int)
          ? map['updatedAtMs'] as int
          : int.tryParse((map['updatedAtMs'] ?? 0).toString()) ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
        'episodeId': episodeId,
        'episodeTitle': episodeTitle,
        'animeTitle': animeTitle,
        'animeEndpoint': animeEndpoint,
        'thumbUrl': thumbUrl,
        'quality': quality,
        'sourceUrl': sourceUrl,
        'filePath': filePath,
        'bytesDownloaded': bytesDownloaded,
        'totalBytes': totalBytes,
        'status': status.name,
        'updatedAtMs': updatedAtMs,
      };
}

/// Manages in-app offline MP4 downloads with pause/resume/retry and local playback.
class DownloadService extends ChangeNotifier {
  DownloadService._() {
    _loadFromHive();
  }
  static final DownloadService instance = DownloadService._();

  static const String _hiveKey = 'offline_downloads_v1';
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  final Map<String, OfflineEpisodeItem> _items = {};
  final Map<String, http.Client> _activeClients = {};
  final Set<String> _pausedIds = {};
  final Set<String> _cancelledIds = {};

  Box? get _box => Hive.isBoxOpen('api_cache') ? Hive.box('api_cache') : null;

  List<OfflineEpisodeItem> get items {
    final list = _items.values.toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return list;
  }

  OfflineEpisodeItem? getItem(String episodeId) => _items[episodeId];

  String? getCompletedFileUri(String episodeId) {
    if (kIsWeb) return null;
    final item = _items[episodeId];
    if (item == null || !item.isCompleted || item.filePath.isEmpty) return null;
    try {
      final f = File(item.filePath);
      if (f.existsSync() && f.lengthSync() > 1024) {
        return f.uri.toString();
      }
    } catch (_) {}
    return null;
  }

  void _loadFromHive() {
    final raw = _box?.get(_hiveKey);
    if (raw is! List) return;
    for (final entry in raw) {
      if (entry is Map) {
        final item = OfflineEpisodeItem.fromMap(entry);
        if (item.episodeId.isNotEmpty) {
          // Recover stale downloading status after process restart
          _items[item.episodeId] =
              item.status == OfflineDownloadStatus.downloading
                  ? item.copyWith(status: OfflineDownloadStatus.paused)
                  : item;
        }
      }
    }
  }

  void _saveToHive() {
    try {
      _box?.put(_hiveKey, items.map((e) => e.toMap()).toList());
    } catch (_) {}
  }

  Future<String> _resolveDownloadPath(String episodeId, String quality) async {
    final base = await DevicePlatformService.instance.getAppStorageDir() ??
        Directory.systemTemp.path;
    final dir = Directory('$base/nimexx_offline');
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    final safeId = episodeId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return '${dir.path}/${safeId}_$quality.mp4';
  }

  Future<void> startDownload({
    required String episodeId,
    required String episodeTitle,
    required String animeTitle,
    required String animeEndpoint,
    required String thumbUrl,
    required String quality,
    required String sourceUrl,
  }) async {
    if (kIsWeb) return;
    final safeUrl = sourceUrl.trim();
    if (!safeUrl.startsWith('http://') && !safeUrl.startsWith('https://')) {
      return;
    }

    _pausedIds.remove(episodeId);
    _cancelledIds.remove(episodeId);
    final filePath = await _resolveDownloadPath(episodeId, quality);
    final partFile = File('$filePath.part');
    int existingBytes = 0;
    if (partFile.existsSync()) {
      existingBytes = partFile.lengthSync();
    }

    final safeThumb =
        ArtworkRecoveryService.extractCanonicalSourceUrl(thumbUrl);
    final initial = OfflineEpisodeItem(
      episodeId: episodeId,
      episodeTitle: episodeTitle,
      animeTitle: animeTitle,
      animeEndpoint: animeEndpoint,
      thumbUrl: safeThumb,
      quality: quality,
      sourceUrl: safeUrl,
      filePath: filePath,
      bytesDownloaded: existingBytes,
      totalBytes: _items[episodeId]?.totalBytes ?? 0,
      status: OfflineDownloadStatus.downloading,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _items[episodeId] = initial;
    _saveToHive();
    notifyListeners();

    unawaited(_runDownloadWorker(initial));
  }

  Future<void> _runDownloadWorker(OfflineEpisodeItem seed) async {
    final epId = seed.episodeId;
    final client = http.Client();
    _activeClients[epId]?.close();
    _activeClients[epId] = client;

    IOSink? sink;
    try {
      final partFile = File('${seed.filePath}.part');
      int downloaded = partFile.existsSync() ? partFile.lengthSync() : 0;

      final request = http.Request('GET', Uri.parse(seed.sourceUrl));
      request.headers['User-Agent'] = _userAgent;
      if (downloaded > 0) {
        request.headers['Range'] = 'bytes=$downloaded-';
      }

      final response = await client.send(request);
      if (response.statusCode != 200 && response.statusCode != 206) {
        throw Exception('HTTP ${response.statusCode}');
      }

      // If server ignored Range and returned 200 full file, truncate .part first.
      final bool appending = response.statusCode == 206 && downloaded > 0;
      if (!appending) {
        downloaded = 0;
      }
      final contentLen = response.contentLength ?? 0;
      final totalBytes = appending
          ? downloaded + contentLen
          : (contentLen > 0 ? contentLen : seed.totalBytes);

      final fileSink = partFile.openWrite(
        mode: appending ? FileMode.append : FileMode.write,
      );
      sink = fileSink;

      int lastNotifyMs = 0;
      int lastNotifPct = -1;
      await for (final chunk in response.stream) {
        if (_pausedIds.contains(epId)) {
          await fileSink.flush();
          await fileSink.close();
          sink = null;
          _items[epId] = (_items[epId] ?? seed).copyWith(
            bytesDownloaded: downloaded,
            totalBytes: totalBytes,
            status: OfflineDownloadStatus.paused,
            updatedAtMs: DateTime.now().millisecondsSinceEpoch,
          );
          _saveToHive();
          notifyListeners();
          unawaited(_cancelDownloadNotification(epId));
          return;
        }
        fileSink.add(chunk);
        downloaded += chunk.length;

        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - lastNotifyMs >= 350) {
          lastNotifyMs = now;
          _items[epId] = (_items[epId] ?? seed).copyWith(
            bytesDownloaded: downloaded,
            totalBytes: totalBytes,
            status: OfflineDownloadStatus.downloading,
            updatedAtMs: now,
          );
          notifyListeners();

          final pct = totalBytes > 0
              ? ((downloaded / totalBytes) * 100).round().clamp(0, 100)
              : -1;
          if (pct != lastNotifPct) {
            lastNotifPct = pct;
            unawaited(
              _showDownloadProgressNotification(
                seed,
                progressPct: pct >= 0 ? pct : 0,
                indeterminate: pct < 0,
              ),
            );
          }
        }
      }

      await fileSink.flush();
      await fileSink.close();
      sink = null;

      final finalFile = File(seed.filePath);
      if (finalFile.existsSync()) await finalFile.delete();
      await partFile.rename(seed.filePath);

      _items[epId] = (_items[epId] ?? seed).copyWith(
        bytesDownloaded: downloaded,
        totalBytes: totalBytes > 0 ? totalBytes : downloaded,
        status: OfflineDownloadStatus.completed,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      _saveToHive();
      notifyListeners();
      unawaited(_showDownloadCompleteNotification(seed, success: true));
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      if (_cancelledIds.remove(epId)) {
        _items.remove(epId);
        unawaited(_cancelDownloadNotification(epId));
        _saveToHive();
        notifyListeners();
        return;
      }
      if (_pausedIds.contains(epId)) {
        _items[epId] = (_items[epId] ?? seed).copyWith(
          status: OfflineDownloadStatus.paused,
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        );
        unawaited(_cancelDownloadNotification(epId));
      } else {
        _items[epId] = (_items[epId] ?? seed).copyWith(
          status: OfflineDownloadStatus.failed,
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        );
        unawaited(_showDownloadCompleteNotification(seed, success: false));
      }
      _saveToHive();
      notifyListeners();
    } finally {
      _cancelledIds.remove(epId);
      _activeClients.remove(epId)?.close();
    }
  }

  static const String _downloadChannelId = 'nimexx_channel_download_v1';
  static final FlutterLocalNotificationsPlugin _notifPlugin =
      FlutterLocalNotificationsPlugin();
  static bool _downloadChannelCreated = false;

  int _notifIdFor(String episodeId) => 880000 + (episodeId.hashCode.abs() % 100000);

  Future<void> _ensureDownloadChannel() async {
    if (kIsWeb || _downloadChannelCreated) return;
    _downloadChannelCreated = true;
    try {
      final androidImpl = _notifPlugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          _downloadChannelId,
          'Unduhan Offline',
          description: 'Progres pengunduhan episode offline Nimexx',
          importance: Importance.low,
          playSound: false,
        ),
      );
    } catch (_) {}
  }

  Future<void> _showDownloadProgressNotification(
    OfflineEpisodeItem item, {
    required int progressPct,
    required bool indeterminate,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await _ensureDownloadChannel();
    try {
      final title = item.animeTitle.isNotEmpty
          ? '${item.animeTitle} (${item.quality.toUpperCase()})'
          : 'Mengunduh Episode';
      final body = indeterminate
          ? '${item.episodeTitle} • Memulai...'
          : '${item.episodeTitle} • $progressPct%';
      await _notifPlugin.show(
        id: _notifIdFor(item.episodeId),
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _downloadChannelId,
            'Unduhan Offline',
            icon: '@drawable/ic_notification',
            importance: Importance.low,
            priority: Priority.low,
            onlyAlertOnce: true,
            ongoing: true,
            showProgress: true,
            maxProgress: 100,
            progress: progressPct,
            indeterminate: indeterminate,
          ),
        ),
      );
    } catch (_) {}
  }

  Future<void> _showDownloadCompleteNotification(
    OfflineEpisodeItem item, {
    required bool success,
  }) async {
    if (kIsWeb) return;
    await _ensureDownloadChannel();
    try {
      await _notifPlugin.show(
        id: _notifIdFor(item.episodeId),
        title: success ? 'Unduhan Selesai' : 'Unduhan Gagal',
        body: success
            ? '${item.animeTitle} - ${item.episodeTitle} siap ditonton offline.'
            : 'Gagal mengunduh ${item.episodeTitle}. Ketuk Coba Lagi di Koleksi.',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _downloadChannelId,
            'Unduhan Offline',
            icon: '@drawable/ic_notification',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            autoCancel: true,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: false,
            presentSound: true,
          ),
        ),
      );
    } catch (_) {}
  }

  Future<void> _cancelDownloadNotification(String episodeId) async {
    if (kIsWeb) return;
    try {
      await _notifPlugin.cancel(id: _notifIdFor(episodeId));
    } catch (_) {}
  }

  void pauseDownload(String episodeId) {
    _pausedIds.add(episodeId);
    _activeClients.remove(episodeId)?.close();
    unawaited(_cancelDownloadNotification(episodeId));
    final cur = _items[episodeId];
    if (cur != null &&
        (cur.status == OfflineDownloadStatus.downloading ||
            cur.status == OfflineDownloadStatus.queued)) {
      _items[episodeId] = cur.copyWith(
        status: OfflineDownloadStatus.paused,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      _saveToHive();
      notifyListeners();
    }
  }

  /// Cancels an active or paused download and removes any partial/completed files.
  Future<void> cancelDownload(String episodeId) => deleteDownload(episodeId);

  Future<void> resumeDownload(String episodeId) async {
    final cur = _items[episodeId];
    if (cur == null) return;
    await startDownload(
      episodeId: cur.episodeId,
      episodeTitle: cur.episodeTitle,
      animeTitle: cur.animeTitle,
      animeEndpoint: cur.animeEndpoint,
      thumbUrl: cur.thumbUrl,
      quality: cur.quality,
      sourceUrl: cur.sourceUrl,
    );
  }

  Future<void> deleteDownload(String episodeId) async {
    _cancelledIds.add(episodeId);
    _pausedIds.remove(episodeId);
    _activeClients.remove(episodeId)?.close();
    unawaited(_cancelDownloadNotification(episodeId));
    final item = _items.remove(episodeId);
    if (item != null && item.filePath.isNotEmpty) {
      try {
        final f = File(item.filePath);
        if (f.existsSync()) await f.delete();
        final part = File('${item.filePath}.part');
        if (part.existsSync()) await part.delete();
      } catch (_) {}
    }
    _saveToHive();
    notifyListeners();
  }
}
