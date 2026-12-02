import 'package:flutter/material.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_components.dart';
import 'favorite_page.dart';
import 'history_page.dart';
import 'offline_downloads_page.dart';

/// Unified Koleksi hub uniting Favorit and Riwayat Tontonan.
class CollectionPage extends StatefulWidget {
  final int initialTab;
  final bool embedded;

  const CollectionPage({
    super.key,
    this.initialTab = 0,
    this.embedded = false,
  });

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  static const List<String> _tabLabels = ['Favorit', 'Riwayat', 'Unduhan'];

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
                        title: 'Koleksi Saya',
                        fontSize: 21,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Anime tersimpan dan episode terakhir',
                        style: NimexxTypography.caption(),
                      ),
                    ],
                  ),
                ),
                if (!widget.embedded)
                  NimexxIconButton(
                    icon: Icons.search_rounded,
                    tooltip: 'Cari Anime',
                    onTap: () => Navigator.pushNamed(context, '/search'),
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
              children: const [
                FavoritePage(embedded: true),
                HistoryPage(embedded: true),
                OfflineDownloadsView(embedded: true),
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
