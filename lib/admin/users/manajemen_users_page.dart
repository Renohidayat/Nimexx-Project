import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../widgets/sidebar_admin.dart';
import 'widgets/user_data_table.dart';
import 'widgets/admin_user_list.dart';

class ManajemenUsersPage extends StatelessWidget {
  const ManajemenUsersPage({super.key});

  @override
  Widget build(BuildContext context) {
    const Color background = Color(0xFF0B0D13);
    const Color cardBackground = Color(0xFF131620);
    const Color textPrimary = Color(0xFFF4F5F7);

    return Scaffold(
      backgroundColor: background,
      drawer: const AdminSidebar(currentRoute: '/admin/users'),
      appBar: AppBar(
        backgroundColor: cardBackground,
        elevation: 1,
        iconTheme: const IconThemeData(color: textPrimary),
        title: Row(
          children: [
            const Icon(Icons.group, color: Color(0xFFE54B3C)),
            const SizedBox(width: 8),
            Text(
              'Manajemen Pengguna',
              style: GoogleFonts.poppins(
                color: textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.admin_panel_settings,
                  color: Color(0xFF60A5FA),
                ),
                const SizedBox(width: 8),
                Text(
                  'Daftar Admin',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const AdminUserList(),

            const SizedBox(height: 32),
            Row(
              children: [
                const Icon(Icons.bar_chart, color: Color(0xFFE54B3C)),
                const SizedBox(width: 8),
                Text(
                  'Statistik Pengguna',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const UserDataTable(),
          ],
        ),
      ),
    );
  }
}
