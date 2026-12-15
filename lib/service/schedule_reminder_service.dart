import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hive/hive.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../model/ongoing_anime.dart';
import '../model/release_schedule.dart';
import 'anime_service.dart';
import 'device_platform_service.dart';
import 'favorite_service.dart';

/// Synchronizes today's airing favorite anime with the Android Home Screen Widget
/// and manages personal release reminder alerts (including offline weekly iOS alerts).
class ScheduleReminderService {
  ScheduleReminderService._();
  static final ScheduleReminderService instance = ScheduleReminderService._();

  static const String _reminderEnabledKey = 'pref_release_reminder_v1';
  static const String _notifiedTodayKey = 'pref_release_notified_day_v1';
  static const String _seenOngoingEpsKey = 'pref_last_seen_ongoing_eps_v1';
  static const int _weeklyReminderBaseId = 8800;
  static bool _tzInitialized = false;
  Timer? _debouncedSyncTimer;

  /// Debounces favorite-toggle reschedules so rapid taps avoid redundant HTTP calls.
  void scheduleDebouncedSync({Duration delay = const Duration(milliseconds: 1500)}) {
    if (kIsWeb) return;
    _debouncedSyncTimer?.cancel();
    _debouncedSyncTimer = Timer(delay, () {
      _debouncedSyncTimer = null;
      unawaited(syncTodayWidgetAndReminders());
    });
  }

  /// Rejects OngoingAnime fallback metadata (e.g. view counts / "Sub Indo") so
  /// checkOngoingUpdatesAndNotify only reacts to real episode labels.
  @visibleForTesting
  static bool isEpisodeLabelValid(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower.isEmpty) return false;
    if (lower.contains('views') ||
        lower.contains('terpopuler') ||
        lower == 'sub indo' ||
        lower == 'unknown') {
      return false;
    }
    return RegExp(r'\d').hasMatch(lower);
  }

  Box? get _box => Hive.isBoxOpen('api_cache') ? Hive.box('api_cache') : null;

  bool get isReminderEnabled =>
      _box?.get(_reminderEnabledKey, defaultValue: true) == true;

  Future<void> setReminderEnabled(bool enabled) async {
    await _box?.put(_reminderEnabledKey, enabled);
    if (!enabled) {
      await cancelWeeklyFavoriteReminders();
    }
  }

  static void _ensureTimeZonesInitialized() {
    if (_tzInitialized) return;
    tz_data.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }
    _tzInitialized = true;
  }

  /// Maps an Indonesian weekday label (e.g. "Senin") to Dart's weekday (1..7).
  @visibleForTesting
  static int? weekdayFromIndonesian(String rawDay) {
    final lower = rawDay.trim().toLowerCase();
    const mapping = <String, int>{
      'senin': DateTime.monday,
      'selasa': DateTime.tuesday,
      'rabu': DateTime.wednesday,
      'kamis': DateTime.thursday,
      'jumat': DateTime.friday,
      'sabtu': DateTime.saturday,
      'minggu': DateTime.sunday,
    };
    for (final entry in mapping.entries) {
      if (lower.contains(entry.key)) return entry.value;
    }
    return null;
  }

  /// Computes the next future local [tz.TZDateTime] for [weekday] at [hour]:[minute].
  @visibleForTesting
  static tz.TZDateTime nextWeekdayDateTime(
    int weekday, {
    int hour = 9,
    int minute = 0,
    tz.TZDateTime? from,
  }) {
    _ensureTimeZonesInitialized();
    final now = from ?? tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    while (scheduled.weekday != weekday || !scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  Future<void> cancelWeeklyFavoriteReminders({
    FlutterLocalNotificationsPlugin? pluginOverride,
  }) async {
    if (kIsWeb) return;
    final plugin = pluginOverride ?? FlutterLocalNotificationsPlugin();
    for (var weekday = DateTime.monday; weekday <= DateTime.sunday; weekday++) {
      try {
        await plugin.cancel(id: _weeklyReminderBaseId + weekday);
      } catch (_) {}
    }
  }

  static String _normalizeSlug(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'^/+|/+$'), '');

  /// Schedules up to 7 recurring weekly local notifications (one per airing weekday
  /// matching the user's favorites) so iOS alerts fire even when force-closed/offline.
  Future<int> scheduleWeeklyFavoriteReminders({
    required List<ReleaseSchedule> schedule,
    required Set<String> favoriteSlugs,
    FlutterLocalNotificationsPlugin? pluginOverride,
  }) async {
    if (kIsWeb) return 0;
    await cancelWeeklyFavoriteReminders(pluginOverride: pluginOverride);
    final normalizedFavs = favoriteSlugs
        .map(_normalizeSlug)
        .where((s) => s.isNotEmpty)
        .toSet();
    if (!isReminderEnabled || normalizedFavs.isEmpty) return 0;

    final byWeekday = <int, List<String>>{};
    for (final item in schedule) {
      final weekday = weekdayFromIndonesian(item.updatedDay);
      if (weekday == null) continue;
      final slug = _normalizeSlug(item.endpoint);
      final title = item.title.trim();
      if (title.isEmpty || !normalizedFavs.contains(slug)) continue;
      byWeekday.putIfAbsent(weekday, () => <String>[]).add(title);
    }

    if (byWeekday.isEmpty) return 0;
    final plugin = pluginOverride ?? FlutterLocalNotificationsPlugin();
    var scheduledCount = 0;

    for (final entry in byWeekday.entries) {
      final nextDate = nextWeekdayDateTime(entry.key);
      final titles = entry.value.take(3).join(', ');
      try {
        await plugin.zonedSchedule(
          id: _weeklyReminderBaseId + entry.key,
          title: 'Jadwal Anime Favoritmu Hari Ini!',
          body: titles,
          scheduledDate: nextDate,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              'nimexx_channel_premium_v1',
              'Anime Updates',
              icon: '@drawable/ic_notification',
              importance: Importance.high,
              priority: Priority.high,
            ),
            iOS: DarwinNotificationDetails(
              presentAlert: true,
              presentBadge: true,
              presentSound: true,
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          payload: jsonEncode({
            'type': 'schedule_reminder',
            'openRoute': '/schedule',
          }),
        );
        scheduledCount++;
      } catch (_) {}
    }
    return scheduledCount;
  }

  /// Checks `/ongoing` for newer episode labels compared to the Hive baseline
  /// and notifies the user locally (used by iOS BGAppRefreshTask & foreground sync).
  ///
  /// Local alert `7702` is emitted only on iOS (since Android already receives
  /// real-time FCM push notifications on `anime_updates`).
  Future<List<String>> checkOngoingUpdatesAndNotify({
    FlutterLocalNotificationsPlugin? pluginOverride,
    List<OngoingAnime>? ongoingOverride,
    List<Map<String, dynamic>>? favoritesOverride,
  }) async {
    if (kIsWeb || !isReminderEnabled) return const [];
    final bool emitLocalAlert =
        defaultTargetPlatform == TargetPlatform.iOS || pluginOverride != null;
    try {
      final List<OngoingAnime> ongoing;
      final List<Map<String, dynamic>> favorites;
      if (ongoingOverride != null && favoritesOverride != null) {
        ongoing = ongoingOverride;
        favorites = favoritesOverride;
      } else {
        ongoing = ongoingOverride ?? await AnimeService().fetchOngoingAnime();
        favorites = favoritesOverride ?? await FavoriteService.getFavorites();
      }
      final favSlugs = favorites
          .map((e) => _normalizeSlug((e['endpoint'] ?? '').toString()))
          .where((s) => s.isNotEmpty)
          .toSet();

      final rawCached = _box?.get(_seenOngoingEpsKey);
      final previousMap = <String, String>{};
      if (rawCached is Map) {
        rawCached.forEach((k, v) {
          if (k != null && v != null) {
            previousMap[_normalizeSlug(k.toString())] = v.toString();
          }
        });
      }

      final updatedMap = Map<String, String>.from(previousMap);
      final newReleases = <({String title, String endpoint, String episode})>[];

      for (final item in ongoing) {
        final slug = _normalizeSlug(item.endpoint);
        final title = item.title.trim();
        final ep = item.totalEpisode.trim();
        if (slug.isEmpty || title.isEmpty || !isEpisodeLabelValid(ep)) continue;

        final prevEp = previousMap[slug];
        updatedMap[slug] = ep;
        if (previousMap.isNotEmpty && prevEp != null && prevEp != ep) {
          if (favSlugs.isEmpty || favSlugs.contains(slug)) {
            newReleases.add((title: title, endpoint: slug, episode: ep));
          }
        }
      }

      await _box?.put(_seenOngoingEpsKey, updatedMap);
      if (!emitLocalAlert || newReleases.isEmpty) return const [];

      final first = newReleases.first;
      final plugin = pluginOverride ?? FlutterLocalNotificationsPlugin();
      await plugin.show(
        id: 7702,
        title: newReleases.length == 1
            ? '${first.title} ${first.episode} Rilis!'
            : '${newReleases.length} Anime Baru Rilis!',
        body: newReleases
            .take(3)
            .map((e) => '${e.title} (${e.episode})')
            .join(', '),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'nimexx_channel_premium_v1',
            'Anime Updates',
            icon: '@drawable/ic_notification',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: jsonEncode({
          'type': 'anime_update',
          'endpoint': first.endpoint,
        }),
      );
      return newReleases.map((e) => e.title).toList();
    } catch (_) {
      return const [];
    }
  }

  static String indonesianWeekday(DateTime now) {
    const days = [
      'Senin',
      'Selasa',
      'Rabu',
      'Kamis',
      'Jumat',
      'Sabtu',
      'Minggu',
    ];
    return days[(now.weekday - 1).clamp(0, 6)];
  }

  /// Fetches schedule + user favorites, updates the Android Home Screen Widget,
  /// and triggers a local notification once per day if any favorite airs today.
  Future<List<String>> syncTodayWidgetAndReminders() async {
    if (kIsWeb) return const [];
    try {
      final todayName = indonesianWeekday(DateTime.now()).toLowerCase();
      final schedule = await AnimeService().fetchSchedule();
      final favorites = await FavoriteService.getFavorites();
      final favSlugs = favorites
          .map((e) => _normalizeSlug((e['endpoint'] ?? '').toString()))
          .where((s) => s.isNotEmpty)
          .toSet();

      final todayAll = <String>[];
      final todayFavs = <String>[];

      for (final item in schedule) {
        final dayStr = item.updatedDay.toLowerCase();
        if (!dayStr.contains(todayName)) continue;
        final title = item.title.trim();
        final slug = _normalizeSlug(item.endpoint);
        if (title.isEmpty) continue;
        todayAll.add(title);
        if (favSlugs.contains(slug)) {
          todayFavs.add(title);
        }
      }

      final displayList = todayFavs.isNotEmpty ? todayFavs : todayAll.take(4).toList();
      final widgetTitle = todayFavs.isNotEmpty
          ? 'Nimexx • Tayang Hari Ini (${todayFavs.length} Favorit)'
          : 'Nimexx • Jadwal ${indonesianWeekday(DateTime.now())}';
      final widgetBody = displayList.isNotEmpty
          ? displayList.take(4).map((t) => '• $t').join('\n')
          : 'Belum ada rilisan terjadwal hari ini.';

      await DevicePlatformService.instance.updateScheduleWidget(
        title: widgetTitle,
        body: widgetBody,
      );

      await scheduleWeeklyFavoriteReminders(
        schedule: schedule,
        favoriteSlugs: favSlugs,
      );

      // Seed or check /ongoing baseline immediately so the first iOS background
      // wake can alert right away when a new episode drops.
      await checkOngoingUpdatesAndNotify(favoritesOverride: favorites);

      if (isReminderEnabled && todayFavs.isNotEmpty) {
        final now = DateTime.now();
        final todayKey = '${now.year}-${now.month}-${now.day}';
        if (_box?.get(_notifiedTodayKey) != todayKey) {
          await _box?.put(_notifiedTodayKey, todayKey);
          final plugin = FlutterLocalNotificationsPlugin();
          await plugin.show(
            id: 7701,
            title: 'Anime Favoritmu Tayang Hari Ini!',
            body: todayFavs.take(3).join(', '),
            notificationDetails: const NotificationDetails(
              android: AndroidNotificationDetails(
                'nimexx_channel_premium_v1',
                'Anime Updates',
                icon: '@drawable/ic_notification',
                importance: Importance.high,
                priority: Priority.high,
              ),
              iOS: DarwinNotificationDetails(
                presentAlert: true,
                presentBadge: true,
                presentSound: true,
              ),
            ),
            payload: jsonEncode({
              'type': 'schedule_reminder',
              'openRoute': '/schedule',
            }),
          );
        }
      }
      return displayList;
    } catch (_) {
      return const [];
    }
  }
}
