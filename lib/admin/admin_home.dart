import 'package:flutter/material.dart';
import 'dashboard/dashboard_overview_page.dart';

/// Entry route `/admin` delegating directly to the operational dashboard.
class AdminHome extends StatelessWidget {
  const AdminHome({super.key});

  @override
  Widget build(BuildContext context) {
    return const DashboardOverviewPage();
  }
}
