import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../service/messaging_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_state_view.dart';
import '../widgets/user_avatar_widget.dart';
import '../widgets/web_app_bar.dart';
import 'anime_detail_page.dart';
import 'private_chat_page.dart';

class NotificationPage extends StatefulWidget {
  const NotificationPage({super.key});

  @override
  State<NotificationPage> createState() => _NotificationPageState();
}

class _NotificationPageState extends State<NotificationPage> {
  bool _isBusy = false;

  void _onWebNavSelected(int index, BuildContext context) {
    final routes = [
      '/home',
      '/list',
      '/schedule',
      '/ongoing',
      '/genre',
      '/search',
      '/notifications',
    ];
    if (index < routes.length) {
      Navigator.pushNamed(context, routes[index]);
    }
  }

  CollectionReference<Map<String, dynamic>> _notificationsRef(String userId) {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('notifications');
  }

  Query<Map<String, dynamic>> _notificationsQuery(String userId) {
    return _notificationsRef(userId)
        .orderBy('timestamp', descending: true)
        .limit(80);
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final screenWidth = MediaQuery.of(context).size.width;

    if (user == null) {
      return Scaffold(
        backgroundColor: NimexxColors.canvas,
        body: NimexxStateViews.emptyView(
          icon: Icons.login_rounded,
          title: 'Perlu Masuk Akun',
          subtitle: 'Silakan masuk terlebih dahulu untuk melihat notifikasi kamu.',
          actionLabel: 'Masuk Sekarang',
          onAction: () => Navigator.pushNamed(context, kIsWeb ? '/login_web' : '/login'),
        ),
      );
    }

    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: kIsWeb
                ? WebAppBar(
                    selectedIndex: 6,
                    onSelected: (index) => _onWebNavSelected(index, context),
                  )
                : _buildMobileAppBar(context, user.uid),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: screenWidth > 1200 ? 200 : 16,
                vertical: 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (kIsWeb) ...[
                    _buildWebHeader(context, user.uid),
                    const SizedBox(height: 16),
                  ],
                  _buildNotificationsStream(user.uid, context),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileAppBar(BuildContext context, String userId) {
    return Container(
      decoration: const BoxDecoration(
        color: NimexxColors.surface,
        border: Border(bottom: BorderSide(color: NimexxColors.borderSubtle)),
      ),
      child: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: NimexxColors.textPrimary),
        title: Text('Notifikasi', style: NimexxTypography.title()),
        actions: [
          IconButton(
            tooltip: 'Tandai semua dibaca',
            onPressed: _isBusy ? null : () => _markAllAsRead(userId),
            icon: const Icon(
              Icons.done_all_rounded,
              color: NimexxColors.textSecondary,
              size: 22,
            ),
          ),
          IconButton(
            tooltip: 'Hapus semua',
            onPressed:
                _isBusy ? null : () => _showClearAllDialog(context, userId),
            icon: _isBusy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      color: NimexxColors.accentBright,
                      strokeWidth: 2,
                    ),
                  )
                : const Icon(
                    Icons.delete_sweep_rounded,
                    color: NimexxColors.textSecondary,
                    size: 22,
                  ),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget _buildWebHeader(BuildContext context, String userId) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Notifikasi', style: NimexxTypography.headline()),
            const SizedBox(height: 4),
            Text(
              'Pembaruan episode favorit, balasan komentar, dan pesan teman',
              style: NimexxTypography.body(color: NimexxColors.textSecondary),
            ),
          ],
        ),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: _isBusy ? null : () => _markAllAsRead(userId),
              style: OutlinedButton.styleFrom(
                foregroundColor: NimexxColors.textPrimary,
                side: const BorderSide(color: NimexxColors.borderSubtle),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
                ),
              ),
              icon: const Icon(Icons.done_all_rounded, size: 18),
              label: const Text('Tandai Dibaca'),
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              onPressed:
                  _isBusy ? null : () => _showClearAllDialog(context, userId),
              style: ElevatedButton.styleFrom(
                backgroundColor: NimexxColors.accent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
                ),
              ),
              icon: const Icon(Icons.delete_sweep_rounded, size: 18),
              label: const Text('Hapus Semua'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildNotificationsStream(String userId, BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _notificationsQuery(userId).snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Column(
            children: List.generate(
              5,
              (_) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: NimexxStateViews.shimmerBox(height: 84, radius: 12),
              ),
            ),
          );
        }

        if (snapshot.hasError) {
          return NimexxStateViews.errorView(
            title: 'Gagal Memuat Notifikasi',
            message: 'Periksa koneksi internet kamu dan coba lagi.',
            onRetry: () => setState(() {}),
          );
        }

        final docs = snapshot.data?.docs ?? [];
        if (docs.isEmpty) {
          return Padding(
            padding: const EdgeInsets.only(top: 40),
            child: NimexxStateViews.emptyView(
              icon: Icons.notifications_none_rounded,
              title: 'Belum Ada Notifikasi',
              subtitle:
                  'Episode baru anime favorit, pesan teman, dan balasan komentar akan muncul di sini.',
            ),
          );
        }

        return ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: docs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final doc = docs[index];
            return _buildNotificationCard(doc, doc.data(), userId, context);
          },
        );
      },
    );
  }

  Widget _buildLeadingVisual(Map<String, dynamic> data, bool isRead) {
    final type = (data['type'] ?? '').toString();
    final thumbUrl = (data['thumbUrl'] ?? '').toString().trim();

    if ((type == 'new_episode' || type == 'reply') && thumbUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
        child: SizedBox(
          width: 48,
          height: 64,
          child: CachedNetworkImage(
            imageUrl: thumbUrl,
            fit: BoxFit.cover,
            placeholder: (_, __) => Container(
              color: NimexxColors.surfaceElevated,
              child: const Icon(
                Icons.movie_outlined,
                color: NimexxColors.textMuted,
                size: 20,
              ),
            ),
            errorWidget: (_, __, ___) => Container(
              color: NimexxColors.surfaceElevated,
              child: const Icon(
                Icons.new_releases_rounded,
                color: NimexxColors.accentBright,
                size: 20,
              ),
            ),
          ),
        ),
      );
    }

    if (type == 'private_chat' || type == 'friend_request') {
      final fromName = (data['fromUsername'] ?? 'Teman').toString();
      final fromAvatar = (data['fromPhotoUrl'] ?? '').toString();
      return Stack(
        clipBehavior: Clip.none,
        children: [
          UserAvatarWidget(
            photoUrl: fromAvatar,
            displayName: fromName,
            radius: 23,
          ),
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: type == 'private_chat'
                    ? NimexxColors.accent
                    : NimexxColors.info,
                shape: BoxShape.circle,
                border: Border.all(color: NimexxColors.surface, width: 1.5),
              ),
              child: Icon(
                type == 'private_chat'
                    ? Icons.chat_bubble_rounded
                    : Icons.person_add_rounded,
                color: Colors.white,
                size: 10,
              ),
            ),
          ),
        ],
      );
    }

    return Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        color: isRead
            ? NimexxColors.surfaceElevated
            : NimexxColors.accentSoft,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
      ),
      child: Icon(
        type == 'new_episode'
            ? Icons.new_releases_rounded
            : Icons.notifications_active_rounded,
        color: isRead ? NimexxColors.textMuted : NimexxColors.accentBright,
        size: 22,
      ),
    );
  }

  Widget _buildNotificationCard(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
    Map<String, dynamic> data,
    String userId,
    BuildContext context,
  ) {
    final notifId = doc.id;
    final notifType = (data['type'] ?? '').toString();
    final isNewEpisode = notifType == 'new_episode';
    final prefixText = isNewEpisode
        ? (data['animeTitle'] ?? 'Update Anime').toString()
        : (data['fromUsername'] ?? 'Pengguna').toString();
    final message = (data['message'] ?? '').toString();
    final episodeTitle = (data['episodeTitle'] ?? '').toString();
    final timestamp = (data['timestamp'] as Timestamp?)?.toDate();
    final isRead = data['read'] == true;

    String badgeLabel = 'Info';
    if (notifType == 'new_episode') badgeLabel = 'Rilis Baru';
    if (notifType == 'private_chat') badgeLabel = 'Pesan Teman';
    if (notifType == 'friend_request') badgeLabel = 'Pertemanan';
    if (notifType == 'reply') badgeLabel = 'Balasan';

    return Container(
      decoration: BoxDecoration(
        color: isRead ? NimexxColors.surface : const Color(0xFF191D2A),
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        border: Border.all(
          color: isRead
              ? NimexxColors.borderSubtle
              : NimexxColors.accentBorder,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _handleNotificationTap(
            notifId,
            userId,
            isRead,
            data,
            context,
          ),
          borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildLeadingVisual(data, isRead),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: NimexxColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(
                                NimexxTokens.radiusXs,
                              ),
                            ),
                            child: Text(
                              badgeLabel,
                              style: NimexxTypography.caption(
                                color: isRead
                                    ? NimexxColors.textMuted
                                    : NimexxColors.accentBright,
                              ).copyWith(fontSize: 10.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (!isRead) ...[
                            const SizedBox(width: 6),
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: NimexxColors.accentBright,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                          const Spacer(),
                          if (timestamp != null)
                            Text(
                              timeago.format(timestamp, locale: 'id'),
                              style: NimexxTypography.caption(
                                color: NimexxColors.textMuted,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        prefixText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NimexxTypography.title().copyWith(fontSize: 14.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        message.isNotEmpty
                            ? message
                            : (episodeTitle.isNotEmpty
                                ? episodeTitle
                                : 'Lihat pembaruan'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: NimexxTypography.body(
                          color: NimexxColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  icon: const Icon(
                    Icons.more_vert_rounded,
                    color: NimexxColors.textMuted,
                    size: 18,
                  ),
                  color: NimexxColors.surfaceElevated,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                    side: const BorderSide(color: NimexxColors.borderSubtle),
                  ),
                  onSelected: (value) =>
                      _handleMenuAction(value, notifId, userId, context),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          const Icon(
                            Icons.delete_outline_rounded,
                            color: NimexxColors.danger,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Hapus',
                            style: NimexxTypography.body(
                              color: NimexxColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _markAllAsRead(String userId) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      final snap = await _notificationsRef(userId)
          .where('read', isEqualTo: false)
          .limit(150)
          .get();
      if (snap.docs.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Semua notifikasi sudah dibaca.')),
          );
        }
        return;
      }
      final batch = FirebaseFirestore.instance.batch();
      for (final doc in snap.docs) {
        batch.update(doc.reference, {'read': true});
      }
      await batch.commit();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Semua notifikasi ditandai dibaca.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memperbarui status: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handleNotificationTap(
    String notifId,
    String userId,
    bool isRead,
    Map<String, dynamic> data,
    BuildContext context,
  ) async {
    try {
      if (!isRead) {
        await _notificationsRef(userId).doc(notifId).update({'read': true});
      }

      final type = (data['type'] ?? '').toString();
      if (type == 'private_chat') {
        final peerId =
            (data['senderId'] ?? data['fromUserId'] ?? '').toString().trim();
        if (peerId.isNotEmpty && context.mounted) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PrivateChatPage(
                peerId: peerId,
                peerName: (data['fromUsername'] ?? 'Teman').toString(),
                peerAvatar: (data['fromPhotoUrl'] ?? '').toString(),
              ),
            ),
          );
        }
      } else if (type == 'friend_request') {
        final fromUserId = (data['fromUserId'] ?? '').toString().trim();
        if (fromUserId.isNotEmpty && context.mounted) {
          Navigator.pushNamed(context, '/public_profile', arguments: fromUserId);
        }
      } else if (type == 'new_episode') {
        final rawEndpoint =
            (data['animeEndpoint'] ?? data['endpoint'] ?? '').toString();
        final animeEndpoint = MessagingService.sanitizeEndpoint(rawEndpoint);
        if (animeEndpoint.isNotEmpty && context.mounted) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => AnimeDetailPage(
                endpoint: animeEndpoint,
                title: data['animeTitle']?.toString(),
              ),
            ),
          );
        }
      } else {
        final episodeId = (data['episodeId'] ?? '').toString().trim();
        if (episodeId.isNotEmpty && context.mounted) {
          final animeEp = MessagingService.sanitizeEndpoint(
            (data['animeEndpoint'] ?? '').toString(),
          );
          Navigator.pushNamed(
            context,
            '/episode',
            arguments: {
              'endpoint': episodeId,
              'episodeTitle': data['episodeTitle'] ?? '',
              'animeTitle': data['animeTitle'] ?? '',
              'thumbUrl': data['thumbUrl'] ?? '',
              'highlightCommentId': data['commentId'],
              'animeEndpoint': animeEp.isNotEmpty ? animeEp : null,
            },
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal membuka notifikasi: $e')),
        );
      }
    }
  }

  Future<void> _handleMenuAction(
    String action,
    String notifId,
    String userId,
    BuildContext context,
  ) async {
    if (action != 'delete') return;
    final confirm = await _showDeleteDialog(context, single: true);
    if (confirm != true) return;
    try {
      await _notificationsRef(userId).doc(notifId).delete();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Notifikasi dihapus')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal menghapus notifikasi: $e')),
        );
      }
    }
  }

  Future<void> _showClearAllDialog(BuildContext context, String userId) async {
    final confirm = await _showDeleteDialog(context, single: false);
    if (confirm != true) return;

    setState(() => _isBusy = true);
    try {
      final snapshot = await _notificationsRef(userId).get();
      final docs = snapshot.docs;
      for (var i = 0; i < docs.length; i += 400) {
        final batch = FirebaseFirestore.instance.batch();
        final end = (i + 400 < docs.length) ? i + 400 : docs.length;
        for (final doc in docs.sublist(i, end)) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Semua notifikasi telah dihapus')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal membersihkan notifikasi: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<bool?> _showDeleteDialog(
    BuildContext context, {
    required bool single,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: NimexxColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
            side: const BorderSide(color: NimexxColors.borderSubtle),
          ),
          title: Text(
            single ? 'Hapus Notifikasi' : 'Hapus Semua Notifikasi',
            style: NimexxTypography.title(),
          ),
          content: Text(
            single
                ? 'Notifikasi ini akan dihapus permanen.'
                : 'Semua notifikasi akan dihapus permanen.',
            style: NimexxTypography.body(color: NimexxColors.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(
                'Batal',
                style: NimexxTypography.body(color: NimexxColors.textSecondary),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: NimexxColors.accent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
                ),
              ),
              child: Text(single ? 'Hapus' : 'Hapus Semua'),
            ),
          ],
        );
      },
    );
  }
}
