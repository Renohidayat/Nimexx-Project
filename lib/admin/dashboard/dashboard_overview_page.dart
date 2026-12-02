import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../service/analytics_service.dart';
import '../../service/messaging_service.dart';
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
      subtitle: 'Pantau keaktifan pengunjung harian untuk kesiapan iklan',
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
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
          children: [
            FutureBuilder<AdsMetricsSummary>(
              future: _metricsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return Column(
                    children: [
                      NimexxStateViews.shimmerBox(height: 112, radius: 14),
                      const SizedBox(height: 16),
                      NimexxStateViews.shimmerBox(height: 240, radius: 14),
                    ],
                  );
                }

                if (snapshot.hasError) {
                  return NimexxStateViews.errorView(
                    title: 'Gagal memuat analitik harian',
                    message:
                        'Periksa izin Firestore atau koneksi jaringan untuk membaca data analytics_daily.',
                    onRetry: _refresh,
                  );
                }

                final summary = snapshot.data!;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildPrimaryAdsMetricsRow(summary),
                    const SizedBox(height: 20),
                    _buildDailyTrendCard(summary),
                    const SizedBox(height: 20),
                    _buildOperationalActionsRow(context),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPrimaryAdsMetricsRow(AdsMetricsSummary summary) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 700;
        final primaryCard = Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: NimexxColors.surface,
            borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
            border: Border.all(color: NimexxColors.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pengunjung Aktif Hari Ini (DAU)',
                style: NimexxTypography.caption(
                  color: NimexxColors.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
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
                    style: NimexxTypography.body(color: NimexxColors.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Estimasi impresi iklan hari ini: ${summary.todayAdImpressions} '
                '(${summary.todaySessions} sesi + ${summary.todayVideoPlays} putar video)',
                style: NimexxTypography.caption(
                  color: NimexxColors.textSecondary,
                ),
              ),
            ],
          ),
        );

        final secondaryMetrics = Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _MetricCell(
              label: 'Aktif 7 Hari (WAU)',
              value: '${summary.wau7Days}',
            ),
            _MetricCell(
              label: 'Aktif 30 Hari (MAU)',
              value: '${summary.mau30Days}',
            ),
            _MetricCell(
              label: 'Stickiness (DAU/MAU)',
              value: '${summary.stickinessPercent.toStringAsFixed(1)}%',
            ),
            _MetricCell(
              label: 'Putar Video Hari Ini',
              value: '${summary.todayVideoPlays}',
            ),
          ],
        );

        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 5, child: primaryCard),
              const SizedBox(width: 14),
              Expanded(flex: 6, child: secondaryMetrics),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            primaryCard,
            const SizedBox(height: 12),
            secondaryMetrics,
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
      padding: const EdgeInsets.all(20),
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
                      'Berapa pengunjung aktif & putar video harian ($_chartDays hari terakhir)?',
                      style: NimexxTypography.subtitle(),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Sumber langsung koleksi analytics_daily untuk metrik iklan',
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
                ],
                selected: {_chartDays},
                onSelectionChanged: (sel) =>
                    setState(() => _chartDays = sel.first),
              ),
            ],
          ),
          const SizedBox(height: 20),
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
                          width: 10,
                          color: NimexxColors.accentBright,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                        BarChartRodData(
                          toY: pt.videoPlays.toDouble(),
                          width: 10,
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
            Row(
              children: [
                _LegendDot(
                  color: NimexxColors.accentBright,
                  label: 'DAU (Pengunjung Unik)',
                ),
                const SizedBox(width: 16),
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

  Widget _buildOperationalActionsRow(BuildContext context) {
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
            return Container(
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
                        Text('Antrean Operasional',
                            style: NimexxTypography.subtitle()),
                        const SizedBox(height: 4),
                        Text(
                          '$brokenCount laporan stream rusak • $commentReports laporan komentar menunggu peninjauan.',
                          style: NimexxTypography.caption(
                            color: NimexxColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    onPressed: () =>
                        Navigator.pushReplacementNamed(context, '/admin/comments'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: NimexxColors.accent,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Buka Moderasi'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _MetricCell extends StatelessWidget {
  final String label;
  final String value;

  const _MetricCell({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 162,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NimexxColors.surface,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        border: Border.all(color: NimexxColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: NimexxTypography.caption(color: NimexxColors.textSecondary),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: NimexxTypography.numeric(
              fontSize: 20,
              color: NimexxColors.textPrimary,
            ).copyWith(fontWeight: FontWeight.w700),
          ),
        ],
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
