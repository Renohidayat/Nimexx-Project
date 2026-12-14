import 'package:flutter_test/flutter_test.dart';
import 'package:nimexx/service/schedule_reminder_service.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

void main() {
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
}
