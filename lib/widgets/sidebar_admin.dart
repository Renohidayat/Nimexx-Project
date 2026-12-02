import 'package:flutter/material.dart';
import '../service/auth_service.dart';
import '../theme/nimexx_theme.dart';

class _AdminNavEntry {
  final String route;
  final String label;
  final IconData icon;
  final IconData activeIcon;

  const _AdminNavEntry({
    required this.route,
    required this.label,
    required this.icon,
    required this.activeIcon,
  });
}

const List<_AdminNavEntry> _kAdminNavItems = [
  _AdminNavEntry(
    route: '/admin/dashboard',
    label: 'Ringkasan & Trafik',
    icon: Icons.analytics_outlined,
    activeIcon: Icons.analytics_rounded,
  ),
  _AdminNavEntry(
    route: '/admin/statistics',
    label: 'Kesiapan Ads & Data',
    icon: Icons.bar_chart_outlined,
    activeIcon: Icons.bar_chart_rounded,
  ),
  _AdminNavEntry(
    route: '/admin/comments',
    label: 'Moderasi & Laporan',
    icon: Icons.shield_outlined,
    activeIcon: Icons.shield_rounded,
  ),
  _AdminNavEntry(
    route: '/admin/users',
    label: 'Pengguna',
    icon: Icons.people_outline_rounded,
    activeIcon: Icons.people_rounded,
  ),
];

/// Shared Obsidian Cinema responsive shell for all Nimexx Admin pages.
class AdminScaffold extends StatelessWidget {
  final String currentRoute;
  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final Widget body;

  const AdminScaffold({
    super.key,
    required this.currentRoute,
    required this.title,
    this.subtitle,
    this.actions,
    required this.body,
  });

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
              style: NimexxTypography.title().copyWith(fontSize: 17),
            ),
            if (subtitle != null && subtitle!.isNotEmpty)
              Text(
                subtitle!,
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
                  width: 244,
                  child: AdminSidebar(currentRoute: currentRoute, embedded: true),
                ),
                Container(width: 1, color: NimexxColors.borderSubtle),
                Expanded(child: body),
              ],
            )
          : body,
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
    final content = Container(
      color: NimexxColors.surface,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: Row(
                children: [
                  Image.asset(
                    'assets/images/logo.png',
                    width: 28,
                    height: 28,
                    fit: BoxFit.contain,
                  ),
                  const SizedBox(width: 10),
                  Column(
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
                ],
              ),
            ),
            const Divider(height: 1, color: NimexxColors.borderSubtle),
            const SizedBox(height: 12),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: _kAdminNavItems.length,
                separatorBuilder: (_, __) => const SizedBox(height: 4),
                itemBuilder: (context, idx) {
                  final item = _kAdminNavItems[idx];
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
