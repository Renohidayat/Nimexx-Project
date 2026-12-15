import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nimexx/model/ongoing_anime.dart';
import 'package:nimexx/service/app_lock_service.dart';
import 'package:nimexx/service/device_platform_service.dart';
import 'package:nimexx/service/schedule_reminder_service.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class _FakeLocalNotificationsPlugin implements FlutterLocalNotificationsPlugin {
  final List<({int id, String? title, String? body, String? payload})> calls =
      [];

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {
    calls.add((id: id, title: title, body: body, payload: payload));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ScheduleReminderService.weekdayFromIndonesian maps all Indonesian days', () {
    expect(ScheduleReminderService.weekdayFromIndonesian('Senin'), DateTime.monday);
    expect(ScheduleReminderService.weekdayFromIndonesian('Selasa'), DateTime.tuesday);
    expect(ScheduleReminderService.weekdayFromIndonesian('Rabu'), DateTime.wednesday);
    expect(ScheduleReminderService.weekdayFromIndonesian('Kamis'), DateTime.thursday);
    expect(ScheduleReminderService.weekdayFromIndonesian('Jumat'), DateTime.friday);
    expect(ScheduleReminderService.weekdayFromIndonesian('Sabtu'), DateTime.saturday);
    expect(ScheduleReminderService.weekdayFromIndonesian('Minggu'), DateTime.sunday);
    expect(ScheduleReminderService.weekdayFromIndonesian('Random'), isNull);
  });

  test('ScheduleReminderService.nextWeekdayDateTime schedules next future occurrence', () {
    tz_data.initializeTimeZones();
    final wib = tz.getLocation('Asia/Jakarta');
    // Monday 2026-12-14 10:00 WIB -> next Monday should be 2026-12-21 09:00
    final now = tz.TZDateTime(wib, 2026, 12, 14, 10, 0);
    final nextMonday = ScheduleReminderService.nextWeekdayDateTime(
      DateTime.monday,
      from: now,
    );
    expect(nextMonday.weekday, DateTime.monday);
    expect(nextMonday.isAfter(now), isTrue);
    expect(nextMonday.day, 21);
    expect(nextMonday.hour, 9);

    // Same Monday 08:00 WIB -> should schedule today 09:00
    final earlyNow = tz.TZDateTime(wib, 2026, 12, 14, 8, 0);
    final todayMonday = ScheduleReminderService.nextWeekdayDateTime(
      DateTime.monday,
      from: earlyNow,
    );
    expect(todayMonday.day, 14);
    expect(todayMonday.hour, 9);
  });

  test('checkOngoingUpdatesAndNotify seeds baseline and alerts on totalEpisode change', () async {
    final tmpDir = await Directory.systemTemp.createTemp('nimexx_notif_test_');
    Hive.init(tmpDir.path);
    final box = await Hive.openBox('api_cache');
    await box.delete('pref_last_seen_ongoing_eps_v1');

    final fakePlugin = _FakeLocalNotificationsPlugin();

    try {
      final favorites = [
        {'endpoint': '/solo-leveling/'},
      ];
      final initialOngoing = [
        OngoingAnime(
          title: 'Solo Leveling',
          thumb: '',
          endpoint: 'solo-leveling',
          totalEpisode: 'Ep 1',
          updatedOn: 'Senin',
        ),
      ];

      // First run seeds Hive baseline without spamming a notification.
      final first = await ScheduleReminderService.instance
          .checkOngoingUpdatesAndNotify(
        pluginOverride: fakePlugin,
        ongoingOverride: initialOngoing,
        favoritesOverride: favorites,
      );
      expect(first, isEmpty);
      expect(fakePlugin.calls, isEmpty);

      // Second run detects totalEpisode update (Ep 1 -> Ep 2) even with slashed favorite slug.
      final updatedOngoing = [
        OngoingAnime(
          title: 'Solo Leveling',
          thumb: '',
          endpoint: 'solo-leveling',
          totalEpisode: 'Ep 2',
          updatedOn: 'Senin',
        ),
      ];
      final second = await ScheduleReminderService.instance
          .checkOngoingUpdatesAndNotify(
        pluginOverride: fakePlugin,
        ongoingOverride: updatedOngoing,
        favoritesOverride: favorites,
      );
      expect(second, ['Solo Leveling']);
      expect(fakePlugin.calls.length, 1);
      expect(fakePlugin.calls.first.title, contains('Solo Leveling Ep 2'));
    } finally {
      await box.close();
      await tmpDir.delete(recursive: true);
    }
  });

  test('isEpisodeLabelValid rejects Views/Terpopuler/Sub Indo fallbacks', () {
    expect(ScheduleReminderService.isEpisodeLabelValid('Ep 12'), isTrue);
    expect(ScheduleReminderService.isEpisodeLabelValid('Episode 1'), isTrue);
    expect(ScheduleReminderService.isEpisodeLabelValid('24'), isTrue);
    expect(ScheduleReminderService.isEpisodeLabelValid('#1 Terpopuler • 132,167 Views'), isFalse);
    expect(ScheduleReminderService.isEpisodeLabelValid('132,167 Views'), isFalse);
    expect(ScheduleReminderService.isEpisodeLabelValid('Sub Indo'), isFalse);
    expect(ScheduleReminderService.isEpisodeLabelValid('Unknown'), isFalse);
    expect(ScheduleReminderService.isEpisodeLabelValid(''), isFalse);
  });

  test('DevicePlatformService dispatches lockscreen seek:<ms> actions cleanly', () async {
    Duration? received;
    DevicePlatformService.instance.onMediaSeekAction = (pos) => received = pos;
    try {
      const codec = StandardMethodCodec();
      final bytes = codec.encodeMethodCall(
        const MethodCall('onMediaAction', 'seek:42500'),
      );
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
        'com.rennv.nimexxv2/platform_utils',
        bytes,
        (_) {},
      );
      expect(received, const Duration(milliseconds: 42500));
    } finally {
      DevicePlatformService.instance.onMediaSeekAction = null;
    }
  });

  test('AppLockService suppresses auto-lock during system modal windows', () async {
    final tmpDir = await Directory.systemTemp.createTemp('nimexx_lock_test_');
    Hive.init(tmpDir.path);
    final box = await Hive.openBox('api_cache');
    try {
      final svc = AppLockService.instance;
      await svc.enableWithPin('1234', useBiometric: false);
      expect(svc.isLocked, isFalse);

      svc.suppressAutoLockFor(const Duration(minutes: 1));
      svc.lockSession();
      expect(svc.isLocked, isFalse);

      svc.clearLockSuppression();
      svc.lockSession();
      expect(svc.isLocked, isTrue);

      await svc.disableLock();
    } finally {
      await box.close();
      await tmpDir.delete(recursive: true);
    }
  });
}
