import 'package:cloud_firestore/cloud_firestore.dart';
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
      subtitle: 'Ringkasan metrik DAU, WAU, MAU, dan log trafik harian (30 hari)',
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
              padding: const EdgeInsets.all(20),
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
          final descSeries = ads.dailySeries.reversed.toList();

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _StatBox(
                    label: 'Pengguna Terdaftar',
                    value: '${data.totalUsers}',
                  ),
                  _StatBox(
                    label: 'Rata-rata Play / User',
                    value: ads.avgPlaysPerActiveUser.toStringAsFixed(1),
                  ),
                  _StatBox(
                    label: 'Stickiness DAU/MAU',
                    value: '${ads.stickinessPercent.toStringAsFixed(1)}%',
                  ),
                  _StatBox(
                    label: 'Total Komentar Komunitas',
                    value: '${data.totalComments}',
                  ),
                ],
              ),
              const SizedBox(height: 20),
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
                    const SizedBox(height: 16),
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
                            DataColumn(label: Text('Est. Impresi Ads'), numeric: true),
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
          );
        },
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  final String label;
  final String value;

  const _StatBox({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 175,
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
              fontSize: 22,
              color: NimexxColors.textPrimary,
            ).copyWith(fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}
