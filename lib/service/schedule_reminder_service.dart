import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hive/hive.dart';
import 'anime_service.dart';
import 'device_platform_service.dart';
import 'favorite_service.dart';

/// Synchronizes today's airing favorite anime with the Android Home Screen Widget
/// and manages personal release reminder alerts.
class ScheduleReminderService {
  ScheduleReminderService._();
  static final ScheduleReminderService instance = ScheduleReminderService._();

  static const String _reminderEnabledKey = 'pref_release_reminder_v1';
  static const String _notifiedTodayKey = 'pref_release_notified_day_v1';

  Box? get _box => Hive.isBoxOpen('api_cache') ? Hive.box('api_cache') : null;

  bool get isReminderEnabled =>
      _box?.get(_reminderEnabledKey, defaultValue: true) == true;

  Future<void> setReminderEnabled(bool enabled) async {
    await _box?.put(_reminderEnabledKey, enabled);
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
      final results = await Future.wait([
        AnimeService().fetchSchedule(),
        FavoriteService.getFavorites(),
      ]);

      final schedule = results[0] as List<dynamic>;
      final favorites = results[1] as List<Map<String, dynamic>>;
      final favSlugs = favorites
          .map((e) => (e['endpoint'] ?? '').toString().trim().toLowerCase())
          .where((s) => s.isNotEmpty)
          .toSet();

      final todayAll = <String>[];
      final todayFavs = <String>[];

      for (final item in schedule) {
        final dayStr = item.updatedDay.toLowerCase();
        if (!dayStr.contains(todayName)) continue;
        final title = item.title.trim();
        final slug = item.endpoint.trim().toLowerCase();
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
