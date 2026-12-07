import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../service/rank_service.dart';
import '../../theme/nimexx_theme.dart';
import '../../widgets/common/nimexx_components.dart';
import '../../widgets/common/nimexx_state_view.dart';
import '../../widgets/sidebar_admin.dart';
import '../../widgets/user_avatar_widget.dart';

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

  Future<void> _confirmToggleRole(
    String uid,
    String name,
    String currentRole,
  ) async {
    final myUid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == myUid) return;
    final makingAdmin = currentRole != 'admin';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NimexxColors.surface,
        title: Text(
          makingAdmin ? 'Jadikan Admin?' : 'Turunkan ke User Biasa?',
          style: NimexxTypography.title(),
        ),
        content: Text(
          makingAdmin
              ? '$name akan mendapat akses penuh ke Admin Panel dan konfigurasi live aplikasi.'
              : 'Akses Admin Panel untuk $name akan dicabut.',
          style: NimexxTypography.body(color: NimexxColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  makingAdmin ? NimexxColors.info : NimexxColors.warning,
              foregroundColor: Colors.white,
            ),
            child: Text(makingAdmin ? 'Jadikan Admin' : 'Cabut Admin'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .update({'role': makingAdmin ? 'admin' : 'user'});
  }

  Future<void> _confirmToggleBan(
    String uid,
    String name,
    bool currentlyBanned,
  ) async {
    final myUid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == myUid) return;
    final nextBan = !currentlyBanned;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NimexxColors.surface,
        title: Text(
          nextBan ? 'Blokir Akun Ini?' : 'Buka Blokir Akun?',
          style: NimexxTypography.title(),
        ),
        content: Text(
          nextBan
              ? '$name akan langsung dikeluarkan dari sesi aplikasi.'
              : '$name dapat kembali masuk dan memakai aplikasi.',
          style: NimexxTypography.body(color: NimexxColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  nextBan ? NimexxColors.danger : NimexxColors.success,
              foregroundColor: Colors.white,
            ),
            child: Text(nextBan ? 'Blokir' : 'Buka Blokir'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .update({'isBanned': nextBan});
  }

  void _showUserDetailSheet(
    String uid,
    Map<String, dynamic> d,
    bool isSelf,
  ) {
    final name =
        (d['displayName'] ?? d['username'] ?? 'Pengguna').toString();
    final email = (d['email'] ?? '-').toString();
    final photo = (d['photoUrl'] ?? '').toString();
    final role = (d['role'] ?? 'user').toString();
    final isBanned = d['isBanned'] == true;
    final level = (d['level'] as num?)?.toInt() ?? 1;
    final totalExp = (d['totalExp'] as num?)?.toInt() ?? 0;
    final episodes = (d['synced_episodes'] as num?)?.toInt() ?? 0;
    final favs = (d['synced_favorites'] as num?)?.toInt() ?? 0;
    final comments = (d['synced_comments'] as num?)?.toInt() ?? 0;
    final lastActive = (d['lastActiveDate'] ?? '-').toString();
    final rankTier = RankService.getRankForLevel(level);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: NimexxColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  UserAvatarWidget(
                    photoUrl: photo,
                    displayName: name,
                    radius: 26,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: NimexxTypography.title()),
                        Text(
                          email,
                          style: NimexxTypography.caption(
                            color: NimexxColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${rankTier.badgeName} • Lv.$level ($totalExp EXP) • Aktif: $lastActive',
                          style: NimexxTypography.caption(
                            color: NimexxColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: NimexxColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: NimexxColors.borderSubtle),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _DetailStat('$episodes', 'Episode'),
                    _DetailStat('$favs', 'Favorit'),
                    _DetailStat('$comments', 'Komentar'),
                    _DetailStat(role.toUpperCase(), 'Role'),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(sheetCtx);
                        Navigator.pushNamed(
                          context,
                          '/public_profile',
                          arguments: uid,
                        );
                      },
                      icon: const Icon(Icons.person_outline_rounded, size: 18),
                      label: const Text('Profil Publik'),
                    ),
                  ),
                  if (!isSelf) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          _confirmToggleRole(uid, name, role);
                        },
                        icon: Icon(
                          role == 'admin'
                              ? Icons.person_remove_outlined
                              : Icons.admin_panel_settings_outlined,
                          size: 18,
                          color: NimexxColors.info,
                        ),
                        label: Text(
                          role == 'admin' ? 'Cabut Admin' : 'Jadikan Admin',
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (!isSelf) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(sheetCtx);
                      _confirmToggleBan(uid, name, isBanned);
                    },
                    icon: Icon(
                      isBanned ? Icons.lock_open_rounded : Icons.block_rounded,
                      size: 18,
                    ),
                    label: Text(
                      isBanned ? 'Buka Blokir Akun' : 'Blokir Akun',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isBanned
                          ? NimexxColors.success
                          : NimexxColors.danger,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final myUid = FirebaseAuth.instance.currentUser?.uid;
    return AdminScaffold(
      currentRoute: '/admin/users',
      title: 'Manajemen Pengguna',
      subtitle: 'Ketuk pengguna untuk detail profil, role admin, atau blokir',
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .limit(250)
            .snapshots(),
        builder: (context, snapshot) {
          final allDocs = snapshot.data?.docs ?? const [];
          final adminCount = allDocs
              .where((d) => (d.data()['role'] ?? 'user') == 'admin')
              .length;
          final bannedCount =
              allDocs.where((d) => d.data()['isBanned'] == true).length;

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _SummaryChip(
                          label: '${allDocs.length} Terdaftar',
                          color: NimexxColors.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        _SummaryChip(
                          label: '$adminCount Admin',
                          color: NimexxColors.info,
                        ),
                        const SizedBox(width: 8),
                        _SummaryChip(
                          label: '$bannedCount Diblokir',
                          color: NimexxColors.danger,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _searchCtrl,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(color: NimexxColors.textPrimary),
                      decoration: InputDecoration(
                        hintText: 'Cari nama atau email pengguna...',
                        hintStyle: const TextStyle(
                          color: NimexxColors.textMuted,
                          fontSize: 13,
                        ),
                        prefixIcon: const Icon(
                          Icons.search_rounded,
                          color: NimexxColors.textSecondary,
                        ),
                        filled: true,
                        fillColor: NimexxColors.surfaceElevated,
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(NimexxTokens.radiusMd),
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
                          _filter =
                              idx == 0 ? 'all' : (idx == 1 ? 'admin' : 'banned');
                        });
                      },
                    ),
                  ],
                ),
              ),
              Expanded(
                child: () {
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
                  final docs = allDocs.where((doc) {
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
                      final photo = (d['photoUrl'] ?? '').toString();
                      final role = (d['role'] ?? 'user').toString();
                      final isBanned = d['isBanned'] == true;
                      final level = (d['level'] as num?)?.toInt() ?? 1;
                      final rank = RankService.getRankForLevel(level);
                      final lastActive = (d['lastActiveDate'] ?? '-').toString();
                      final isSelf = uid == myUid;

                      return Material(
                        color: NimexxColors.surface,
                        borderRadius:
                            BorderRadius.circular(NimexxTokens.radiusMd),
                        child: InkWell(
                          borderRadius:
                              BorderRadius.circular(NimexxTokens.radiusMd),
                          onTap: () => _showUserDetailSheet(uid, d, isSelf),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              borderRadius:
                                  BorderRadius.circular(NimexxTokens.radiusMd),
                              border: Border.all(
                                color: NimexxColors.borderSubtle,
                              ),
                            ),
                            child: Row(
                              children: [
                                UserAvatarWidget(
                                  photoUrl: photo,
                                  displayName: name,
                                  radius: 21,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                                          const SizedBox(width: 6),
                                          _Badge(
                                            label: 'Lv.$level ${rank.code}',
                                            color: rank.primaryColor,
                                          ),
                                          if (role == 'admin') ...[
                                            const SizedBox(width: 5),
                                            const _Badge(
                                              label: 'Admin',
                                              color: NimexxColors.info,
                                            ),
                                          ],
                                          if (isBanned) ...[
                                            const SizedBox(width: 5),
                                            const _Badge(
                                              label: 'Diblokir',
                                              color: NimexxColors.danger,
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '$email • Aktif: $lastActive',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: NimexxTypography.caption(
                                          color: NimexxColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  color: NimexxColors.textMuted,
                                  size: 20,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  );
                }(),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SummaryChip extends StatelessWidget {
  final String label;
  final Color color;

  const _SummaryChip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: NimexxColors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: NimexxColors.borderSubtle),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _DetailStat extends StatelessWidget {
  final String value;
  final String label;

  const _DetailStat(this.value, this.label);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: NimexxTypography.numeric(
            fontSize: 17,
            color: NimexxColors.textPrimary,
          ).copyWith(fontWeight: FontWeight.w800),
        ),
        Text(
          label,
          style: NimexxTypography.caption(color: NimexxColors.textMuted),
        ),
      ],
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
