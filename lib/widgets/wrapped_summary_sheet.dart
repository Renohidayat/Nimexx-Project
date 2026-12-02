import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../service/achievement_service.dart';
import '../theme/nimexx_theme.dart';

/// Displays the shareable Nimexx Wrapped summary card and unlocked achievement badges.
Future<void> showNimexxWrappedDialog(
  BuildContext context, {
  required String displayName,
  required int totalEpisodes,
  required int totalFavorites,
  required int totalComments,
  required List<Map<String, dynamic>> topFavorites,
}) {
  final streak = AchievementService.instance.watchStreakDays;
  final badges = AchievementService.instance.evaluateBadges(
    totalEpisodes: totalEpisodes,
    totalFavorites: totalFavorites,
    totalComments: totalComments,
    streakDays: streak,
  );
  final hoursWatched = ((totalEpisodes * 24) / 60).toStringAsFixed(1);

  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: NimexxColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_awesome_rounded,
                      color: NimexxColors.accentBright),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Nimexx Wrapped • $displayName',
                      style: NimexxTypography.subtitle(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF1F2436), Color(0xFF141824)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: NimexxColors.accentBright.withValues(alpha: 0.45)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _statItem('$totalEpisodes Ep', 'Ditonton'),
                        _statItem('$hoursWatched Jam', 'Estimasi Waktu'),
                        _statItem('$streak Hari', 'Watch Streak'),
                      ],
                    ),
                    if (topFavorites.isNotEmpty) ...[
                      const Divider(height: 22),
                      Text(
                        'Top ${topFavorites.take(5).length} Anime Favorit:',
                        style: NimexxTypography.caption(
                          color: NimexxColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (int i = 0; i < topFavorites.take(5).length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            '#${i + 1} ${topFavorites[i]['title'] ?? '-'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NimexxTypography.body(
                              color: NimexxColors.textPrimary,
                            ).copyWith(fontSize: 12.5),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text('Lencana Prestasi', style: NimexxTypography.label()),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: badges.map((b) {
                  return Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: b.unlocked
                          ? b.color.withValues(alpha: 0.16)
                          : NimexxColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: b.unlocked
                            ? b.color.withValues(alpha: 0.7)
                            : NimexxColors.borderSubtle,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          b.icon,
                          size: 14,
                          color: b.unlocked ? b.color : NimexxColors.textMuted,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          b.title,
                          style: TextStyle(
                            color: b.unlocked
                                ? NimexxColors.textPrimary
                                : NimexxColors.textMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Tutup'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: () {
                      final topNames = topFavorites
                          .take(5)
                          .map((e) => '• ${e['title']}')
                          .join('\n');
                      SharePlus.instance.share(
                        ShareParams(
                          text:
                              '🎬 Nimexx Wrapped — $displayName\n📺 $totalEpisodes Episode ($hoursWatched Jam)\n🔥 Watch Streak: $streak Hari\n⭐ Top Favorit:\n$topNames',
                        ),
                      );
                    },
                    icon: const Icon(Icons.share_rounded, size: 16),
                    label: const Text('Bagikan'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: NimexxColors.accentBright,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _statItem(String val, String label) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        val,
        style: NimexxTypography.subtitle(color: NimexxColors.accentBright),
      ),
      Text(label, style: NimexxTypography.caption()),
    ],
  );
}
