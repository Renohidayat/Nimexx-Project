import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../theme/nimexx_theme.dart';
import '../../widgets/common/nimexx_components.dart';
import '../../widgets/common/nimexx_state_view.dart';
import '../../widgets/sidebar_admin.dart';

class ManajemenUsersPage extends StatefulWidget {
  const ManajemenUsersPage({super.key});

  @override
  State<ManajemenUsersPage> createState() => _ManajemenUsersPageState();
}

class _ManajemenUsersPageState extends State<ManajemenUsersPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _filter = 'all'; // all | admin | banned

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleRole(String uid, String currentRole) async {
    final myUid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == myUid) return;
    final nextRole = currentRole == 'admin' ? 'user' : 'admin';
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .update({'role': nextRole});
  }

  Future<void> _toggleBan(String uid, bool currentlyBanned) async {
    final myUid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == myUid) return;
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .update({'isBanned': !currentlyBanned});
  }

  @override
  Widget build(BuildContext context) {
    final myUid = FirebaseAuth.instance.currentUser?.uid;
    return AdminScaffold(
      currentRoute: '/admin/users',
      title: 'Manajemen Pengguna',
      subtitle: 'Kelola peran admin dan status blokir akun pengguna',
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(color: NimexxColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Cari nama atau email pengguna...',
                    hintStyle:
                        const TextStyle(color: NimexxColors.textMuted, fontSize: 13),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: NimexxColors.textSecondary,
                    ),
                    filled: true,
                    fillColor: NimexxColors.surfaceElevated,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                      borderSide: BorderSide.none,
                    ),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                NimexxSegmentedPills(
                  labels: const ['Semua', 'Admin', 'Diblokir'],
                  selectedIndex:
                      _filter == 'all' ? 0 : (_filter == 'admin' ? 1 : 2),
                  onChanged: (idx) {
                    setState(() {
                      _filter = idx == 0 ? 'all' : (idx == 1 ? 'admin' : 'banned');
                    });
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('users')
                  .limit(200)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return NimexxStateViews.listSkeleton(count: 6);
                }
                if (snapshot.hasError) {
                  return NimexxStateViews.errorView(
                    title: 'Gagal memuat pengguna',
                    message: 'Periksa koneksi atau hak akses admin.',
                    onRetry: () => setState(() {}),
                  );
                }

                final q = _searchCtrl.text.trim().toLowerCase();
                final docs = (snapshot.data?.docs ?? const []).where((doc) {
                  final d = doc.data();
                  final role = (d['role'] ?? 'user').toString();
                  final isBanned = d['isBanned'] == true;
                  if (_filter == 'admin' && role != 'admin') return false;
                  if (_filter == 'banned' && !isBanned) return false;
                  if (q.isEmpty) return true;
                  final name = (d['displayName'] ?? d['username'] ?? '')
                      .toString()
                      .toLowerCase();
                  final email = (d['email'] ?? '').toString().toLowerCase();
                  return name.contains(q) || email.contains(q);
                }).toList();

                if (docs.isEmpty) {
                  return NimexxStateViews.emptyView(
                    icon: Icons.person_search_outlined,
                    title: 'Pengguna tidak ditemukan',
                    subtitle: 'Coba ubah filter atau kata kunci pencarian.',
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final doc = docs[idx];
                    final d = doc.data();
                    final uid = doc.id;
                    final name =
                        (d['displayName'] ?? d['username'] ?? 'Pengguna')
                            .toString();
                    final email = (d['email'] ?? '-').toString();
                    final role = (d['role'] ?? 'user').toString();
                    final isBanned = d['isBanned'] == true;
                    final lastActive = (d['lastActiveDate'] ?? '-').toString();
                    final isSelf = uid == myUid;

                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: NimexxColors.surface,
                        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                        border: Border.all(color: NimexxColors.borderSubtle),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: NimexxTypography.subtitle(),
                                      ),
                                    ),
                                    if (role == 'admin') ...[
                                      const SizedBox(width: 6),
                                      _Badge(
                                        label: 'Admin',
                                        color: NimexxColors.info,
                                      ),
                                    ],
                                    if (isBanned) ...[
                                      const SizedBox(width: 6),
                                      _Badge(
                                        label: 'Diblokir',
                                        color: NimexxColors.danger,
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '$email • Aktif terakhir: $lastActive',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NimexxTypography.caption(
                                    color: NimexxColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!isSelf) ...[
                            IconButton(
                              tooltip: role == 'admin'
                                  ? 'Turunkan ke User'
                                  : 'Jadikan Admin',
                              icon: Icon(
                                role == 'admin'
                                    ? Icons.admin_panel_settings_rounded
                                    : Icons.admin_panel_settings_outlined,
                                color: role == 'admin'
                                    ? NimexxColors.info
                                    : NimexxColors.textSecondary,
                              ),
                              onPressed: () => _toggleRole(uid, role),
                            ),
                            IconButton(
                              tooltip: isBanned ? 'Buka Blokir' : 'Blokir Akun',
                              icon: Icon(
                                isBanned
                                    ? Icons.lock_open_rounded
                                    : Icons.block_rounded,
                                color: isBanned
                                    ? NimexxColors.success
                                    : NimexxColors.danger,
                              ),
                              onPressed: () => _toggleBan(uid, isBanned),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String label;
  final Color color;

  const _Badge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
