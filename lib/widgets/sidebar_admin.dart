import 'package:flutter/material.dart';
import '../service/auth_service.dart';
import '../service/remote_config_service.dart';
import '../theme/nimexx_theme.dart';

class AdminNavEntry {
  final String route;
  final String label;
  final String shortLabel;
  final IconData icon;
  final IconData activeIcon;

  const AdminNavEntry({
    required this.route,
    required this.label,
    required this.shortLabel,
    required this.icon,
    required this.activeIcon,
  });
}

const List<AdminNavEntry> kAdminNavItems = [
  AdminNavEntry(
    route: '/admin/dashboard',
    label: 'Ringkasan & Trafik',
    shortLabel: 'Ringkasan',
    icon: Icons.analytics_outlined,
    activeIcon: Icons.analytics_rounded,
  ),
  AdminNavEntry(
    route: '/admin/statistics',
    label: 'Kesiapan Ads & Retensi',
    shortLabel: 'Statistik',
    icon: Icons.bar_chart_outlined,
    activeIcon: Icons.bar_chart_rounded,
  ),
  AdminNavEntry(
    route: '/admin/comments',
    label: 'Moderasi & Telemetri',
    shortLabel: 'Moderasi',
    icon: Icons.shield_outlined,
    activeIcon: Icons.shield_rounded,
  ),
  AdminNavEntry(
    route: '/admin/users',
    label: 'Pengguna',
    shortLabel: 'Pengguna',
    icon: Icons.people_outline_rounded,
    activeIcon: Icons.people_rounded,
  ),
  AdminNavEntry(
    route: '/admin/config',
    label: 'Kontrol App & Config',
    shortLabel: 'Kontrol',
    icon: Icons.tune_outlined,
    activeIcon: Icons.tune_rounded,
  ),
];

/// Shared Obsidian Cinema responsive shell for all Nimexx Admin Studio pages.
/// Renders a permanent studio sidebar on desktop/tablet (`>= 900px`) and a
/// fast 5-tab bottom navigation bar on mobile (`< 900px`).
class AdminScaffold extends StatelessWidget {
  final String currentRoute;
  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final Widget body;
  final Widget? bottomBar;

  const AdminScaffold({
    super.key,
    required this.currentRoute,
    required this.title,
    this.subtitle,
    this.actions,
    required this.body,
    this.bottomBar,
  });

  int get _selectedIndex {
    final idx = kAdminNavItems.indexWhere((e) => e.route == currentRoute);
    return idx >= 0 ? idx : 0;
  }

  void _navigateToRoute(BuildContext context, String route) {
    if (route == currentRoute) return;
    Navigator.pushReplacementNamed(context, route);
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 900;

    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      drawer: isWide ? null : AdminSidebar(currentRoute: currentRoute),
      appBar: AppBar(
        backgroundColor: NimexxColors.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: NimexxColors.borderSubtle),
        ),
        iconTheme: const IconThemeData(color: NimexxColors.textPrimary),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NimexxTypography.title().copyWith(fontSize: 17),
            ),
            if (subtitle != null && subtitle!.isNotEmpty)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NimexxTypography.caption(color: NimexxColors.textMuted),
              ),
          ],
        ),
        actions: actions,
      ),
      body: isWide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 252,
                  child: AdminSidebar(currentRoute: currentRoute, embedded: true),
                ),
                Container(width: 1, color: NimexxColors.borderSubtle),
                Expanded(
                  child: Column(
                    children: [
                      Expanded(child: body),
                      if (bottomBar != null) bottomBar!,
                    ],
                  ),
                ),
              ],
            )
          : Column(
              children: [
                Expanded(child: body),
                if (bottomBar != null) bottomBar!,
              ],
            ),
      bottomNavigationBar: isWide
          ? null
          : Container(
              decoration: const BoxDecoration(
                color: NimexxColors.surface,
                border: Border(
                  top: BorderSide(color: NimexxColors.borderSubtle),
                ),
              ),
              child: NavigationBarTheme(
                data: NavigationBarThemeData(
                  backgroundColor: NimexxColors.surface,
                  indicatorColor: NimexxColors.accentSoft,
                  labelTextStyle: WidgetStateProperty.resolveWith((states) {
                    final selected = states.contains(WidgetState.selected);
                    return TextStyle(
                      fontSize: 11,
                      fontWeight:
                          selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected
                          ? NimexxColors.textPrimary
                          : NimexxColors.textMuted,
                    );
                  }),
                  iconTheme: WidgetStateProperty.resolveWith((states) {
                    final selected = states.contains(WidgetState.selected);
                    return IconThemeData(
                      size: 21,
                      color: selected
                          ? NimexxColors.accentBright
                          : NimexxColors.textSecondary,
                    );
                  }),
                ),
                child: NavigationBar(
                  height: 66,
                  selectedIndex: _selectedIndex,
                  onDestinationSelected: (idx) =>
                      _navigateToRoute(context, kAdminNavItems[idx].route),
                  destinations: [
                    for (final item in kAdminNavItems)
                      NavigationDestination(
                        icon: Icon(item.icon),
                        selectedIcon: Icon(item.activeIcon),
                        label: item.shortLabel,
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

class AdminSidebar extends StatelessWidget {
  final String currentRoute;
  final bool embedded;

  const AdminSidebar({
    super.key,
    required this.currentRoute,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    final content = Material(
      color: NimexxColors.surface,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
              child: Row(
                children: [
                  Image.asset(
                    'assets/images/logo.png',
                    width: 28,
                    height: 28,
                    fit: BoxFit.contain,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nimexx Studio',
                          style: NimexxTypography.subtitle(),
                        ),
                        Text(
                          'Panel Operasional',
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
            ValueListenableBuilder<AppGateState>(
              valueListenable: RemoteConfigService.gateNotifier,
              builder: (_, gate, __) {
                final isMaint = gate.isMaintenance;
                return Container(
                  margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: isMaint
                        ? NimexxColors.warning.withValues(alpha: 0.14)
                        : NimexxColors.success.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
                    border: Border.all(
                      color: (isMaint
                              ? NimexxColors.warning
                              : NimexxColors.success)
                          .withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isMaint
                            ? Icons.construction_rounded
                            : Icons.verified_outlined,
                        size: 16,
                        color: isMaint
                            ? NimexxColors.warning
                            : NimexxColors.success,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isMaint
                              ? 'Maintenance Aktif (Bypass Admin)'
                              : 'Sistem Normal • Live',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NimexxTypography.caption(
                            color: isMaint
                                ? NimexxColors.warning
                                : NimexxColors.success,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const Divider(height: 1, color: NimexxColors.borderSubtle),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: kAdminNavItems.length,
                separatorBuilder: (_, __) => const SizedBox(height: 4),
                itemBuilder: (context, idx) {
                  final item = kAdminNavItems[idx];
                  final selected = currentRoute == item.route;
                  return Material(
                    color: selected
                        ? NimexxColors.accentSoft
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                      onTap: () {
                        if (!embedded) Navigator.pop(context);
                        if (!selected) {
                          Navigator.pushReplacementNamed(context, item.route);
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              selected ? item.activeIcon : item.icon,
                              size: 20,
                              color: selected
                                  ? NimexxColors.accentBright
                                  : NimexxColors.textSecondary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                item.label,
                                style: NimexxTypography.body(
                                  color: selected
                                      ? NimexxColors.textPrimary
                                      : NimexxColors.textSecondary,
                                ).copyWith(
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const Divider(height: 1, color: NimexxColors.borderSubtle),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
                    ),
                    leading: const Icon(
                      Icons.open_in_new_rounded,
                      size: 18,
                      color: NimexxColors.textSecondary,
                    ),
                    title: Text(
                      'Lihat App User',
                      style: NimexxTypography.body(
                        color: NimexxColors.textSecondary,
                      ),
                    ),
                    onTap: () {
                      if (!embedded) Navigator.pop(context);
                      Navigator.pushReplacementNamed(context, '/home');
                    },
                  ),
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
                    ),
                    leading: const Icon(
                      Icons.logout_rounded,
                      size: 18,
                      color: NimexxColors.danger,
                    ),
                    title: Text(
                      'Keluar Akun',
                      style: NimexxTypography.body(color: NimexxColors.danger),
                    ),
                    onTap: () async {
                      await AuthService().signOut();
                      if (context.mounted) {
                        Navigator.pushNamedAndRemoveUntil(
                          context,
                          '/',
                          (route) => false,
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (embedded) return content;
    return Drawer(backgroundColor: NimexxColors.surface, child: content);
  }
}
