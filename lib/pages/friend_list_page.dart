import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../service/chat_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_state_view.dart';
import '../widgets/user_avatar_widget.dart';
import 'private_chat_page.dart';
import 'user_search_page.dart';

class FriendListPage extends StatefulWidget {
  const FriendListPage({super.key});

  @override
  State<FriendListPage> createState() => _FriendListPageState();
}

class _FriendListPageState extends State<FriendListPage> {
  final _currentUser = FirebaseAuth.instance.currentUser;
  final _chatService = ChatService();
  final _searchCtrl = TextEditingController();
  bool _isSearching = false;
  String _searchQuery = '';
  String _lastPrefetchSignature = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _prefetchFriends(List<String> friendIds) async {
    final sig = friendIds.join(',');
    if (sig.isEmpty || sig == _lastPrefetchSignature) return;
    _lastPrefetchSignature = sig;
    await _chatService.prefetchUsers(friendIds);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final me = _currentUser;
    if (me == null) {
      return Scaffold(
        backgroundColor: NimexxColors.canvas,
        body: NimexxStateViews.emptyView(
          icon: Icons.login_rounded,
          title: 'Perlu Masuk Akun',
          subtitle: 'Masuk terlebih dahulu untuk melihat daftar teman.',
        ),
      );
    }

    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      appBar: AppBar(
        backgroundColor: NimexxColors.surface,
        elevation: 0,
        iconTheme: const IconThemeData(color: NimexxColors.textPrimary),
        title: _isSearching
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                style: NimexxTypography.body(),
                decoration: InputDecoration(
                  hintText: 'Cari nama teman...',
                  hintStyle: NimexxTypography.body(color: NimexxColors.textMuted),
                  border: InputBorder.none,
                ),
                onChanged: (v) =>
                    setState(() => _searchQuery = v.trim().toLowerCase()),
              )
            : Text('Daftar Teman', style: NimexxTypography.title()),
        actions: [
          IconButton(
            tooltip: _isSearching ? 'Tutup' : 'Cari teman',
            icon: Icon(
              _isSearching ? Icons.close_rounded : Icons.search_rounded,
              color: NimexxColors.textSecondary,
            ),
            onPressed: () {
              setState(() {
                _isSearching = !_isSearching;
                if (!_isSearching) {
                  _searchCtrl.clear();
                  _searchQuery = '';
                }
              });
            },
          ),
          IconButton(
            icon: const Icon(
              Icons.person_add_rounded,
              color: NimexxColors.accentBright,
            ),
            tooltip: 'Tambah Teman',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const UserSearchPage()),
              );
            },
          ),
          const SizedBox(width: 4),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: NimexxColors.borderSubtle),
        ),
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .doc(me.uid)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: 5,
              itemBuilder: (_, __) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: NimexxStateViews.shimmerBox(height: 64, radius: 12),
              ),
            );
          }

          if (!snapshot.hasData || !snapshot.data!.exists) {
            return NimexxStateViews.emptyView(
              icon: Icons.people_outline_rounded,
              title: 'Data Tidak Ditemukan',
              subtitle: 'Profil akun tidak ditemukan.',
            );
          }

          final userData =
              (snapshot.data!.data() as Map<String, dynamic>?) ?? const {};
          final friends = List<String>.from(userData['friends'] ?? []);

          if (friends.isEmpty) {
            return NimexxStateViews.emptyView(
              icon: Icons.people_outline_rounded,
              title: 'Belum Ada Teman',
              subtitle:
                  'Tambahkan teman lewat pencarian pengguna atau Global Chat.',
              actionLabel: 'Cari Pengguna',
              onAction: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const UserSearchPage()),
              ),
            );
          }

          unawaited(_prefetchFriends(friends));

          final filtered = friends.where((peerId) {
            if (_searchQuery.isEmpty) return true;
            final profile = _chatService.getCachedUser(peerId);
            final name = (profile?.displayName ?? '').toLowerCase();
            return name.contains(_searchQuery);
          }).toList();

          if (filtered.isEmpty) {
            return NimexxStateViews.emptyView(
              icon: Icons.search_off_rounded,
              title: 'Teman Tidak Ditemukan',
              subtitle: 'Tidak ada nama teman yang cocok dengan kata kunci itu.',
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: filtered.length,
            separatorBuilder: (_, __) => const Divider(
              color: NimexxColors.borderSubtle,
              height: 1,
              indent: 76,
            ),
            itemBuilder: (context, index) {
              final peerId = filtered[index];
              final profile = _chatService.getCachedUser(peerId);
              final peerName = profile?.displayName ?? 'Memuat...';
              final peerAvatar = profile?.photoUrl ?? '';
              final isOnline = profile?.isOnline == true;

              return ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                leading: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    UserAvatarWidget(
                      photoUrl: peerAvatar,
                      displayName: peerName,
                      radius: 24,
                    ),
                    if (isOnline)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: NimexxColors.success,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: NimexxColors.canvas,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                title: Text(
                  peerName,
                  style: NimexxTypography.subtitle(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  isOnline ? 'Online sekarang' : 'Teman Nimexx',
                  style: NimexxTypography.caption(
                    color: isOnline
                        ? NimexxColors.success
                        : NimexxColors.textMuted,
                  ),
                ),
                trailing: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: const BoxDecoration(
                    color: NimexxColors.accentSoft,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.chat_bubble_rounded,
                    color: NimexxColors.accentBright,
                    size: 18,
                  ),
                ),
                onTap: () {
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PrivateChatPage(
                        peerId: peerId,
                        peerName: peerName,
                        peerAvatar: peerAvatar,
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
