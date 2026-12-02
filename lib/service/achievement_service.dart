import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

class NimexxBadge {
  final String id;
  final String title;
  final String description;
  final IconData icon;
  final Color color;
  final bool unlocked;

  const NimexxBadge({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.color,
    required this.unlocked,
  });
}

/// Evaluates community achievement badges and daily watch streak locally.
class AchievementService {
  AchievementService._();
  static final AchievementService instance = AchievementService._();

  static const String _streakDaysKey = 'watch_streak_days_v1';
  static const String _streakLastDayKey = 'watch_streak_last_day_v1';

  Box? get _box => Hive.isBoxOpen('api_cache') ? Hive.box('api_cache') : null;

  int get watchStreakDays => _box?.get(_streakDaysKey, defaultValue: 1) as int? ?? 1;

  /// Records today's watch activity and increments consecutive daily streak.
  Future<int> recordWatchToday() async {
    final now = DateTime.now();
    final todayKey = '${now.year}-${now.month}-${now.day}';
    final last = _box?.get(_streakLastDayKey)?.toString() ?? '';
    if (last == todayKey) return watchStreakDays;

    final yesterday = now.subtract(const Duration(days: 1));
    final yKey = '${yesterday.year}-${yesterday.month}-${yesterday.day}';
    final nextStreak = (last == yKey) ? (watchStreakDays + 1) : 1;

    await _box?.put(_streakLastDayKey, todayKey);
    await _box?.put(_streakDaysKey, nextStreak);
    return nextStreak;
  }

  List<NimexxBadge> evaluateBadges({
    required int totalEpisodes,
    required int totalFavorites,
    required int totalComments,
    required int streakDays,
  }) {
    return [
      NimexxBadge(
        id: 'marathon_10',
        title: 'Maraton 10 Ep',
        description: 'Tonton minimal 10 episode anime.',
        icon: Icons.bolt_rounded,
        color: const Color(0xFFF59E0B),
        unlocked: totalEpisodes >= 10,
      ),
      NimexxBadge(
        id: 'otaku_50',
        title: 'Veteran 50 Ep',
        description: 'Tonton minimal 50 episode anime.',
        icon: Icons.local_fire_department_rounded,
        color: const Color(0xFFE54B3C),
        unlocked: totalEpisodes >= 50,
      ),
      NimexxBadge(
        id: 'collector_10',
        title: 'Kolektor Anime',
        description: 'Simpan minimal 10 anime di Watchlist/Favorit.',
        icon: Icons.collections_bookmark_rounded,
        color: const Color(0xFF34D399),
        unlocked: totalFavorites >= 10,
      ),
      NimexxBadge(
        id: 'commentator',
        title: 'Komandan Komentar',
        description: 'Aktif berdiskusi (minimal 5 komentar).',
        icon: Icons.forum_rounded,
        color: const Color(0xFF60A5FA),
        unlocked: totalComments >= 5,
      ),
      NimexxBadge(
        id: 'streak_3',
        title: 'Streak Harian',
        description: 'Menonton 3 hari berturut-turut.',
        icon: Icons.whatshot_rounded,
        color: const Color(0xFFA78BFA),
        unlocked: streakDays >= 3,
      ),
    ];
  }
}
