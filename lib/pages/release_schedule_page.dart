import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../model/release_schedule.dart';
import '../service/anime_service.dart';
import '../service/remote_config_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/anime_loading_screens.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/common/nimexx_poster_card.dart';
import '../widgets/footer_widget.dart';
import '../widgets/web_app_bar.dart';
import 'anime_detail_page.dart';

class ReleaseSchedulePage extends StatefulWidget {
  final bool embedded;

  const ReleaseSchedulePage({super.key, this.embedded = false});

  @override
  State<ReleaseSchedulePage> createState() => _ReleaseSchedulePageState();
}

class _ReleaseSchedulePageState extends State<ReleaseSchedulePage> {
  static const List<String> _sortedDays = [
    'Semua',
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
    'Minggu',
  ];

  final AnimeService _service = AnimeService();
  late Future<List<ReleaseSchedule>> _futureSchedule;
  int _selectedIndex = 2;
  String _selectedDay = 'Semua';

  @override
  void initState() {
    super.initState();
    _futureSchedule = _service.fetchSchedule();
    _selectedDay = _todayIndonesianName();
  }

  String _todayIndonesianName() {
    const map = {
      DateTime.monday: 'Senin',
      DateTime.tuesday: 'Selasa',
      DateTime.wednesday: 'Rabu',
      DateTime.thursday: 'Kamis',
      DateTime.friday: 'Jumat',
      DateTime.saturday: 'Sabtu',
      DateTime.sunday: 'Minggu',
    };
    return map[DateTime.now().weekday] ?? 'Semua';
  }

  void _handleMenuSelected(int index) {
    setState(() => _selectedIndex = index);
    switch (index) {
      case 0:
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
        break;
      case 1:
        Navigator.pushNamed(context, '/list');
        break;
      case 2:
        break;
      case 3:
        Navigator.pushNamed(context, '/ongoing');
        break;
      case 4:
        Navigator.pushNamed(context, '/genre');
        break;
      case 5:
        Navigator.pushNamed(context, '/search');
        break;
    }
  }

  Map<String, List<ReleaseSchedule>> groupByDay(List<ReleaseSchedule> list) {
    final Map<String, List<ReleaseSchedule>> grouped = {};
    for (var item in list) {
      final day = item.updatedDay.isNotEmpty ? item.updatedDay : 'Lainnya';
      grouped.putIfAbsent(day, () => []).add(item);
    }
    return grouped;
  }

  int _calculateCrossAxisCount(double width) {
    if (width >= 1400) return 6;
    if (width >= 1100) return 5;
    if (width >= 800) return 4;
    if (width >= 480) return 3;
    return 2;
  }

  Widget _buildBody(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isMobile = width < 600;
    final crossAxisCount = _calculateCrossAxisCount(width);

    return FutureBuilder<List<ReleaseSchedule>>(
      future: _futureSchedule,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return ModernLoadingScreens.buildLoadingScreen(
            selectedIndex: _selectedIndex,
            onMenuSelected: widget.embedded ? null : _handleMenuSelected,
          );
        }
        if (snapshot.hasError) {
          return ModernLoadingScreens.buildErrorScreen(
            snapshot.error.toString(),
            selectedIndex: _selectedIndex,
            onMenuSelected: widget.embedded ? null : _handleMenuSelected,
            onRetry: () {
              setState(() {
                _futureSchedule = _service.fetchSchedule();
              });
            },
          );
        }

        final schedules = snapshot.data ?? [];
        if (schedules.isEmpty) {
          return ModernLoadingScreens.buildNoDataScreen(
            selectedIndex: _selectedIndex,
            onMenuSelected: widget.embedded ? null : _handleMenuSelected,
            onRetry: () {
              setState(() {
                _futureSchedule = _service.fetchSchedule();
              });
            },
          );
        }

        final grouped = groupByDay(schedules);
        final daysToDisplay = _selectedDay == 'Semua'
            ? _sortedDays.where((d) => d != 'Semua').toList()
            : [_selectedDay];
        final todayName = _todayIndonesianName();

        return RefreshIndicator(
          color: NimexxColors.accentBright,
          backgroundColor: NimexxColors.surface,
          onRefresh: () async {
            setState(() {
              _futureSchedule = _service.fetchSchedule();
            });
          },
          child: CustomScrollView(
            slivers: [
              if (kIsWeb && !widget.embedded)
                SliverToBoxAdapter(
                  child: WebAppBar(
                    selectedIndex: _selectedIndex,
                    onSelected: _handleMenuSelected,
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    isMobile ? 16 : 60,
                    widget.embedded ? 12 : 18,
                    isMobile ? 16 : 60,
                    6,
                  ),
                  child: const NimexxSectionHeader(title: 'Jadwal Rilis Mingguan'),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 54,
                  child: ListView.separated(
                    padding: EdgeInsets.symmetric(
                      horizontal: isMobile ? 16 : 60,
                      vertical: 6,
                    ),
                    scrollDirection: Axis.horizontal,
                    itemCount: _sortedDays.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final day = _sortedDays[idx];
                      final count = day == 'Semua'
                          ? schedules.length
                          : (grouped[day]?.length ?? 0);
                      final label = day == todayName ? '$day (Hari Ini)' : day;
                      return NimexxFilterChip(
                        label: '$label • $count',
                        selected: _selectedDay == day,
                        onTap: () => setState(() => _selectedDay = day),
                      );
                    },
                  ),
                ),
              ),
              ...daysToDisplay.map((day) {
                final animeList = grouped[day] ?? [];
                if (animeList.isEmpty) {
                  if (_selectedDay == day) {
                    return SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            'Belum ada jadwal tayang untuk hari $day.',
                            style: NimexxTypography.body(),
                          ),
                        ),
                      ),
                    );
                  }
                  return const SliverToBoxAdapter(child: SizedBox.shrink());
                }

                return SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    isMobile ? 16 : 60,
                    18,
                    isMobile ? 16 : 60,
                    8,
                  ),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: NimexxSectionHeader(
                            title: day,
                            badgeText: day == todayName
                                ? 'HARI INI'
                                : '${animeList.length} Anime',
                            badgeColor: day == todayName
                                ? NimexxColors.accentBright
                                : NimexxColors.textSecondary,
                          ),
                        ),
                      ),
                      SliverGrid(
                        delegate: SliverChildBuilderDelegate(
                          (_, i) {
                            final item = animeList[i];
                            return NimexxPosterCard(
                              title: item.title,
                              imageUrl: item.proxyThumb(RemoteConfigService.baseUrl),
                              bottomBadge: day,
                              bottomIcon: Icons.calendar_today_rounded,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      AnimeDetailPage(endpoint: item.endpoint),
                                ),
                              ),
                            );
                          },
                          childCount: animeList.length,
                        ),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: crossAxisCount,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.58,
                        ),
                      ),
                    ],
                  ),
                );
              }),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: widget.embedded ? NimexxTokens.bottomBarClearance : 28,
                ),
              ),
              if (kIsWeb && !widget.embedded)
                const SliverToBoxAdapter(child: FooterWidget()),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return _buildBody(context);
    }

    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      appBar: !kIsWeb
          ? AppBar(
              backgroundColor: NimexxColors.canvas,
              title: const NimexxSectionHeader(title: 'Jadwal Rilis', fontSize: 18),
              actions: [
                IconButton(
                  icon: const Icon(Icons.search_rounded),
                  tooltip: 'Cari Anime',
                  onPressed: () => Navigator.pushNamed(context, '/search'),
                ),
              ],
            )
          : null,
      body: _buildBody(context),
    );
  }
}
