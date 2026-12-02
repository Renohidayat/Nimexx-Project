import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../service/chat_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/common/nimexx_state_view.dart';
import '../widgets/user_avatar_widget.dart';
import 'friend_list_page.dart';
import 'global_chat_page.dart';
import 'private_chat_page.dart';

class ChatHistoryPage extends StatefulWidget {
  const ChatHistoryPage({super.key});

  @override
  State<ChatHistoryPage> createState() => _ChatHistoryPageState();
}

class _ChatHistoryPageState extends State<ChatHistoryPage> {
  final _chatService = ChatService();
  final _currentUser = FirebaseAuth.instance.currentUser;
  final _searchCtrl = TextEditingController();
  bool _isSearching = false;
  String _searchQuery = '';
  String _lastPrefetchSignature = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _prefetchPeersIfNeeded(List<String> peerIds) async {
    final sig = peerIds.join(',');
    if (sig.isEmpty || sig == _lastPrefetchSignature) return;
    _lastPrefetchSignature = sig;
    await _chatService.prefetchUsers(peerIds);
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
          subtitle: 'Masuk ke akun Nimexx untuk membuka obrolan teman.',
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
                  hintText: 'Cari obrolan atau teman...',
                  hintStyle: NimexxTypography.body(color: NimexxColors.textMuted),
                  border: InputBorder.none,
                ),
                onChanged: (val) =>
                    setState(() => _searchQuery = val.trim().toLowerCase()),
              )
            : const NimexxSectionHeader(
                title: 'Obrolan Teman',
                fontSize: 18,
              ),
        actions: [
          IconButton(
            tooltip: _isSearching ? 'Tutup pencarian' : 'Cari obrolan',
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
            tooltip: 'Nonton Bareng',
            icon: const Icon(
              Icons.live_tv_rounded,
              color: NimexxColors.accentBright,
            ),
            onPressed: () => Navigator.pushNamed(context, '/watch_party'),
          ),
          IconButton(
            tooltip: 'Global Chat',
            icon: const Icon(
              Icons.public_rounded,
              color: NimexxColors.textSecondary,
            ),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const GlobalChatPage()),
            ),
          ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: NimexxColors.borderSubtle),
        ),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: _chatService.getChatHistoryStream(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: 5,
              itemBuilder: (_, __) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: NimexxStateViews.shimmerBox(height: 68, radius: 12),
              ),
            );
          }

          if (snapshot.hasError) {
            return NimexxStateViews.errorView(
              title: 'Gagal Memuat Obrolan',
              message: 'Terjadi kesalahan saat membaca riwayat chat teman.',
              onRetry: () => setState(() {}),
            );
          }

          final docs = snapshot.data?.docs ?? const [];
          if (docs.isEmpty) {
            return NimexxStateViews.emptyView(
              icon: Icons.chat_bubble_outline_rounded,
              title: 'Belum Ada Obrolan',
              subtitle: 'Mulai obrolan pribadi dengan teman Nimexx kamu.',
              actionLabel: 'Pilih Teman',
              onAction: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const FriendListPage()),
              ),
            );
          }

          final peerIds = <String>[];
          final rows = <Map<String, dynamic>>[];

          for (final doc in docs) {
            final data = doc.data() as Map<String, dynamic>;
            final participants = List<String>.from(data['participants'] ?? []);
            final peerId = participants.firstWhere(
              (id) => id != me.uid,
              orElse: () => me.uid,
            );
            peerIds.add(peerId);
            final profile = _chatService.getCachedUser(peerId);
            final peerName = profile?.displayName ?? 'Memuat...';
            final lastMessage = (data['lastMessage'] ?? 'Pesan baru').toString();

            if (_searchQuery.isNotEmpty) {
              final hit =
                  peerName.toLowerCase().contains(_searchQuery) ||
                  lastMessage.toLowerCase().contains(_searchQuery);
              if (!hit) continue;
            }

            rows.add({
              'data': data,
              'peerId': peerId,
              'profile': profile,
              'lastMessage': lastMessage,
            });
          }

          unawaited(_prefetchPeersIfNeeded(peerIds));

          if (rows.isEmpty) {
            return NimexxStateViews.emptyView(
              icon: Icons.search_off_rounded,
              title: 'Tidak Ditemukan',
              subtitle: 'Tidak ada obrolan yang cocok dengan pencarianmu.',
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: rows.length,
            separatorBuilder: (_, __) => const Divider(
              color: NimexxColors.borderSubtle,
              height: 1,
              indent: 78,
            ),
            itemBuilder: (context, index) {
              final row = rows[index];
              final data = row['data'] as Map<String, dynamic>;
              final peerId = row['peerId'] as String;
              final profile = row['profile'] as ChatUserProfile?;
              final peerName = profile?.displayName ?? 'Pengguna';
              final peerAvatar = profile?.photoUrl ?? '';
              final lastMessage = row['lastMessage'] as String;
              final lastTimestamp = (data['lastTimestamp'] as Timestamp?)?.toDate();
              final isMeLast = data['lastSenderId'] == me.uid;

              final unreadCounts = data['unreadCounts'];
              final unreadCount =
                  (unreadCounts is Map && unreadCounts[me.uid] is num)
                      ? (unreadCounts[me.uid] as num).toInt()
                      : 0;

              final lastReadMap = data['lastReadAt'];
              final peerReadTs = (lastReadMap is Map && lastReadMap[peerId] is Timestamp)
                  ? (lastReadMap[peerId] as Timestamp).toDate()
                  : null;
              final isReadByPeer = isMeLast &&
                  peerReadTs != null &&
                  lastTimestamp != null &&
                  !peerReadTs.isBefore(lastTimestamp);

              final typingMap = data['typing'];
              final isPeerTyping =
                  typingMap is Map && typingMap[peerId] == true;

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
                      radius: 25,
                    ),
                    if (profile?.isOnline == true)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 13,
                          height: 13,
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
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        peerName,
                        style: NimexxTypography.subtitle().copyWith(
                          fontWeight:
                              unreadCount > 0 ? FontWeight.w700 : FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (lastTimestamp != null)
                      Text(
                        _formatTime(lastTimestamp),
                        style: NimexxTypography.caption(
                          color: unreadCount > 0
                              ? NimexxColors.accentBright
                              : NimexxColors.textMuted,
                        ),
                      ),
                  ],
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      if (isPeerTyping)
                        Expanded(
                          child: Text(
                            'Sedang mengetik...',
                            style: NimexxTypography.caption(
                              color: NimexxColors.success,
                            ),
                          ),
                        )
                      else ...[
                        if (isMeLast)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Icon(
                              isReadByPeer
                                  ? Icons.done_all_rounded
                                  : Icons.done_rounded,
                              size: 15,
                              color: isReadByPeer
                                  ? NimexxColors.info
                                  : NimexxColors.textMuted,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            lastMessage,
                            style: NimexxTypography.caption(
                              color: unreadCount > 0
                                  ? NimexxColors.textPrimary
                                  : NimexxColors.textSecondary,
                            ).copyWith(
                              fontWeight: unreadCount > 0
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                      if (unreadCount > 0) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: NimexxColors.accent,
                            borderRadius: BorderRadius.circular(
                              NimexxTokens.radiusPill,
                            ),
                          ),
                          child: Text(
                            unreadCount > 99 ? '99+' : '$unreadCount',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                onTap: () {
                  Navigator.push(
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
      floatingActionButton: FloatingActionButton(
        backgroundColor: NimexxColors.accent,
        foregroundColor: Colors.white,
        tooltip: 'Mulai obrolan baru',
        child: const Icon(Icons.chat_rounded),
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const FriendListPage()),
          );
        },
      ),
    );
  }

  String _formatTime(DateTime date) {
    final now = DateTime.now();
    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      return DateFormat('HH:mm').format(date);
    }
    final yesterday = now.subtract(const Duration(days: 1));
    if (date.year == yesterday.year &&
        date.month == yesterday.month &&
        date.day == yesterday.day) {
      return 'Kemarin';
    }
    return DateFormat('dd/MM/yy').format(date);
  }
}
