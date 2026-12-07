import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../service/analytics_service.dart';
import '../../theme/nimexx_theme.dart';
import '../../widgets/common/nimexx_state_view.dart';
import '../../widgets/sidebar_admin.dart';

class StatisticsPage extends StatefulWidget {
  const StatisticsPage({super.key});

  @override
  State<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends State<StatisticsPage> {
  late Future<({AdsMetricsSummary ads, int totalUsers, int totalComments})>
      _statsFuture;

  @override
  void initState() {
    super.initState();
    _statsFuture = _loadAll();
  }

  Future<({AdsMetricsSummary ads, int totalUsers, int totalComments})>
      _loadAll() async {
    final adsFuture = AnalyticsService.instance.fetchAdsMetricsSummary();
    final usersAgg =
        await FirebaseFirestore.instance.collection('users').count().get();
    final commentsAgg = await FirebaseFirestore.instance
        .collectionGroup('comments')
        .count()
        .get();
    final ads = await adsFuture;
    return (
      ads: ads,
      totalUsers: usersAgg.count ?? 0,
      totalComments: commentsAgg.count ?? 0,
    );
  }

  void _refresh() {
    setState(() {
      _statsFuture = _loadAll();
    });
  }

  @override
  Widget build(BuildContext context) {
    return AdminScaffold(
      currentRoute: '/admin/statistics',
      title: 'Kesiapan Ads & Retensi',
      subtitle: 'Metrik DAU, WAU, MAU, kurva impresi, dan log trafik 30 hari',
      actions: [
        IconButton(
          tooltip: 'Segarkan data',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      body: FutureBuilder<
          ({AdsMetricsSummary ads, int totalUsers, int totalComments})>(
        future: _statsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  NimexxStateViews.shimmerBox(height: 110, radius: 14),
                  const SizedBox(height: 16),
                  NimexxStateViews.shimmerBox(height: 280, radius: 14),
                ],
              ),
            );
          }

          if (snapshot.hasError || !snapshot.hasData) {
            return NimexxStateViews.errorView(
              title: 'Statistik tidak dapat dimuat',
              message:
                  'Pastikan koneksi stabil dan akun admin memiliki izin akses Firestore.',
              onRetry: _refresh,
            );
          }

          final data = snapshot.data!;
          final ads = data.ads;
          final series = ads.dailySeries;
          final descSeries = series.reversed.toList();

          return RefreshIndicator(
            color: NimexxColors.accentBright,
            onRefresh: () async => _refresh(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
              children: [
                LayoutBuilder(
                  builder: (_, constraints) {
                    final cols = constraints.maxWidth >= 780 ? 4 : 2;
                    const spacing = 10.0;
                    final w =
                        (constraints.maxWidth - (spacing * (cols - 1))) / cols;
                    return Wrap(
                      spacing: spacing,
                      runSpacing: spacing,
                      children: [
                        _StatBox(
                          width: w,
                          label: 'Pengguna Terdaftar',
                          value: '${data.totalUsers}',
                        ),
                        _StatBox(
                          width: w,
                          label: 'Rata-rata Play / User',
                          value: ads.avgPlaysPerActiveUser.toStringAsFixed(1),
                        ),
                        _StatBox(
                          width: w,
                          label: 'Stickiness DAU/MAU',
                          value: '${ads.stickinessPercent.toStringAsFixed(1)}%',
                        ),
                        _StatBox(
                          width: w,
                          label: 'Total Komentar',
                          value: '${data.totalComments}',
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                _buildAdReadinessCard(ads),
                const SizedBox(height: 16),
                _buildImpressionCurveCard(series),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: NimexxColors.surface,
                    borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
                    border: Border.all(color: NimexxColors.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Log Kunjungan & Impresi Harian (30 Hari Terakhir)',
                        style: NimexxTypography.subtitle(),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Estimasi impresi iklan dihitung dari jumlah sesi buka app ditambah pemutaran episode nyata.',
                        style: NimexxTypography.caption(
                          color: NimexxColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (descSeries.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 28),
                          child: Center(
                            child: Text(
                              'Belum ada catatan harian di koleksi analytics_daily.',
                              style: TextStyle(color: NimexxColors.textMuted),
                            ),
                          ),
                        )
                      else
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            headingTextStyle: NimexxTypography.caption(
                              color: NimexxColors.textSecondary,
                            ).copyWith(fontWeight: FontWeight.w700),
                            dataTextStyle: NimexxTypography.numeric(
                              fontSize: 13,
                              color: NimexxColors.textPrimary,
                            ),
                            columns: const [
                              DataColumn(label: Text('Tanggal')),
                              DataColumn(label: Text('DAU (Aktif)'), numeric: true),
                              DataColumn(label: Text('Sesi Buka'), numeric: true),
                              DataColumn(label: Text('Putar Video'), numeric: true),
                              DataColumn(
                                label: Text('Est. Impresi Ads'),
                                numeric: true,
                              ),
                            ],
                            rows: descSeries.map((pt) {
                              return DataRow(
                                cells: [
                                  DataCell(Text(pt.dateKey)),
                                  DataCell(Text('${pt.dau}')),
                                  DataCell(Text('${pt.sessions}')),
                                  DataCell(Text('${pt.videoPlays}')),
                                  DataCell(Text('${pt.estimatedAdImpressions}')),
                                ],
                              );
                            }).toList(),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildAdReadinessCard(AdsMetricsSummary ads) {
    final stickiness = ads.stickinessPercent;
    final avgPlays = ads.avgPlaysPerActiveUser;
    final double score = ((stickiness.clamp(0, 40) / 40) * 0.5 +
            (avgPlays.clamp(0, 4) / 4) * 0.5)
        .clamp(0.0, 1.0);
    final label = score >= 0.7
        ? 'Siap Monetisasi Tinggi'
        : (score >= 0.4 ? 'Trafik Bertumbuh Stabil' : 'Tahap Awal Pengumpulan Trafik');
    final color = score >= 0.7
        ? NimexxColors.success
        : (score >= 0.4 ? NimexxColors.info : NimexxColors.warning);

    return Container(
      padding: const EdgeInsets.all(16),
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
                child: Text(
                  'Indikator Kesiapan Iklan',
                  style: NimexxTypography.subtitle(),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: score,
              minHeight: 8,
              backgroundColor: NimexxColors.surfaceElevated,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'DAU hari ini ${ads.dauToday} user dengan retensi ${stickiness.toStringAsFixed(1)}% dan rata-rata ${avgPlays.toStringAsFixed(1)} pemutaran episode per user aktif.',
            style: NimexxTypography.caption(color: NimexxColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildImpressionCurveCard(List<DailyTrafficPoint> series) {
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
          Text(
            'Tren Estimasi Impresi Iklan Harian',
            style: NimexxTypography.subtitle(),
          ),
          const SizedBox(height: 4),
          Text(
            'Visualisasi pergerakan sesi + putar episode dalam ${series.length} hari tercatat',
            style: NimexxTypography.caption(color: NimexxColors.textMuted),
          ),
          const SizedBox(height: 16),
          if (series.length < 2)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'Butuh minimal 2 hari catatan di analytics_daily untuk menggambar kurva tren.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: NimexxColors.textMuted, fontSize: 12.5),
                ),
              ),
            )
          else
            SizedBox(
              height: 180,
              child: LineChart(
                LineChartData(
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
                        reservedSize: 34,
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
                          if (idx != 0 &&
                              idx != series.length - 1 &&
                              idx != series.length ~/ 2) {
                            return const SizedBox.shrink();
                          }
                          final raw = series[idx].dateKey;
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              raw.length >= 10 ? raw.substring(5) : raw,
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
                  lineBarsData: [
                    LineChartBarData(
                      isCurved: true,
                      color: NimexxColors.accentBright,
                      barWidth: 2.5,
                      dotData: const FlDotData(show: false),
                      belowBarData: BarAreaData(
                        show: true,
                        color: NimexxColors.accentSoft,
                      ),
                      spots: [
                        for (int i = 0; i < series.length; i++)
                          FlSpot(
                            i.toDouble(),
                            series[i].estimatedAdImpressions.toDouble(),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  final double width;
  final String label;
  final String value;

  const _StatBox({
    required this.width,
    required this.label,
    required this.value,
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
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NimexxTypography.caption(color: NimexxColors.textSecondary),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: NimexxTypography.numeric(
              fontSize: 22,
              color: NimexxColors.textPrimary,
            ).copyWith(fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}
