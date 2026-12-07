import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../service/analytics_service.dart';
import '../../service/messaging_service.dart';
import '../../service/remote_config_service.dart';
import '../../theme/nimexx_theme.dart';
import '../../widgets/common/nimexx_state_view.dart';
import '../../widgets/sidebar_admin.dart';

class DashboardOverviewPage extends StatefulWidget {
  const DashboardOverviewPage({super.key});

  @override
  State<DashboardOverviewPage> createState() => _DashboardOverviewPageState();
}

class _DashboardOverviewPageState extends State<DashboardOverviewPage> {
  late Future<AdsMetricsSummary> _metricsFuture;
  int _chartDays = 7;

  @override
  void initState() {
    super.initState();
    _metricsFuture = AnalyticsService.instance.fetchAdsMetricsSummary();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      MessagingService.markHomeReady();
    });
  }

  void _refresh() {
    setState(() {
      _metricsFuture = AnalyticsService.instance.fetchAdsMetricsSummary();
    });
  }

  @override
  Widget build(BuildContext context) {
    return AdminScaffold(
      currentRoute: '/admin/dashboard',
      title: 'Ringkasan & Trafik Harian',
      subtitle: 'Pantau keaktifan pengunjung harian & kesehatan operasional',
      actions: [
        IconButton(
          tooltip: 'Muat ulang data',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      body: RefreshIndicator(
        color: NimexxColors.accentBright,
        onRefresh: () async => _refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
          children: [
            _buildSystemConfigStrip(context),
            const SizedBox(height: 16),
            FutureBuilder<AdsMetricsSummary>(
              future: _metricsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return Column(
                    children: [
                      NimexxStateViews.shimmerBox(height: 112, radius: 14),
                      const SizedBox(height: 14),
                      NimexxStateViews.shimmerBox(height: 240, radius: 14),
                    ],
                  );
                }

                if (snapshot.hasError) {
                  return NimexxStateViews.errorView(
                    title: 'Gagal memuat analitik harian',
                    message:
                        'Periksa izin Firestore atau koneksi jaringan untuk membaca analytics_daily.',
                    onRetry: _refresh,
                  );
                }

                final summary = snapshot.data!;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildPrimaryAdsMetrics(summary),
                    const SizedBox(height: 16),
                    _buildDailyTrendCard(summary),
                    const SizedBox(height: 16),
                    _buildOperationalQueuesAndActions(context),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSystemConfigStrip(BuildContext context) {
    return ValueListenableBuilder<AppGateState>(
      valueListenable: RemoteConfigService.gateNotifier,
      builder: (_, gate, __) {
        final apiUri = Uri.tryParse(RemoteConfigService.baseUrl);
        final apiHost = (apiUri != null && apiUri.host.isNotEmpty)
            ? apiUri.host
            : RemoteConfigService.baseUrl;
        final isMaint = gate.isMaintenance;
        final isAward = RemoteConfigService.isAwardEventActive;
        final isAnnounce = RemoteConfigService.isAnnouncementEnabled;

        return InkWell(
          borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
          onTap: () => Navigator.pushReplacementNamed(context, '/admin/config'),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: NimexxColors.surface,
              borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
              border: Border.all(
                color: isMaint
                    ? NimexxColors.warning.withValues(alpha: 0.45)
                    : NimexxColors.borderSubtle,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Status Konfigurasi Live',
                      style: NimexxTypography.subtitle().copyWith(fontSize: 14),
                    ),
                    const Spacer(),
                    Text(
                      'Atur di Kontrol App',
                      style: NimexxTypography.caption(
                        color: NimexxColors.accentBright,
                      ).copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 2),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: NimexxColors.accentBright,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _StatusPill(
                      icon: isMaint
                          ? Icons.construction_rounded
                          : Icons.check_circle_outline_rounded,
                      label: isMaint ? 'Maintenance ON' : 'Server Online',
                      color: isMaint
                          ? NimexxColors.warning
                          : NimexxColors.success,
                    ),
                    _StatusPill(
                      icon: Icons.dns_outlined,
                      label: apiHost,
                      color: NimexxColors.info,
                    ),
                    _StatusPill(
                      icon: Icons.emoji_events_outlined,
                      label:
                          'Award Beranda: ${isAward ? "Aktif" : "Terjadwal"}',
                      color: isAward
                          ? NimexxColors.accentBright
                          : NimexxColors.textSecondary,
                    ),
                    if (isAnnounce)
                      const _StatusPill(
                        icon: Icons.campaign_outlined,
                        label: 'Pengumuman Aktif',
                        color: NimexxColors.warning,
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPrimaryAdsMetrics(AdsMetricsSummary summary) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 780;
        final cols = isWide ? 4 : 2;
        const spacing = 10.0;
        final tileWidth = (constraints.maxWidth - (spacing * (cols - 1))) / cols;

        final heroCard = Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: NimexxColors.surface,
            borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
            border: Border.all(color: NimexxColors.borderSubtle),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pengunjung Aktif Hari Ini (DAU)',
                      style: NimexxTypography.caption(
                        color: NimexxColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '${summary.dauToday}',
                          style: NimexxTypography.displayLarge(
                            color: NimexxColors.textPrimary,
                          ).copyWith(fontSize: 34),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'pengguna unik',
                          style: NimexxTypography.body(
                            color: NimexxColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Est. impresi iklan hari ini: ${summary.todayAdImpressions} '
                      '(${summary.todaySessions} sesi, ${summary.todayVideoPlays} play video)',
                      style: NimexxTypography.caption(
                        color: NimexxColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: NimexxColors.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.trending_up_rounded,
                  color: NimexxColors.accentBright,
                ),
              ),
            ],
          ),
        );

        final kpis = [
          (
            'Aktif 7 Hari (WAU)',
            '${summary.wau7Days}',
            Icons.date_range_outlined,
          ),
          (
            'Aktif 30 Hari (MAU)',
            '${summary.mau30Days}',
            Icons.calendar_month_outlined,
          ),
          (
            'Stickiness (DAU/MAU)',
            '${summary.stickinessPercent.toStringAsFixed(1)}%',
            Icons.donut_large_outlined,
          ),
          (
            'Putar Video Hari Ini',
            '${summary.todayVideoPlays}',
            Icons.play_circle_outline_rounded,
          ),
        ];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heroCard,
            const SizedBox(height: 12),
            Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final item in kpis)
                  _MetricCell(
                    width: tileWidth,
                    label: item.$1,
                    value: item.$2,
                    icon: item.$3,
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildDailyTrendCard(AdsMetricsSummary summary) {
    final full = summary.dailySeries;
    final series = full.length > _chartDays
        ? full.sublist(full.length - _chartDays)
        : full;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: NimexxColors.surface,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
        border: Border.all(color: NimexxColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pengunjung Aktif & Putar Video ($_chartDays Hari)',
                      style: NimexxTypography.subtitle(),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Sumber langsung analytics_daily untuk evaluasi impresi iklan',
                      style: NimexxTypography.caption(
                        color: NimexxColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 7, label: Text('7H')),
                  ButtonSegment(value: 14, label: Text('14H')),
                  ButtonSegment(value: 30, label: Text('30H')),
                ],
                selected: {_chartDays},
                onSelectionChanged: (sel) =>
                    setState(() => _chartDays = sel.first),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (series.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text(
                  'Belum ada data kunjungan harian. Trafik otomatis tercatat saat pengguna membuka aplikasi.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: NimexxColors.textMuted, fontSize: 13),
                ),
              ),
            )
          else
            SizedBox(
              height: 220,
              child: BarChart(
                BarChartData(
                  barTouchData: BarTouchData(
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => NimexxColors.surfaceElevated,
                      getTooltipItem: (group, _, rod, rodIdx) {
                        final pt = series[group.x];
                        final kind = rodIdx == 0 ? 'DAU' : 'Play';
                        return BarTooltipItem(
                          '${pt.dateKey}\n$kind: ${rod.toY.toInt()}',
                          const TextStyle(
                            color: NimexxColors.textPrimary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        );
                      },
                    ),
                  ),
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (_) => const FlLine(
                      color: NimexxColors.borderSubtle,
                      strokeWidth: 1,
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 32,
                        getTitlesWidget: (v, _) => Text(
                          v.toInt().toString(),
                          style: const TextStyle(
                            color: NimexxColors.textMuted,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (v, _) {
                          final idx = v.toInt();
                          if (idx < 0 || idx >= series.length) {
                            return const SizedBox.shrink();
                          }
                          if (series.length > 10 &&
                              idx % 3 != 0 &&
                              idx != series.length - 1) {
                            return const SizedBox.shrink();
                          }
                          final rawDate = series[idx].dateKey;
                          final shortLabel = rawDate.length >= 10
                              ? rawDate.substring(5)
                              : rawDate;
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              shortLabel,
                              style: const TextStyle(
                                color: NimexxColors.textMuted,
                                fontSize: 10,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: List.generate(series.length, (i) {
                    final pt = series[i];
                    return BarChartGroupData(
                      x: i,
                      barsSpace: 4,
                      barRods: [
                        BarChartRodData(
                          toY: pt.dau.toDouble(),
                          width: series.length > 14 ? 6 : 9,
                          color: NimexxColors.accentBright,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                        BarChartRodData(
                          toY: pt.videoPlays.toDouble(),
                          width: series.length > 14 ? 6 : 9,
                          color: NimexxColors.info,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
          if (series.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                _LegendDot(
                  color: NimexxColors.accentBright,
                  label: 'DAU (Pengunjung Unik)',
                ),
                _LegendDot(
                  color: NimexxColors.info,
                  label: 'Pemutaran Video',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOperationalQueuesAndActions(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('stream_reports')
          .limit(50)
          .snapshots(),
      builder: (context, reportSnap) {
        final brokenCount = reportSnap.data?.docs.length ?? 0;
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('reports')
              .limit(50)
              .snapshots(),
          builder: (context, commentSnap) {
            final commentReports = commentSnap.data?.docs.length ?? 0;
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('telemetry_events')
                  .limit(50)
                  .snapshots(),
              builder: (context, telSnap) {
                final telCount = telSnap.data?.docs.length ?? 0;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: NimexxColors.surface,
                        borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
                        border: Border.all(color: NimexxColors.borderSubtle),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Antrean Operasional',
                                  style: NimexxTypography.subtitle(),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '$brokenCount stream rusak • $commentReports komentar terlapor • $telCount log telemetri',
                                  style: NimexxTypography.caption(
                                    color: NimexxColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          ElevatedButton(
                            onPressed: () => Navigator.pushReplacementNamed(
                              context,
                              '/admin/comments',
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: NimexxColors.accent,
                              foregroundColor: Colors.white,
                            ),
                            child: const Text('Tinjau'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (_, constraints) {
                        final isWide = constraints.maxWidth >= 600;
                        const spacing = 10.0;
                        final w = isWide
                            ? (constraints.maxWidth - spacing * 2) / 3
                            : constraints.maxWidth;
                        return Wrap(
                          spacing: spacing,
                          runSpacing: spacing,
                          children: [
                            _QuickActionCard(
                              width: w,
                              icon: Icons.tune_rounded,
                              title: 'Kontrol App & Config',
                              subtitle: 'Maintenance, Versi, API, & Award',
                              onTap: () => Navigator.pushReplacementNamed(
                                context,
                                '/admin/config',
                              ),
                            ),
                            _QuickActionCard(
                              width: w,
                              icon: Icons.bar_chart_rounded,
                              title: 'Kesiapan Ads & Data',
                              subtitle: 'Grafik impresi & log 30 hari',
                              onTap: () => Navigator.pushReplacementNamed(
                                context,
                                '/admin/statistics',
                              ),
                            ),
                            _QuickActionCard(
                              width: w,
                              icon: Icons.people_rounded,
                              title: 'Manajemen Pengguna',
                              subtitle: 'Kelola role admin & blokir akun',
                              onTap: () => Navigator.pushReplacementNamed(
                                context,
                                '/admin/users',
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

class _StatusPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _StatusPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  final double width;
  final String label;
  final String value;
  final IconData icon;

  const _MetricCell({
    required this.width,
    required this.label,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NimexxColors.surface,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        border: Border.all(color: NimexxColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: NimexxColors.textMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NimexxTypography.caption(
                    color: NimexxColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: NimexxTypography.numeric(
              fontSize: 22,
              color: NimexxColors.textPrimary,
            ).copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  final double width;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _QuickActionCard({
    required this.width,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: NimexxColors.surface,
      borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        child: Container(
          width: width,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
            border: Border.all(color: NimexxColors.borderSubtle),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: NimexxColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: NimexxColors.accentBright),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NimexxTypography.subtitle().copyWith(fontSize: 13.5),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NimexxTypography.caption(
                        color: NimexxColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: NimexxTypography.caption(color: NimexxColors.textSecondary),
        ),
      ],
    );
  }
}
