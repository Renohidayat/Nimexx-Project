import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import '../service/achievement_service.dart';
import '../service/device_platform_service.dart';
import '../service/favorite_service.dart';
import '../service/history_service.dart';
import '../service/rank_service.dart';
import '../service/remote_config_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_anime_image.dart';
import '../widgets/user_avatar_widget.dart';

/// Structured payload powering the 7-slide YouTube Recap-inspired Nimexx Award story.
class NimexxAwardData {
  final String displayName;
  final String photoUrl;
  final int userLevel;
  final String rankCode;
  final int totalEpisodes;
  final int totalFavorites;
  final int totalComments;
  final int streakDays;
  final int year;
  final List<Map<String, dynamic>> topFavorites;
  final List<Map<String, dynamic>> recentHistory;

  const NimexxAwardData({
    required this.displayName,
    this.photoUrl = '',
    this.userLevel = 1,
    this.rankCode = 'E',
    required this.totalEpisodes,
    required this.totalFavorites,
    required this.totalComments,
    required this.streakDays,
    required this.year,
    this.topFavorites = const [],
    this.recentHistory = const [],
  });

  /// Uses recorded watch duration across history entries when available,
  /// otherwise estimates 24 minutes per watched episode.
  String get hoursWatched {
    int totalMs = 0;
    for (final item in recentHistory) {
      final pos = (item['lastPositionMs'] as num?)?.toInt() ?? 0;
      final dur = (item['durationMs'] as num?)?.toInt() ?? 0;
      if (pos > 0) {
        totalMs += pos;
      } else if (dur > 0) {
        totalMs += dur;
      }
    }
    if (totalMs >= 60000) {
      return (totalMs / 3600000).toStringAsFixed(1);
    }
    return ((totalEpisodes * 24) / 60).toStringAsFixed(1);
  }

  RankTier get rankTier => RankService.getRankForLevel(userLevel);

  List<NimexxBadge> get badges => AchievementService.instance.evaluateBadges(
        totalEpisodes: totalEpisodes,
        totalFavorites: totalFavorites,
        totalComments: totalComments,
        streakDays: streakDays,
      );

  /// Counts distinct anime titles/slugs watched or saved by the user.
  int get uniqueSeriesCount {
    final keys = <String>{};
    for (final fav in topFavorites) {
      final key = _seriesKey(
        (fav['title'] ?? '').toString(),
        (fav['endpoint'] ?? '').toString(),
      );
      if (key.isNotEmpty) keys.add(key);
    }
    for (final hist in recentHistory) {
      final key = _seriesKey(
        (hist['animeTitle'] ?? hist['title'] ?? '').toString(),
        (hist['animeEndpoint'] ?? hist['episodeId'] ?? '').toString(),
      );
      if (key.isNotEmpty) keys.add(key);
    }
    return keys.length;
  }

  /// Ranks user's top 5 anime by actual watch engagement + favorite status.
  List<Map<String, dynamic>> get showcaseFavorites {
    final Map<String, Map<String, dynamic>> aggregated = {};

    void mergeSeries({
      required String title,
      required String endpoint,
      required String thumb,
      required int watchedDelta,
      required int scoreDelta,
      List<String> genres = const [],
    }) {
      if (title.isEmpty) return;
      final key = _seriesKey(title, endpoint);
      if (key.isEmpty) return;

      final existing = aggregated[key];
      if (existing == null) {
        aggregated[key] = {
          'title': title,
          'thumb': thumb,
          'endpoint': endpoint,
          'watchedEpCount': watchedDelta,
          'score': scoreDelta,
          'genres': List<String>.from(genres),
        };
      } else {
        if ((existing['thumb'] as String).isEmpty && thumb.isNotEmpty) {
          existing['thumb'] = thumb;
        }
        if ((existing['endpoint'] as String).isEmpty && endpoint.isNotEmpty) {
          existing['endpoint'] = endpoint;
        }
        existing['watchedEpCount'] =
            (existing['watchedEpCount'] as int) + watchedDelta;
        existing['score'] = (existing['score'] as int) + scoreDelta;
        final existingGenres = existing['genres'] as List<String>;
        for (final g in genres) {
          if (g.isNotEmpty && !existingGenres.contains(g)) {
            existingGenres.add(g);
          }
        }
      }
    }

    for (int i = 0; i < recentHistory.length; i++) {
      final hist = recentHistory[i];
      final title =
          (hist['animeTitle'] ?? hist['title'] ?? '').toString().trim();
      final ep =
          (hist['animeEndpoint'] ?? hist['episodeId'] ?? '').toString().trim();
      final thumb = (hist['thumb'] ?? hist['thumbUrl'] ?? '').toString().trim();
      final genres = _extractGenres(hist);
      mergeSeries(
        title: title,
        endpoint: ep,
        thumb: thumb,
        watchedDelta: 1,
        scoreDelta: 4,
        genres: genres,
      );
    }

    for (int i = 0; i < topFavorites.length; i++) {
      final fav = topFavorites[i];
      final title = (fav['title'] ?? '').toString().trim();
      final ep = (fav['endpoint'] ?? '').toString().trim();
      final thumb = (fav['thumb'] ?? fav['thumbUrl'] ?? '').toString().trim();
      final progressEp = (fav['currentEp'] as num?)?.toInt() ?? 0;
      final status = (fav['watchStatus'] ?? '').toString();
      final statusBonus = status == 'completed' ? 5 : 3;
      mergeSeries(
        title: title,
        endpoint: ep,
        thumb: thumb,
        watchedDelta: progressEp > 0 ? progressEp : 0,
        scoreDelta: statusBonus + (progressEp.clamp(0, 12)),
        genres: _extractGenres(fav),
      );
    }

    final ranked = aggregated.values.toList()
      ..sort((a, b) => (b['score'] as int).compareTo(a['score'] as int));

    for (final item in ranked) {
      if ((item['watchedEpCount'] as int) == 0 && totalEpisodes > 0) {
        item['watchedEpCount'] = 1;
      }
    }
    return ranked.take(5).toList();
  }

  /// Buckets watch sessions into PAGI, SIANG, and MALAM from real timestamps.
  List<({String label, String period, String highlight, int count})>
      get dailyWatchMenu {
    int morning = 0;
    int afternoon = 0;
    int night = 0;

    for (final item in recentHistory) {
      final dt = _parseHistoryDate(item);
      if (dt == null) continue;
      final hour = dt.toLocal().hour;
      if (hour >= 5 && hour < 12) {
        morning++;
      } else if (hour >= 12 && hour < 18) {
        afternoon++;
      } else {
        night++;
      }
    }

    final totalDated = morning + afternoon + night;
    String describe(int count, String activeText, String emptyText) {
      if (totalDated == 0) {
        return totalEpisodes > 0 ? emptyText : 'Belum ada sesi tercatat';
      }
      if (count == 0) return 'Belum ada tontonan di jam ini';
      return '$count sesi: $activeText';
    }

    return [
      (
        label: morning >= afternoon && morning >= night && morning > 0
            ? 'Waktu favoritmu'
            : 'Paling fokus',
        period: 'PAGI',
        highlight: describe(
          morning,
          'Awali hari dengan episode baru',
          'Menikmati episode pembuka',
        ),
        count: morning,
      ),
      (
        label: afternoon >= morning && afternoon >= night && afternoon > 0
            ? 'Waktu favoritmu'
            : 'Paling eksploratif',
        period: 'SIANG',
        highlight: describe(
          afternoon,
          'Jelajah seri & rilisan baru',
          'Selingan episode di tengah hari',
        ),
        count: afternoon,
      ),
      (
        label: night >= morning && night >= afternoon && night > 0
            ? 'Waktu favoritmu'
            : 'Paling santai',
        period: 'MALAM',
        highlight: describe(
          night,
          'Maraton santai sebelum tidur',
          'Maraton anime di waktu santai',
        ),
        count: night,
      ),
    ];
  }

  /// Extracts ranked top genres from watch history and favorites metadata.
  List<({String name, int count})> get topGenres {
    final counts = <String, int>{};

    void addAllFrom(List<Map<String, dynamic>> items, int weight) {
      for (final item in items) {
        for (final g in _extractGenres(item)) {
          counts[g] = (counts[g] ?? 0) + weight;
        }
      }
    }

    addAllFrom(recentHistory, 2);
    addAllFrom(topFavorites, 3);

    final sorted = counts.entries
        .map((e) => (name: e.key, count: e.value))
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    return sorted.take(5).toList();
  }

  /// Builds real "Cerminan Dirimu" viewer persona strictly from user history/stats.
  ({String title, String subtitle, String habitTag}) get viewingPersona {
    final genres = topGenres;
    final menu = dailyWatchMenu;
    final topSlot = [...menu]..sort((a, b) => b.count.compareTo(a.count));
    final hasNightPeak =
        topSlot.first.period == 'MALAM' && topSlot.first.count > 0;

    if (totalEpisodes == 0 && totalFavorites == 0) {
      return (
        title: 'Pendatang Baru Nimexx',
        subtitle:
            'Mulai tonton episode pertamamu agar Nimexx bisa membaca kepribadian tontonanmu.',
        habitTag: 'Siap Memulai',
      );
    }

    if (genres.isNotEmpty) {
      final mainGenre = genres.first.name;
      final gLower = mainGenre.toLowerCase();
      if (gLower.contains('action') || gLower.contains('adventure')) {
        return (
          title: hasNightPeak ? 'Pejuang Aksi Malam' : 'Penakluk Shonen',
          subtitle:
              'Kamu paling sering menyelami cerita penuh aksi di genre $mainGenre lewat $totalEpisodes episode tontonan.',
          habitTag: mainGenre,
        );
      }
      if (gLower.contains('mystery') ||
          gLower.contains('thriller') ||
          gLower.contains('psych')) {
        return (
          title: 'Detektif Plot Twist',
          subtitle:
              'Selera utamamu tertuju pada ketegangan $mainGenre across $uniqueSeriesCount seri berbeda.',
          habitTag: mainGenre,
        );
      }
      if (gLower.contains('fantasy') || gLower.contains('isekai')) {
        return (
          title: 'Penjelajah Dunia Fantasi',
          subtitle:
              'Kamu betah mengikuti perjalanan dunia $mainGenre dan mengoleksi $totalFavorites judul favorit.',
          habitTag: mainGenre,
        );
      }
      return (
        title: 'Penggemar Sejati $mainGenre',
        subtitle:
            'Genre $mainGenre mendominasi riwayat tontonanmu tahun ini dengan $totalEpisodes episode.',
        habitTag: mainGenre,
      );
    }

    if (hasNightPeak && totalEpisodes >= 10) {
      return (
        title: 'Maratoner Larut Malam',
        subtitle:
            'Puncak waktu tontonmu terjadi di malam hari, menuntaskan $totalEpisodes episode lintas $uniqueSeriesCount seri.',
        habitTag: 'Sesi Malam',
      );
    }
    if (streakDays >= 3) {
      return (
        title: 'Penonton Konsisten',
        subtitle:
            'Kamu menjaga rekor $streakDays hari berturut-turut dan menuntaskan $totalEpisodes episode pilihan.',
        habitTag: 'Streak $streakDays Hari',
      );
    }
    if (totalFavorites >= 8) {
      return (
        title: 'Kurator Watchlist Andal',
        subtitle:
            'Kamu aktif mengurasi $totalFavorites seri ke daftar favorit untuk diikuti setiap musimnya.',
        habitTag: '$totalFavorites Favorit',
      );
    }
    if (totalComments >= 5) {
      return (
        title: 'Pengulas Aktif Komunitas',
        subtitle:
            'Selain menonton $totalEpisodes episode, kamu ikut meramaikan diskusi lewat $totalComments komentar.',
        habitTag: 'Aktif Diskusi',
      );
    }
    return (
      title: 'Penjelajah Anime Kasual',
      subtitle:
          'Kamu menikmati $uniqueSeriesCount judul anime pilihan dengan tempo santai sepanjang tahun $year.',
      habitTag: '${rankTier.badgeName} Lv.$userLevel',
    );
  }

  /// Derives calendar quarter/milestone tabs using real timestamps where available.
  List<({String monthBadge, String label, Color color, Map<String, dynamic>? item})>
      get calendarMilestones {
    const monthNames = [
      'JAN',
      'FEB',
      'MAR',
      'APR',
      'MEI',
      'JUN',
      'JUL',
      'AGU',
      'SEP',
      'OKT',
      'NOV',
      'DES',
    ];
    final source =
        recentHistory.isNotEmpty ? recentHistory : showcaseFavorites;

    String badgeFor(Map<String, dynamic>? item, String fallback) {
      if (item == null) return fallback;
      final dt = _parseHistoryDate(item);
      if (dt == null) return fallback;
      return monthNames[(dt.toLocal().month - 1).clamp(0, 11)];
    }

    final uniqueItems = <Map<String, dynamic>>[];
    final seenSeries = <String>{};
    for (final raw in source) {
      final t = (raw['animeTitle'] ?? raw['title'] ?? '').toString().trim();
      final e =
          (raw['animeEndpoint'] ?? raw['endpoint'] ?? '').toString().trim();
      final key = _seriesKey(t, e);
      if (key.isNotEmpty && seenSeries.add(key)) {
        uniqueItems.add(raw);
      }
      if (uniqueItems.length >= 4) break;
    }

    final firstItem = uniqueItems.isNotEmpty ? uniqueItems.first : null;
    final secondItem = uniqueItems.length > 1 ? uniqueItems[1] : firstItem;
    final thirdItem = uniqueItems.length > 2 ? uniqueItems[2] : secondItem;
    final fourthItem =
        uniqueItems.length > 3 ? uniqueItems[3] : (uniqueItems.isNotEmpty ? uniqueItems.last : null);

    return [
      (
        monthBadge: badgeFor(firstItem, 'SESI 1'),
        label: 'REKAMAN TERBARU',
        color: const Color(0xFFBAE6FD),
        item: firstItem,
      ),
      (
        monthBadge: badgeFor(secondItem, 'SESI 2'),
        label: 'MARATON FAVORIT',
        color: const Color(0xFFFEF08A),
        item: secondItem,
      ),
      (
        monthBadge: badgeFor(thirdItem, 'SESI 3'),
        label: 'MOMEN PILIHAN',
        color: const Color(0xFFFBCFE8),
        item: thirdItem,
      ),
      (
        monthBadge: badgeFor(fourthItem, 'SESI 4'),
        label: 'JEJAK AWAL TAHUN',
        color: const Color(0xFFFCA5A5),
        item: fourthItem,
      ),
    ];
  }

  /// Concise, link-first caption for social sharing without bloated metric dumps.
  String buildShareSummaryText({String? shareUrl}) {
    final url = (shareUrl ?? RemoteConfigService.shareAwardUrl).trim();
    final top = showcaseFavorites.firstOrNull?['title']?.toString().trim() ?? '';
    final topPart = top.isNotEmpty ? ', Anime #1: $top' : '';
    final targetLink =
        url.isNotEmpty ? ' Cek rekap anime kamu juga di Nimexx: $url' : '';
    return 'Nimexx Award $year ($displayName): $totalEpisodes episode ditonton$topPart. '
            'Tipe penontonku: ${viewingPersona.title}.$targetLink'
        .trim();
  }

  static String _seriesKey(String title, String endpoint) {
    final ep = endpoint.trim().toLowerCase();
    if (ep.isNotEmpty) return ep;
    return title.trim().toLowerCase();
  }

  static List<String> _extractGenres(Map<String, dynamic> item) {
    final raw = item['genres'];
    if (raw is List) {
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    if (raw is String && raw.trim().isNotEmpty) {
      return raw
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return const [];
  }

  static DateTime? _parseHistoryDate(Map<String, dynamic> item) {
    final val = item['watchedAt'] ??
        item['watchedAtMs'] ??
        item['timestamp'] ??
        item['savedAt'];
    if (val == null) return null;
    if (val is Timestamp) return val.toDate();
    if (val is int) return DateTime.fromMillisecondsSinceEpoch(val);
    if (val is DateTime) return val;
    if (val is String) return DateTime.tryParse(val);
    return null;
  }
}

/// Interactive Recap & Award Hero Banner Card inside ProfilePage.
/// Always accessible daily as "Rekap Live", and highlights Year-End Event mode
/// automatically during December-Jan 10 or via Remote Config `award_event_mode`.
class NimexxAwardBannerCard extends StatelessWidget {
  final int year;
  final bool isEventActive;
  final VoidCallback onOpenAward;

  const NimexxAwardBannerCard({
    super.key,
    required this.year,
    this.isEventActive = false,
    required this.onOpenAward,
  });

  @override
  Widget build(BuildContext context) {
    final digits = year.toString().split('');
    const digitColors = [
      Color(0xFFF4F5F7),
      Color(0xFFE54B3C),
      Color(0xFF2563EB),
      Color(0xFFFEF08A),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isEventActive
              ? const [Color(0xFFFF262F), Color(0xFFD92638), Color(0xFF991321)]
              : const [Color(0xFF23283A), Color(0xFF1A1E2B), Color(0xFF131620)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isEventActive ? Colors.black : NimexxColors.borderMedium,
          width: 1.4,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: isEventActive ? const Color(0xFFFEF08A) : NimexxColors.accent,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.black, width: 1.2),
            ),
            child: Text(
              isEventActive ? 'EDISI AKHIR TAHUN $year' : 'REKAP LIVE $year',
              style: GoogleFonts.oswald(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: isEventActive ? const Color(0xFF111827) : Colors.white,
                letterSpacing: 0.9,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (int i = 0; i < digits.length; i++)
                Transform.rotate(
                  angle: i.isEven ? -0.07 : 0.07,
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: 42,
                    height: 46,
                    decoration: BoxDecoration(
                      color: digitColors[i % digitColors.length],
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.black, width: 1.5),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black,
                          blurRadius: 0,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      digits[i],
                      style: GoogleFonts.oswald(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: (i == 0 || i == 3)
                            ? const Color(0xFF111827)
                            : Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            isEventActive
                ? 'Nimexx Award $year Sudah Hadir'
                : 'Nimexx Award & Recap',
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            isEventActive
                ? 'Rayakan perjalanan anime, persona, & lencana terbaikmu tahun ini'
                : 'Pantau statistik tonton, minat utama, & kartu rekapanmu kapan saja',
            textAlign: TextAlign.center,
            style: NimexxTypography.caption(
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onOpenAward,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF111827),
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 12),
                side: const BorderSide(color: Colors.black, width: 1.2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child: Text(
                isEventActive ? 'Buka Nimexx Award $year' : 'Lihat Rekap Live',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Year-End spotlight strip displayed on Home tab ONLY during December event window
/// (or when Remote Config `award_event_mode` is set to `'on'`).
class NimexxAwardHomeBanner extends StatefulWidget {
  final bool? forceShowEvent;
  final int? yearOverride;
  final VoidCallback? onOpenOverride;
  final EdgeInsetsGeometry padding;

  const NimexxAwardHomeBanner({
    super.key,
    this.forceShowEvent,
    this.yearOverride,
    this.onOpenOverride,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  @override
  State<NimexxAwardHomeBanner> createState() => _NimexxAwardHomeBannerState();
}

class _NimexxAwardHomeBannerState extends State<NimexxAwardHomeBanner> {
  bool _dismissed = false;
  bool _opening = false;

  int get _eventYear =>
      widget.yearOverride ?? RemoteConfigService.awardEventYear;

  bool get _isEventActive =>
      widget.forceShowEvent ?? RemoteConfigService.isAwardEventActive;

  String get _dismissKey => 'award_home_dismissed_$_eventYear';

  @override
  void initState() {
    super.initState();
    if (Hive.isBoxOpen('api_cache')) {
      _dismissed =
          Hive.box('api_cache').get(_dismissKey, defaultValue: false) == true;
    }
  }

  void _dismissForYear() {
    if (Hive.isBoxOpen('api_cache')) {
      Hive.box('api_cache').put(_dismissKey, true);
    }
    setState(() => _dismissed = true);
  }

  Future<void> _handleOpen() async {
    if (widget.onOpenOverride != null) {
      widget.onOpenOverride!();
      return;
    }
    if (_opening) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      Navigator.pushNamed(context, '/login');
      return;
    }
    setState(() => _opening = true);
    try {
      await NimexxAwardPage.openForUser(
        context,
        uid: user.uid,
        year: _eventYear,
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_isEventActive || _dismissed) {
      return const SizedBox.shrink();
    }

    final digits = _eventYear.toString().split('');
    const blockColors = [
      Color(0xFFF4F5F7),
      Color(0xFFE54B3C),
      Color(0xFF2563EB),
      Color(0xFFFEF08A),
    ];

    return Padding(
      padding: widget.padding,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFFFF262F), Color(0xFFD92638), Color(0xFF991321)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.black, width: 1.5),
          boxShadow: const [
            BoxShadow(color: Colors.black, blurRadius: 0, offset: Offset(0, 4)),
          ],
        ),
        child: Row(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (int i = 0; i < digits.length && i < 2; i++)
                      _miniBlock(digits[i], blockColors[i]),
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (int i = 2; i < digits.length && i < 4; i++)
                      _miniBlock(digits[i], blockColors[i]),
                  ],
                ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'NIMEXX AWARD $_eventYear',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.oswald(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                  Text(
                    'Edisi akhir tahun hadir! Cek persona & top animemu.',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white.withValues(alpha: 0.92),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: _opening ? null : _handleOpen,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF111827),
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                side: const BorderSide(color: Colors.black, width: 1.2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child: Text(
                _opening ? '...' : 'Buka',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Tutup pengingat Award',
              visualDensity: VisualDensity.compact,
              onPressed: _dismissForYear,
              icon: const Icon(
                Icons.close_rounded,
                color: Colors.white,
                size: 18,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniBlock(String digit, Color bg) {
    final isDarkText = bg == const Color(0xFFF4F5F7) ||
        bg == const Color(0xFFFEF08A);
    return Container(
      width: 21,
      height: 21,
      margin: const EdgeInsets.symmetric(horizontal: 1.5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: Colors.black, width: 1.1),
      ),
      child: Text(
        digit,
        style: GoogleFonts.oswald(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: isDarkText ? const Color(0xFF111827) : Colors.white,
          height: 1.0,
        ),
      ),
    );
  }
}

/// Full-screen 7-slide interactive story experience for Nimexx Award & Recap.
class NimexxAwardPage extends StatefulWidget {
  final NimexxAwardData data;
  final bool autoAdvance;
  final bool enableAudio;

  const NimexxAwardPage({
    super.key,
    required this.data,
    this.autoAdvance = true,
    this.enableAudio = true,
  });

  static Future<void> open(
    BuildContext context, {
    required NimexxAwardData data,
  }) {
    return Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        pageBuilder: (_, anim, __) => FadeTransition(
          opacity: anim,
          child: NimexxAwardPage(data: data),
        ),
        transitionDuration: const Duration(milliseconds: 280),
      ),
    );
  }

  /// Shared Firestore loader used by ProfilePage and Home year-end spotlight
  /// so Award metrics are never duplicated or capped at 40 episodes.
  static Future<void> openForUser(
    BuildContext context, {
    required String uid,
    String? displayName,
    String? photoUrl,
    int? userLevel,
    String? rankCode,
    int? commentCount,
    int? year,
  }) async {
    final results = await Future.wait([
      FavoriteService.getUserFavorites(uid),
      HistoryService().getUserWatchHistory(uid),
      FirebaseFirestore.instance.collection('users').doc(uid).get(),
    ]);
    if (!context.mounted) return;

    final favs = results[0] as List<Map<String, dynamic>>;
    final historyItems = results[1] as List<Map<String, dynamic>>;
    final userDoc = results[2] as DocumentSnapshot<Map<String, dynamic>>;
    final userData = userDoc.data() ?? const <String, dynamic>{};

    final resolvedName = (displayName != null && displayName.trim().isNotEmpty)
        ? displayName.trim()
        : (userData['displayName'] ?? userData['name'] ?? 'Pengguna Nimexx')
            .toString();
    final resolvedPhoto = (photoUrl != null && photoUrl.trim().isNotEmpty)
        ? photoUrl.trim()
        : (userData['photoUrl'] ?? '').toString();
    final resolvedLevel =
        userLevel ?? (userData['level'] as num?)?.toInt() ?? 1;
    final resolvedRank = (rankCode != null && rankCode.trim().isNotEmpty)
        ? rankCode.trim()
        : (userData['active_badge'] ?? 'E').toString();

    final syncedEp = (userData['synced_episodes'] as num?)?.toInt() ?? 0;
    final totalEp = historyItems.length > syncedEp ? historyItems.length : syncedEp;
    final syncedComments = (userData['synced_comments'] as num?)?.toInt() ?? 0;
    final resolvedComments = commentCount ??
        ((userData['my_comments'] is List)
            ? (userData['my_comments'] as List).length
            : syncedComments);

    final remoteStreak = (userData['watchStreakDays'] as num?)?.toInt() ?? 0;
    final localStreak = AchievementService.instance.watchStreakDays;
    final streak = localStreak > remoteStreak ? localStreak : remoteStreak;

    await open(
      context,
      data: NimexxAwardData(
        displayName: resolvedName,
        photoUrl: resolvedPhoto,
        userLevel: resolvedLevel,
        rankCode: resolvedRank,
        totalEpisodes: totalEp,
        totalFavorites: favs.length,
        totalComments: resolvedComments,
        streakDays: streak > 0 ? streak : 1,
        year: year ?? RemoteConfigService.awardEventYear,
        topFavorites: favs,
        recentHistory: historyItems,
      ),
    );
  }

  @override
  State<NimexxAwardPage> createState() => _NimexxAwardPageState();
}

class _NimexxAwardPageState extends State<NimexxAwardPage>
    with TickerProviderStateMixin {
  static const int _slideCount = 7;
  static const Duration _slideDuration = Duration(milliseconds: 6500);

  int _currentSlide = 0;
  bool _isPaused = false;
  bool _isMuted = false;
  bool _isSharing = false;
  int _activeCalendarQuarter = 0;

  double _tiltX = 0.0;
  double _tiltY = 0.0;

  VideoPlayerController? _audioCtrl;

  late final AnimationController _progressCtrl;
  late final AnimationController _ambientCtrl;
  late final AnimationController _enterCtrl;
  final List<GlobalKey> _boundaryKeys =
      List.generate(_slideCount, (_) => GlobalKey());

  @override
  void initState() {
    super.initState();
    _progressCtrl = AnimationController(vsync: this, duration: _slideDuration);
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    )..repeat();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    )..forward();

    _progressCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed &&
          widget.autoAdvance &&
          !_isPaused &&
          mounted) {
        if (_currentSlide < _slideCount - 1) {
          _goToSlide(_currentSlide + 1);
        }
      }
    });

    if (widget.autoAdvance) {
      _progressCtrl.forward();
    } else {
      _progressCtrl.value = 1.0;
    }

    _initAudio();
  }

  Future<void> _initAudio() async {
    if (!widget.enableAudio) return;
    final bindingName = WidgetsBinding.instance.runtimeType.toString();
    if (bindingName.contains('TestWidgets')) return;

    try {
      final ctrl = VideoPlayerController.asset('assets/audio/award_recap.wav');
      _audioCtrl = ctrl;
      await ctrl.initialize();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      await ctrl.setLooping(true);
      await ctrl.setVolume(_isMuted ? 0.0 : 0.72);
      if (!_isPaused) {
        await ctrl.play();
      }
    } catch (_) {
      // Non-fatal fallback if platform lacks audio codec in current environment
    }
  }

  @override
  void dispose() {
    _audioCtrl?.dispose();
    _progressCtrl.dispose();
    _ambientCtrl.dispose();
    _enterCtrl.dispose();
    super.dispose();
  }

  void _goToSlide(int index) {
    final target = index.clamp(0, _slideCount - 1);
    setState(() {
      _currentSlide = target;
      _tiltX = 0.0;
      _tiltY = 0.0;
    });
    _enterCtrl
      ..reset()
      ..forward();
    _progressCtrl.reset();
    if (widget.autoAdvance && !_isPaused) {
      _progressCtrl.forward();
    } else if (!widget.autoAdvance) {
      _progressCtrl.value = 1.0;
    }
  }

  void _togglePause() {
    setState(() => _isPaused = !_isPaused);
    if (_isPaused) {
      _progressCtrl.stop();
      _audioCtrl?.pause();
    } else {
      if (!_isMuted) _audioCtrl?.play();
      if (widget.autoAdvance && _progressCtrl.value < 1.0) {
        _progressCtrl.forward();
      }
    }
  }

  void _toggleMute() {
    setState(() => _isMuted = !_isMuted);
    _audioCtrl?.setVolume(_isMuted ? 0.0 : 0.72);
  }

  void _onDragUpdate3D(DragUpdateDetails d) {
    setState(() {
      _tiltY = (_tiltY + d.delta.dx * 0.008).clamp(-0.34, 0.34);
      _tiltX = (_tiltX - d.delta.dy * 0.008).clamp(-0.34, 0.34);
    });
  }

  void _onDragEnd3D(DragEndDetails _) {
    setState(() {
      _tiltX = 0.0;
      _tiltY = 0.0;
    });
  }

  Future<File?> _captureCurrentSlideFile() async {
    try {
      final ctx = _boundaryKeys[_currentSlide].currentContext;
      if (ctx == null) return null;
      final boundary = ctx.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;

      final image = await boundary.toImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return null;
      final bytes = byteData.buffer.asUint8List();

      final baseDir = await DevicePlatformService.instance.getAppStorageDir() ??
          Directory.systemTemp.path;
      final outDir = Directory('$baseDir/nimexx_awards');
      if (!outDir.existsSync()) {
        await outDir.create(recursive: true);
      }
      final file = File(
        '${outDir.path}/nimexx_award_${widget.data.year}_card_${_currentSlide + 1}.png',
      );
      await file.writeAsBytes(bytes, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  Future<void> _shareCurrentAward({bool downloadOnly = false}) async {
    if (_isSharing) return;
    final wasPaused = _isPaused;
    if (!wasPaused) _progressCtrl.stop();
    setState(() => _isSharing = true);

    try {
      final summary = widget.data.buildShareSummaryText();
      if (kIsWeb) {
        await SharePlus.instance.share(ShareParams(text: summary));
        return;
      }

      final file = await _captureCurrentSlideFile();
      if (!mounted) return;

      if (downloadOnly && file != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text('Kartu Award tersimpan: ${file.path.split('/').last}'),
            action: SnackBarAction(
              label: 'Bagikan',
              onPressed: () {
                unawaited(
                  SharePlus.instance.share(
                    ShareParams(files: [XFile(file.path)], text: summary),
                  ),
                );
              },
            ),
          ),
        );
        return;
      }

      if (file != null) {
        await SharePlus.instance.share(
          ShareParams(files: [XFile(file.path)], text: summary),
        );
      } else {
        await SharePlus.instance.share(ShareParams(text: summary));
      }
    } finally {
      if (mounted) {
        setState(() => _isSharing = false);
        if (!wasPaused && widget.autoAdvance && _progressCtrl.value < 1.0) {
          _progressCtrl.forward();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onLongPressStart: (_) {
                  if (!_isPaused) _togglePause();
                },
                onLongPressEnd: (_) {
                  if (_isPaused) _togglePause();
                },
                onTapUp: (details) {
                  final width = MediaQuery.sizeOf(context).width;
                  if (details.localPosition.dx < width * 0.30) {
                    if (_currentSlide > 0) _goToSlide(_currentSlide - 1);
                  } else {
                    if (_currentSlide < _slideCount - 1) {
                      _goToSlide(_currentSlide + 1);
                    }
                  }
                },
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 340),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: KeyedSubtree(
                    key: ValueKey('award_slide_$_currentSlide'),
                    child: RepaintBoundary(
                      key: _boundaryKeys[_currentSlide],
                      child: _buildSlideContent(_currentSlide),
                    ),
                  ),
                ),
              ),
            ),

            // Top progress segments + header controls matching video layout
            Positioned(
              top: 10,
              left: 12,
              right: 12,
              child: Column(
                children: [
                  Row(
                    children: [
                      for (int i = 0; i < _slideCount; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: SizedBox(
                                height: 3.2,
                                child: i < _currentSlide
                                    ? const ColoredBox(color: Colors.white)
                                    : (i == _currentSlide
                                        ? AnimatedBuilder(
                                            animation: _progressCtrl,
                                            builder: (_, __) =>
                                                LinearProgressIndicator(
                                              value: _progressCtrl.value,
                                              backgroundColor: Colors.white
                                                  .withValues(alpha: 0.3),
                                              valueColor:
                                                  const AlwaysStoppedAnimation<
                                                      Color>(
                                                Colors.white,
                                              ),
                                            ),
                                          )
                                        : ColoredBox(
                                            color: Colors.white
                                                .withValues(alpha: 0.28),
                                          )),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.play_arrow_rounded,
                              color: NimexxColors.accentBright,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Nimexx Award ${widget.data.year}',
                              style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Slide Sebelumnya',
                              visualDensity: VisualDensity.compact,
                              onPressed: _currentSlide > 0
                                  ? () => _goToSlide(_currentSlide - 1)
                                  : null,
                              icon: Icon(
                                Icons.chevron_left_rounded,
                                color: _currentSlide > 0
                                    ? Colors.white
                                    : Colors.white38,
                              ),
                            ),
                            IconButton(
                              tooltip: _isPaused ? 'Lanjutkan' : 'Jeda',
                              visualDensity: VisualDensity.compact,
                              onPressed: _togglePause,
                              icon: Icon(
                                _isPaused
                                    ? Icons.play_arrow_rounded
                                    : Icons.pause_rounded,
                                color: Colors.white,
                              ),
                            ),
                            IconButton(
                              tooltip: _isMuted
                                  ? 'Nyalakan Suara'
                                  : 'Bisukan Suara',
                              visualDensity: VisualDensity.compact,
                              onPressed: _toggleMute,
                              icon: Icon(
                                _isMuted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Slide Berikutnya',
                              visualDensity: VisualDensity.compact,
                              onPressed: _currentSlide < _slideCount - 1
                                  ? () => _goToSlide(_currentSlide + 1)
                                  : null,
                              icon: Icon(
                                Icons.chevron_right_rounded,
                                color: _currentSlide < _slideCount - 1
                                    ? Colors.white
                                    : Colors.white38,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Tutup',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => Navigator.pop(context),
                              icon: const Icon(
                                Icons.close_rounded,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Bottom Share & Download Bar matching the YouTube Recap UI
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Row(
                children: [
                  Material(
                    color: Colors.black.withValues(alpha: 0.78),
                    shape: const CircleBorder(
                      side: BorderSide(color: Colors.white24),
                    ),
                    child: IconButton(
                      tooltip: 'Simpan Kartu PNG',
                      onPressed: _isSharing
                          ? null
                          : () => _shareCurrentAward(downloadOnly: true),
                      icon: const Icon(
                        Icons.download_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isSharing
                          ? null
                          : () => _shareCurrentAward(downloadOnly: false),
                      icon: _isSharing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.share_rounded, size: 18),
                      label: Text(
                        _isSharing ? 'Menyiapkan Kartu...' : 'Bagikan',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.black.withValues(alpha: 0.82),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                          side: const BorderSide(color: Colors.white24),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditorialCaption(String text, {String? subtext}) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 318),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.black, width: 1.6),
        boxShadow: const [
          BoxShadow(
            color: Colors.black,
            blurRadius: 0,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              color: const Color(0xFF111827),
              fontSize: 16,
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
          ),
          if (subtext != null && subtext.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtext,
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                color: const Color(0xFF4B5563),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOvalPillTitle(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 10),
      decoration: const ShapeDecoration(
        color: Colors.white,
        shape: StadiumBorder(
          side: BorderSide(color: Colors.black, width: 1.6),
        ),
        shadows: [
          BoxShadow(
            color: Colors.black,
            blurRadius: 0,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Text(
        label.toUpperCase(),
        textAlign: TextAlign.center,
        style: GoogleFonts.oswald(
          color: const Color(0xFF111827),
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _buildSlideContent(int index) {
    switch (index) {
      case 0:
        return _buildSlide1Opener();
      case 1:
        return _buildSlide2Favorites();
      case 2:
        return _buildSlide3TicketPass();
      case 3:
        return _buildSlide4StatsAndMenu();
      case 4:
        return _buildSlide5Calendar();
      case 5:
        return _buildSlide6PersonaAndInterests();
      default:
        return _buildSlide7FinalRecapCard();
    }
  }

  // Slide 1: Vivid coral-red backdrop + orbiting 3D blocks + white black-border callout
  Widget _buildSlide1Opener() {
    final digits = widget.data.year.toString().split('');
    const blockColors = [
      Color(0xFFF4F5F7),
      Color(0xFFE54B3C),
      Color(0xFF2563EB),
      Color(0xFFFEF08A),
    ];

    return AnimatedBuilder(
      animation: Listenable.merge([_ambientCtrl, _enterCtrl]),
      builder: (_, __) {
        final t = _ambientCtrl.value * 2 * math.pi;
        final enter =
            Curves.easeOutBack.transform(_enterCtrl.value.clamp(0.0, 1.0));
        return Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0.0, -0.05),
              radius: 0.98,
              colors: [Color(0xFFFFEDE8), Color(0xFFFF6E61), Color(0xFFD92638)],
              stops: [0.0, 0.56, 1.0],
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                top: 120 + math.sin(t) * 8,
                right: 22 + math.cos(t) * 6,
                child: Transform.rotate(
                  angle: -0.22 + math.sin(t) * 0.06,
                  child: _buildMiniChromeBadge(),
                ),
              ),
              Positioned(
                top: 96 + math.cos(t * 0.9) * 10,
                left: -18,
                child: Transform.rotate(
                  angle: 0.35 + math.sin(t) * 0.05,
                  child: Container(
                    width: 110,
                    height: 110,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        width: 22,
                        color: const Color(0xFF60A5FA).withValues(alpha: 0.9),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 132 + math.sin(t + 1.2) * 10,
                left: 28,
                child: Row(
                  children: [
                    for (int i = 0; i < digits.length; i++)
                      Transform.rotate(
                        angle: (i.isEven ? -0.09 : 0.09) + math.sin(t + i) * 0.03,
                        child: Container(
                          width: 34,
                          height: 38,
                          margin: const EdgeInsets.only(right: 5),
                          decoration: BoxDecoration(
                            color: blockColors[i % blockColors.length],
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.black, width: 1.4),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black,
                                blurRadius: 0,
                                offset: Offset(0, 3),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            digits[i],
                            style: GoogleFonts.oswald(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: (i == 0 || i == 3)
                                  ? Colors.black
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Center(
                child: Transform.scale(
                  scale: enter.clamp(0.84, 1.04),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildEditorialCaption(
                          'Tahun luar biasa di Nimexx pun berlalu',
                          subtext:
                              '${widget.data.displayName} • ${widget.data.year}',
                        ),
                        const SizedBox(height: 16),
                        _buildOvalPillTitle('RECAP'),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMiniChromeBadge() {
    return Container(
      width: 96,
      height: 70,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFFFFFF),
            Color(0xFFD1D5DB),
            Color(0xFFF3F4F6),
            Color(0xFF9CA3AF),
          ],
        ),
        border: Border.all(color: Colors.black, width: 1.5),
        boxShadow: const [
          BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 6)),
        ],
      ),
      child: Center(
        child: Container(
          width: 40,
          height: 28,
          decoration: BoxDecoration(
            color: const Color(0xFF1F2937),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Icon(
            Icons.play_arrow_rounded,
            color: Colors.white,
            size: 22,
          ),
        ),
      ),
    );
  }

  // Slide 2: Sky-blue backdrop + floating circular medallions + Dotted Leader Top 5 List
  Widget _buildSlide2Favorites() {
    final items = widget.data.showcaseFavorites;
    return AnimatedBuilder(
      animation: Listenable.merge([_ambientCtrl, _enterCtrl]),
      builder: (_, __) {
        final t = _ambientCtrl.value * 2 * math.pi;
        return Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.35),
              radius: 1.05,
              colors: [Color(0xFFE0F4FF), Color(0xFF7DD3FC), Color(0xFF2563EB)],
              stops: [0.0, 0.56, 1.0],
            ),
          ),
          padding: const EdgeInsets.fromLTRB(20, 88, 20, 88),
          child: Column(
            children: [
              _buildOvalPillTitle('Anime Favorit'),
              const SizedBox(height: 10),
              Text(
                '${widget.data.uniqueSeriesCount} seri ditonton & dikoleksi',
                style: GoogleFonts.plusJakartaSans(
                  color: const Color(0xFF0F172A),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 146,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (items.length > 1)
                      Positioned(
                        left: 16,
                        top: 24 + math.sin(t + 1) * 6,
                        child: _buildCircularPosterMedallion(
                          items[1],
                          size: 78,
                          rank: 2,
                        ),
                      ),
                    if (items.length > 2)
                      Positioned(
                        right: 16,
                        top: 20 + math.cos(t + 2) * 6,
                        child: _buildCircularPosterMedallion(
                          items[2],
                          size: 74,
                          rank: 3,
                        ),
                      ),
                    if (items.isNotEmpty)
                      Positioned(
                        top: 6 + math.sin(t) * 5,
                        child: _buildCircularPosterMedallion(
                          items[0],
                          size: 114,
                          rank: 1,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.black, width: 1.6),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black,
                        blurRadius: 0,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: items.isEmpty
                      ? Center(
                          child: Text(
                            'Simpan anime ke Favorit atau tonton episode untuk menampilkan daftar teratasmu di sini.',
                            textAlign: TextAlign.center,
                            style: NimexxTypography.body(
                              color: const Color(0xFF1F2937),
                            ),
                          ),
                        )
                      : LayoutBuilder(
                          builder: (_, constraints) => SingleChildScrollView(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: constraints.maxHeight,
                              ),
                              child: Column(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  for (int i = 0; i < items.length; i++)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 3,
                                      ),
                                      child: _buildRankedDottedRow(
                                        rank: i + 1,
                                        title:
                                            (items[i]['title'] ?? '').toString(),
                                        epCount: (items[i]['watchedEpCount']
                                                as int?) ??
                                            0,
                                        revealProgress:
                                            (_enterCtrl.value * 1.4 - i * 0.14)
                                                .clamp(0.0, 1.0),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCircularPosterMedallion(
    Map<String, dynamic> item, {
    required double size,
    required int rank,
  }) {
    final thumb = (item['thumb'] ?? '').toString();
    final title = (item['title'] ?? '').toString();
    final ep = (item['endpoint'] ?? '').toString();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: rank == 1 ? const Color(0xFF111827) : Colors.white,
          width: rank == 1 ? 3.0 : 2.5,
        ),
        boxShadow: const [
          BoxShadow(color: Colors.black38, blurRadius: 10, offset: Offset(0, 5)),
        ],
      ),
      child: ClipOval(
        child: NimexxAnimeImage(
          imageUrl: thumb,
          title: title,
          endpoint: ep,
          fit: BoxFit.cover,
          alignment: const Alignment(0, -0.35),
          filterQuality: FilterQuality.high,
        ),
      ),
    );
  }

  Widget _buildRankedDottedRow({
    required int rank,
    required String title,
    required int epCount,
    required double revealProgress,
  }) {
    return Opacity(
      opacity: revealProgress,
      child: Transform.translate(
        offset: Offset((1 - revealProgress) * 16, 0),
        child: Row(
          children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: rank == 1
                    ? const Color(0xFFD93829)
                    : const Color(0xFFF3F4F6),
                border: Border.all(color: Colors.black, width: 1.3),
              ),
              child: Text(
                '$rank',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: rank == 1 ? Colors.white : Colors.black,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.oswald(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                  letterSpacing: 0.6,
                ),
              ),
            ),
            if (epCount > 0) ...[
              const SizedBox(width: 8),
              Text(
                '$epCount ep',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF4B5563),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // Slide 3: Perforated White Pass Ticket Card (Video 00:37-00:41) with 3:4 Sharp Poster
  Widget _buildSlide3TicketPass() {
    final top = widget.data.showcaseFavorites.firstOrNull;
    final topTitle = (top?['title'] ?? 'Petualangan Anime').toString();
    final topThumb = (top?['thumb'] ?? '').toString();
    final topEndpoint = (top?['endpoint'] ?? '').toString();
    final topWatchCount =
        (top?['watchedEpCount'] as int?) ?? widget.data.totalEpisodes;

    return AnimatedBuilder(
      animation: _ambientCtrl,
      builder: (_, __) {
        final sway = math.sin(_ambientCtrl.value * 2 * math.pi) * 0.025;
        return GestureDetector(
          onPanUpdate: _onDragUpdate3D,
          onPanEnd: _onDragEnd3D,
          child: Container(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0.1, 0.0),
                radius: 1.0,
                colors: [Color(0xFFFFFFFF), Color(0xFFBFE6FF), Color(0xFF3B82F6)],
                stops: [0.0, 0.52, 1.0],
              ),
            ),
            padding: const EdgeInsets.fromLTRB(22, 86, 22, 88),
            child: Center(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildEditorialCaption(
                      top != null
                          ? 'Satu seri benar-benar jadi favoritmu'
                          : 'Rank & koleksimu bersinar terang',
                    ),
                    const SizedBox(height: 16),
                    Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.0012)
                        ..rotateX(_tiltX)
                        ..rotateY(_tiltY + sway),
                      child: Container(
                        width: double.infinity,
                        constraints: const BoxConstraints(maxWidth: 332),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(color: Colors.black, width: 1.6),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black,
                              blurRadius: 0,
                              offset: Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: 12,
                              width: double.infinity,
                              child:
                                  CustomPaint(painter: _SawtoothEdgePainter()),
                            ),
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(18, 12, 18, 14),
                              child: Column(
                                children: [
                                  Text(
                                    'SERI PALING MENONJOL',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.oswald(
                                      color: const Color(0xFF111827),
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  // True 3:4 portrait poster so artwork is never zoomed or squished
                                  Container(
                                    width: 102,
                                    height: 136,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: Colors.black,
                                        width: 1.5,
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: NimexxAnimeImage(
                                      imageUrl: topThumb,
                                      title: topTitle,
                                      endpoint: topEndpoint,
                                      fit: BoxFit.cover,
                                      alignment: const Alignment(0, -0.25),
                                      filterQuality: FilterQuality.high,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    topTitle.toUpperCase(),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.oswald(
                                      color: const Color(0xFF111827),
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      height: 1.15,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  SizedBox(
                                    height: 22,
                                    width: double.infinity,
                                    child: CustomPaint(
                                      painter: _BarcodeStripPainter(),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'EPISODE DITONTON',
                                        style: GoogleFonts.plusJakartaSans(
                                          color: const Color(0xFF4B5563),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        '$topWatchCount',
                                        style: GoogleFonts.oswald(
                                          color: const Color(0xFF111827),
                                          fontSize: 17,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(
                              height: 12,
                              width: double.infinity,
                              child:
                                  CustomPaint(painter: _SawtoothEdgePainter()),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(color: Colors.black, width: 1.2),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.touch_app_rounded,
                            color: Colors.black87,
                            size: 14,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Geser kartu untuk efek 3D',
                            style: GoogleFonts.plusJakartaSans(
                              color: Colors.black87,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // Slide 4: Crimson LED Stat Counter + "MENU HARIANMU" Pastel Tickets (Video 00:43-00:55)
  Widget _buildSlide4StatsAndMenu() {
    final menu = widget.data.dailyWatchMenu;
    const ticketColors = [
      Color(0xFFBAE6FD),
      Color(0xFFFEF08A),
      Color(0xFFDDE5FF),
    ];

    return AnimatedBuilder(
      animation: _enterCtrl,
      builder: (_, __) {
        final animVal = Curves.easeOutCubic.transform(_enterCtrl.value);
        final epsCount = (widget.data.totalEpisodes * animVal).round();

        return Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(-0.2, 0.05),
              radius: 0.98,
              colors: [Color(0xFFFFD8D6), Color(0xFFFF3838), Color(0xFF990D1C)],
              stops: [0.0, 0.56, 1.0],
            ),
          ),
          padding: const EdgeInsets.fromLTRB(20, 84, 20, 84),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _buildOvalPillTitle('Menu Harianmu'),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE11D48),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.black, width: 1.3),
                    ),
                    child: Text(
                      'STATISTIK',
                      style: GoogleFonts.oswald(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFF4D5A), Color(0xFFC81E2B)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.black, width: 1.6),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black,
                      blurRadius: 0,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Text(
                      '$epsCount EPISODE',
                      style: GoogleFonts.oswald(
                        color: Colors.white,
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.8,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildLedSubStat('${widget.data.hoursWatched} JAM', 'DURASI'),
                        _buildLedSubStat('${widget.data.streakDays} HARI', 'STREAK'),
                        _buildLedSubStat('LV.${widget.data.userLevel}', widget.data.rankTier.code),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    children: [
                      for (int i = 0; i < menu.length; i++)
                        Container(
                          width: double.infinity,
                          margin: EdgeInsets.only(
                            bottom: i == menu.length - 1 ? 0 : 8,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: ticketColors[i % ticketColors.length],
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.black, width: 1.4),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black,
                                blurRadius: 0,
                                offset: Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      menu[i].label,
                                      style: GoogleFonts.plusJakartaSans(
                                        color: const Color(0xFF374151),
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      menu[i].period,
                                      style: GoogleFonts.oswald(
                                        color: const Color(0xFF111827),
                                        fontSize: 19,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.0,
                                      ),
                                    ),
                                    Text(
                                      menu[i].highlight,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        color: const Color(0xFF1F2937),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: Colors.black,
                                    width: 1.2,
                                  ),
                                ),
                                child: Text(
                                  '${menu[i].count}',
                                  style: GoogleFonts.oswald(
                                    color: const Color(0xFF111827),
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLedSubStat(String val, String label) {
    return Column(
      children: [
        Text(
          val,
          style: GoogleFonts.oswald(
            color: Colors.white,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white.withValues(alpha: 0.85),
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  // Slide 5: Tactile Spiral Calendar ("KALENDER TONTONANMU") with crisp 3:4 portrait artwork
  Widget _buildSlide5Calendar() {
    final milestones = widget.data.calendarMilestones;

    return Container(
      color: const Color(0xFFFAF8F5),
      padding: const EdgeInsets.fromLTRB(18, 86, 18, 88),
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              _buildOvalPillTitle('Kalender Tontonanmu'),
              Positioned(
                right: -12,
                bottom: -12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: Colors.black, width: 1.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'KETUK TAB!',
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.black,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.black, width: 1.6),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black,
                    blurRadius: 0,
                    offset: Offset(0, 5),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: const BoxDecoration(
                      color: Color(0xFFE53935),
                      border: Border(
                        bottom: BorderSide(color: Colors.black, width: 1.5),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${widget.data.year}',
                      style: GoogleFonts.oswald(
                        color: Colors.white,
                        fontSize: 38,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 3.0,
                        height: 1.0,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        for (int i = 0; i < milestones.length; i++)
                          Expanded(
                            flex: _activeCalendarQuarter == i ? 3 : 1,
                            child: GestureDetector(
                              onTap: () =>
                                  setState(() => _activeCalendarQuarter = i),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 240),
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: milestones[i].color,
                                  border: const Border(
                                    top: BorderSide(color: Colors.black26),
                                  ),
                                ),
                                child: _activeCalendarQuarter == i
                                    ? _buildExpandedCalendarTab(
                                        monthBadge: milestones[i].monthBadge,
                                        label: milestones[i].label,
                                        item: milestones[i].item,
                                      )
                                    : Row(
                                        children: [
                                          SizedBox(
                                            width: 52,
                                            child: Text(
                                              milestones[i].monthBadge,
                                              style: GoogleFonts.plusJakartaSans(
                                                color: const Color(0xFF374151),
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                          Expanded(
                                            child: Text(
                                              milestones[i].label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.oswald(
                                                color: const Color(0xFF111827),
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: 0.8,
                                              ),
                                            ),
                                          ),
                                          const Icon(
                                            Icons.expand_more_rounded,
                                            color: Colors.black54,
                                            size: 18,
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExpandedCalendarTab({
    required String monthBadge,
    required String label,
    required Map<String, dynamic>? item,
  }) {
    final title = (item?['animeTitle'] ?? item?['title'] ?? 'Belum ada tontonan')
        .toString();
    final ep = (item?['title'] ?? '').toString();
    final thumb = (item?['thumb'] ?? item?['thumbUrl'] ?? '').toString();
    final endpoint =
        (item?['animeEndpoint'] ?? item?['endpoint'] ?? '').toString();

    return Row(
      children: [
        // Fixed 3:4 portrait aspect ratio so poster matches original proportions cleanly
        AspectRatio(
          aspectRatio: 3 / 4,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.black, width: 1.2),
            ),
            clipBehavior: Clip.antiAlias,
            child: NimexxAnimeImage(
              imageUrl: thumb,
              title: title,
              endpoint: endpoint,
              fit: BoxFit.cover,
              alignment: const Alignment(0, -0.25),
              filterQuality: FilterQuality.high,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$monthBadge • $label',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  color: const Color(0xFF4B5563),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.oswald(
                  color: const Color(0xFF111827),
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
              if (ep.isNotEmpty && ep != title) ...[
                const SizedBox(height: 2),
                Text(
                  ep,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    color: const Color(0xFF374151),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // Slide 6 (NEW): Cerminan Dirimu & Tumpukan Blok "MINAT UTAMA" (Video 01:28-01:45)
  Widget _buildSlide6PersonaAndInterests() {
    final persona = widget.data.viewingPersona;
    final genres = widget.data.topGenres;
    final topAnimeFallback = widget.data.showcaseFavorites;

    // Show real top genres when recorded; otherwise fall back cleanly to user's actual top series
    final List<({String label, int score})> stackItems = genres.isNotEmpty
        ? genres.map((g) => (label: g.name, score: g.count)).toList()
        : topAnimeFallback
            .map(
              (a) => (
                label: (a['title'] ?? '').toString(),
                score: (a['watchedEpCount'] as int?) ?? 1,
              ),
            )
            .where((e) => e.label.isNotEmpty)
            .toList();

    const tierColors = [
      (Color(0xFFE5E7EB), Color(0xFF111827)), // #1 metallic silver brick
      (Color(0xFFC4B5FD), Color(0xFF111827)), // #2 pastel violet
      (Color(0xFFFCA5A5), Color(0xFF111827)), // #3 crimson pastel
      (Color(0xFF93C5FD), Color(0xFF111827)), // #4 sky royal
      (Color(0xFFA7F3D0), Color(0xFF111827)), // #5 mint
    ];

    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0.0, 0.0),
          radius: 1.0,
          colors: [Color(0xFFFAF8F5), Color(0xFFD8F3DC), Color(0xFF7DD3FC)],
          stops: [0.0, 0.56, 1.0],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(20, 86, 20, 86),
      child: Column(
        children: [
          _buildOvalPillTitle('Minat Utama'),
          const SizedBox(height: 14),
          _buildEditorialCaption(
            persona.title,
            subtext: persona.subtitle,
          ),
          const SizedBox(height: 16),
          Expanded(
            child: stackItems.isEmpty
                ? Center(
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.black, width: 1.4),
                      ),
                      child: Text(
                        'Tonton lebih banyak episode anime untuk memetakan minat genre utamamu di Nimexx.',
                        textAlign: TextAlign.center,
                        style: NimexxTypography.body(
                          color: const Color(0xFF1F2937),
                        ),
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (int i = 0; i < stackItems.length && i < 5; i++)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 9),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 11,
                            ),
                          decoration: BoxDecoration(
                            color: tierColors[i % tierColors.length].$1,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.black, width: 1.6),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black,
                                blurRadius: 0,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 26,
                                height: 26,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: i == 0
                                      ? NimexxColors.accent
                                      : Colors.white,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.black,
                                    width: 1.3,
                                  ),
                                ),
                                child: Text(
                                  '${i + 1}',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: i == 0 ? Colors.white : Colors.black,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  stackItems[i].label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    color: tierColors[i % tierColors.length].$2,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (i == 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: NimexxColors.accent,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: Colors.black,
                                      width: 1.1,
                                    ),
                                  ),
                                  child: Text(
                                    'UTAMA',
                                    style: GoogleFonts.oswald(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // Slide 7 (Final Card): Cohesive Light Print-Editorial Share Card (Zero AI Glow!)
  Widget _buildSlide7FinalRecapCard() {
    final tier = widget.data.rankTier;
    final badges = widget.data.badges;
    final persona = widget.data.viewingPersona;
    final top = widget.data.showcaseFavorites.firstOrNull;

    return GestureDetector(
      onPanUpdate: _onDragUpdate3D,
      onPanEnd: _onDragEnd3D,
      child: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.0, -0.15),
            radius: 1.05,
            colors: [Color(0xFFFFFFFF), Color(0xFFF3EFE8), Color(0xFFBAE6FD)],
            stops: [0.0, 0.58, 1.0],
          ),
        ),
        padding: const EdgeInsets.fromLTRB(18, 82, 18, 84),
        child: Center(
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateX(_tiltX)
              ..rotateY(_tiltY),
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxWidth: 360),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFDF9),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.black, width: 1.8),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black,
                      blurRadius: 0,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Editorial top checker strip inspired by YouTube Recap finale
                    Container(
                      width: double.infinity,
                      color: NimexxColors.accent,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          UserAvatarWidget(
                            photoUrl: widget.data.photoUrl,
                            displayName: widget.data.displayName,
                            radius: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.data.displayName.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.oswald(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                                Text(
                                  '${tier.badgeName} • Lv.${widget.data.userLevel}',
                                  style: GoogleFonts.plusJakartaSans(
                                    color: Colors.white.withValues(alpha: 0.92),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border:
                                  Border.all(color: Colors.black, width: 1.3),
                            ),
                            child: Text(
                              '${widget.data.year}',
                              style: GoogleFonts.oswald(
                                color: Colors.black,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 8,
                      width: double.infinity,
                      child: CustomPaint(painter: _CheckeredDividerPainter()),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 4 crisp tabular metric cells
                          Container(
                            padding: const EdgeInsets.symmetric(
                              vertical: 10,
                              horizontal: 8,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFAF8F5),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.black,
                                width: 1.3,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                _buildCardMiniStat(
                                  '${widget.data.totalEpisodes}',
                                  'Episode',
                                ),
                                _buildCardMiniStat(
                                  '${widget.data.hoursWatched}j',
                                  'Durasi',
                                ),
                                _buildCardMiniStat(
                                  '${widget.data.streakDays}h',
                                  'Streak',
                                ),
                                _buildCardMiniStat(
                                  '${widget.data.uniqueSeriesCount}',
                                  'Seri',
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          // Persona highlight strip
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF08A),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.black,
                                width: 1.3,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.psychology_alt_rounded,
                                  color: Colors.black,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Tipe: ${persona.title}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      color: Colors.black,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (top != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE0F4FF),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Colors.black,
                                  width: 1.3,
                                ),
                              ),
                              child: Row(
                                children: [
                                  // Crisp 3:4 portrait thumbnail
                                  Container(
                                    width: 45,
                                    height: 60,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(7),
                                      border: Border.all(
                                        color: Colors.black,
                                        width: 1.2,
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: NimexxAnimeImage(
                                      imageUrl: (top['thumb'] ?? '').toString(),
                                      title: (top['title'] ?? '').toString(),
                                      endpoint:
                                          (top['endpoint'] ?? '').toString(),
                                      fit: BoxFit.cover,
                                      alignment: const Alignment(0, -0.25),
                                      filterQuality: FilterQuality.high,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '#1 ANIME PILIHAN',
                                          style: GoogleFonts.oswald(
                                            color: NimexxColors.accent,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.7,
                                          ),
                                        ),
                                        Text(
                                          (top['title'] ?? '').toString(),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.oswald(
                                            color: const Color(0xFF111827),
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w700,
                                            height: 1.15,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          Text(
                            'PENGHARGAAN NIMEXX',
                            style: GoogleFonts.oswald(
                              color: const Color(0xFF111827),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 7,
                            runSpacing: 7,
                            children: badges.map((b) {
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: b.unlocked
                                      ? const Color(0xFFF3F4F6)
                                      : const Color(0xFFFAF8F5),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: b.unlocked
                                        ? Colors.black
                                        : Colors.black26,
                                    width: b.unlocked ? 1.2 : 1.0,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      b.unlocked
                                          ? b.icon
                                          : Icons.lock_outline_rounded,
                                      size: 13.5,
                                      color: b.unlocked
                                          ? NimexxColors.accent
                                          : Colors.black38,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      b.title,
                                      style: GoogleFonts.plusJakartaSans(
                                        color: b.unlocked
                                            ? const Color(0xFF111827)
                                            : Colors.black38,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 12),
                          Center(
                            child: Text(
                              'Bagikan kartu recap ini ke teman & sosial media',
                              style: GoogleFonts.plusJakartaSans(
                                color: const Color(0xFF4B5563),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCardMiniStat(String val, String label) {
    return Column(
      children: [
        Text(
          val,
          style: GoogleFonts.oswald(
            color: const Color(0xFF111827),
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            color: const Color(0xFF4B5563),
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _SawtoothEdgePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()..color = Colors.black;
    const toothWidth = 10.0;
    final count = (size.width / toothWidth).ceil();
    for (int i = 0; i < count; i++) {
      final x = i * toothWidth;
      final path = Path()
        ..moveTo(x, 0)
        ..lineTo(x + toothWidth / 2, size.height)
        ..lineTo(x + toothWidth, 0)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BarcodeStripPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()..color = Colors.black;
    double x = 0;
    int idx = 0;
    while (x < size.width) {
      final w = (idx % 5 == 0) ? 3.2 : (idx % 2 == 0 ? 1.8 : 1.0);
      canvas.drawRect(Rect.fromLTWH(x, 0, w, size.height), paint);
      x += w + ((idx % 3 == 0) ? 3.0 : 1.8);
      idx++;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CheckeredDividerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final dark = Paint()..color = Colors.black;
    final light = Paint()..color = Colors.white;
    const sq = 8.0;
    final cols = (size.width / sq).ceil();
    for (int c = 0; c < cols; c++) {
      canvas.drawRect(
        Rect.fromLTWH(c * sq, 0, sq, size.height),
        c.isEven ? dark : light,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
