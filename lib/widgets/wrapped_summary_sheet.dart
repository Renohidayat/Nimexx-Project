import 'package:flutter/material.dart';
import '../pages/nimexx_award_page.dart';
import '../service/achievement_service.dart';

/// Opens the full-screen animated Nimexx Award & Recap showcase.
Future<void> showNimexxWrappedDialog(
  BuildContext context, {
  required String displayName,
  required int totalEpisodes,
  required int totalFavorites,
  required int totalComments,
  required List<Map<String, dynamic>> topFavorites,
  String photoUrl = '',
  int userLevel = 1,
  String rankCode = 'E',
  List<Map<String, dynamic>> recentHistory = const [],
  int? year,
}) {
  return NimexxAwardPage.open(
    context,
    data: NimexxAwardData(
      displayName: displayName,
      photoUrl: photoUrl,
      userLevel: userLevel,
      rankCode: rankCode,
      totalEpisodes: totalEpisodes,
      totalFavorites: totalFavorites,
      totalComments: totalComments,
      streakDays: AchievementService.instance.watchStreakDays,
      year: year ?? DateTime.now().year,
      topFavorites: topFavorites,
      recentHistory: recentHistory,
    ),
  );
}
