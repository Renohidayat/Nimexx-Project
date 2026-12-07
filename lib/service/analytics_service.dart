import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:hive/hive.dart';

class DailyTrafficPoint {
  final String dateKey;
  final int dau;
  final int sessions;
  final int videoPlays;
  final List<String> activeUids;

  const DailyTrafficPoint({
    required this.dateKey,
    required this.dau,
    required this.sessions,
    required this.videoPlays,
    this.activeUids = const [],
  });

  int get estimatedAdImpressions => sessions + videoPlays;

  factory DailyTrafficPoint.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final d = doc.data() ?? const <String, dynamic>{};
    final uids = d['activeUids'] is List
        ? (d['activeUids'] as List).map((e) => e.toString()).toList()
        : const <String>[];
    final rawDau = _asInt(d['dau']);
    return DailyTrafficPoint(
      dateKey: (d['date'] ?? doc.id).toString(),
      dau: rawDau > uids.length ? rawDau : uids.length,
      sessions: _asInt(d['sessions']),
      videoPlays: _asInt(d['videoPlays']),
      activeUids: uids,
    );
  }

  static int _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse((v ?? 0).toString()) ?? 0;
  }
}

class AdsMetricsSummary {
  final int dauToday;
  final int wau7Days;
  final int mau30Days;
  final int todaySessions;
  final int todayVideoPlays;
  final List<DailyTrafficPoint> dailySeries;

  const AdsMetricsSummary({
    required this.dauToday,
    required this.wau7Days,
    required this.mau30Days,
    required this.todaySessions,
    required this.todayVideoPlays,
    required this.dailySeries,
  });

  int get todayAdImpressions => todaySessions + todayVideoPlays;
  double get stickinessPercent =>
      mau30Days > 0 ? ((dauToday / mau30Days) * 100.0).clamp(0.0, 100.0) : 0.0;
  double get avgPlaysPerActiveUser =>
      dauToday > 0 ? todayVideoPlays / dauToday : 0.0;
}

/// Tracks real Daily Active Users (DAU), sessions, and video plays for admin
/// analytics and monetization/ads readiness without excessive Firestore writes.
class AnalyticsService {
  AnalyticsService._();
  static final AnalyticsService instance = AnalyticsService._();

  static const String _lastDauDayKey = 'analytics_last_dau_day_v1';
  bool _sessionRecorded = false;

  static String dateKeyFor(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d';
  }

  Box? get _box => Hive.isBoxOpen('api_cache') ? Hive.box('api_cache') : null;

  /// Records at most 1 DAU increment per day per user and 1 session per app launch.
  Future<void> trackDailyActive() async {
    if (_sessionRecorded || Firebase.apps.isEmpty) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    _sessionRecorded = true;

    final today = dateKeyFor(DateTime.now());
    final lastDau = _box?.get(_lastDauDayKey)?.toString() ?? '';
    final isFirstOpenToday = lastDau != today;

    try {
      final updates = <String, dynamic>{
        'date': today,
        'sessions': FieldValue.increment(1),
        'activeUids': FieldValue.arrayUnion([user.uid]),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (isFirstOpenToday) {
        updates['dau'] = FieldValue.increment(1);
      }

      await FirebaseFirestore.instance
          .collection('analytics_daily')
          .doc(today)
          .set(updates, SetOptions(merge: true));

      if (isFirstOpenToday) {
        await _box?.put(_lastDauDayKey, today);
      }
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .set({'lastActiveDate': today}, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Records one episode playback start into today's daily metrics.
  Future<void> trackVideoPlay() async {
    if (Firebase.apps.isEmpty) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final today = dateKeyFor(DateTime.now());
    try {
      await FirebaseFirestore.instance
          .collection('analytics_daily')
          .doc(today)
          .set({
        'date': today,
        'videoPlays': FieldValue.increment(1),
        'activeUids': FieldValue.arrayUnion([user.uid]),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Aggregates DAU / WAU / MAU and daily trend series from the last 30 days.
  static AdsMetricsSummary aggregateSummary(
    List<DailyTrafficPoint> rawDescPoints, {
    DateTime? now,
  }) {
    final todayKey = dateKeyFor(now ?? DateTime.now());
    final asc = List<DailyTrafficPoint>.from(rawDescPoints)
      ..sort((a, b) => a.dateKey.compareTo(b.dateKey));

    final todayPoint = asc.cast<DailyTrafficPoint?>().firstWhere(
          (p) => p?.dateKey == todayKey,
          orElse: () => null,
        );

    final last7 = asc.length > 7 ? asc.sublist(asc.length - 7) : asc;
    final wauUids = <String>{};
    int wauFallback = 0;
    for (final p in last7) {
      wauUids.addAll(p.activeUids);
      wauFallback += p.dau;
    }

    final mauUids = <String>{};
    int mauFallback = 0;
    for (final p in asc) {
      mauUids.addAll(p.activeUids);
      mauFallback += p.dau;
    }

    final dauToday = todayPoint?.dau ?? 0;
    final wau7 = wauUids.isNotEmpty
        ? wauUids.length
        : (dauToday > wauFallback ? dauToday : wauFallback);
    final mau30 = mauUids.isNotEmpty
        ? mauUids.length
        : (wau7 > mauFallback ? wau7 : mauFallback);

    return AdsMetricsSummary(
      dauToday: dauToday,
      wau7Days: wau7 < dauToday ? dauToday : wau7,
      mau30Days: mau30 < wau7 ? wau7 : mau30,
      todaySessions: todayPoint?.sessions ?? 0,
      todayVideoPlays: todayPoint?.videoPlays ?? 0,
      dailySeries: asc,
    );
  }

  Future<AdsMetricsSummary> fetchAdsMetricsSummary() async {
    if (Firebase.apps.isEmpty) {
      return const AdsMetricsSummary(
        dauToday: 0,
        wau7Days: 0,
        mau30Days: 0,
        todaySessions: 0,
        todayVideoPlays: 0,
        dailySeries: [],
      );
    }
    final qs = await FirebaseFirestore.instance
        .collection('analytics_daily')
        .orderBy('date', descending: true)
        .limit(30)
        .get();
    final points = qs.docs.map(DailyTrafficPoint.fromDoc).toList();
    return aggregateSummary(points);
  }
}
