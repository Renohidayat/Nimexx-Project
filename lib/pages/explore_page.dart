import 'package:flutter/material.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_components.dart';
import 'anime_list_page.dart';
import 'completed_anime_page.dart';
import 'genre_list_page.dart';
import 'ongoing_anime_page.dart';
import 'release_schedule_page.dart';

/// Unified Jelajah hub uniting Ongoing, Tamat, Jadwal, Genre, and A-Z List.
class ExplorePage extends StatefulWidget {
  final int initialTab;
  final int initialCompletedFilter;
  final bool embedded;

  const ExplorePage({
    super.key,
    this.initialTab = 0,
    this.initialCompletedFilter = 0,
    this.embedded = false,
  });

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  static const List<String> _tabLabels = [
    'Ongoing',
    'Tamat',
    'Jadwal',
    'Genre',
    'Daftar A-Z',
  ];

  late int _currentTab;

  @override
  void initState() {
    super.initState();
    _currentTab = widget.initialTab.clamp(0, _tabLabels.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    final content = SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                if (!widget.embedded && Navigator.canPop(context)) ...[
                  NimexxIconButton(
                    icon: Icons.arrow_back_ios_new_rounded,
                    iconSize: 18,
                    onTap: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const NimexxSectionHeader(
                        title: 'Jelajah Anime',
                        fontSize: 21,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Ongoing, Tamat, Jadwal, Genre & A-Z',
                        style: NimexxTypography.caption(),
                      ),
                    ],
                  ),
                ),
                if (!widget.embedded) ...[
                  NimexxIconButton(
                    icon: Icons.search_rounded,
                    tooltip: 'Cari Anime',
                    onTap: () => Navigator.pushNamed(context, '/search'),
                  ),
                  const SizedBox(width: 8),
                ],
                NimexxIconButton(
                  icon: Icons.groups_rounded,
                  tooltip: 'Nonton Bareng',
                  onTap: () => Navigator.pushNamed(context, '/watch_party'),
                ),
                const SizedBox(width: 8),
                NimexxIconButton(
                  icon: Icons.notifications_outlined,
                  tooltip: 'Notifikasi',
                  onTap: () => Navigator.pushNamed(context, '/notifications'),
                ),
              ],
            ),
          ),
          NimexxSegmentedPills(
            labels: _tabLabels,
            selectedIndex: _currentTab,
            onChanged: (idx) => setState(() => _currentTab = idx),
          ),
          const Divider(height: 1),
          Expanded(
            child: IndexedStack(
              index: _currentTab,
              children: [
                const OngoingAnimePage(embedded: true),
                CompletedAnimePage(
                  embedded: true,
                  initialFilter: widget.initialCompletedFilter,
                ),
                const ReleaseSchedulePage(embedded: true),
                const GenreListPage(embedded: true),
                const AnimeListPage(embedded: true),
              ],
            ),
          ),
        ],
      ),
    );

    if (widget.embedded) {
      return DecoratedBox(
        decoration: const BoxDecoration(gradient: NimexxColors.canvasGradient),
        child: content,
      );
    }

    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: NimexxColors.canvasGradient),
        child: content,
      ),
    );
  }
}
