import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../service/history_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_anime_image.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/common/nimexx_state_view.dart';
import '../widgets/web_app_bar.dart';
import 'episode_page.dart';

class HistoryPage extends StatefulWidget {
  final bool embedded;

  const HistoryPage({super.key, this.embedded = false});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  final HistoryService _historyService = HistoryService();
  String _searchQuery = '';
  String? _streamUid;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _historyStream;
  Stream<DocumentSnapshot<Map<String, dynamic>>>? _userDocStream;

  void _ensureStreams(String uid) {
    if (_streamUid == uid && _historyStream != null && _userDocStream != null) {
      return;
    }
    _streamUid = uid;
    _historyStream = _historyService.getUserWatchHistoryStream(uid);
    _userDocStream =
        FirebaseFirestore.instance.collection('users').doc(uid).snapshots();
  }

  static DateTime? _parseTimestamp(dynamic val) {
    if (val == null) return null;
    if (val is Timestamp) return val.toDate();
    if (val is int) return DateTime.fromMillisecondsSinceEpoch(val);
    if (val is DateTime) return val;
    if (val is String) return DateTime.tryParse(val);
    return null;
  }

  void _onWebNavSelected(int index, BuildContext context) {
    final routes = [
      '/home',
      '/list',
      '/schedule',
      '/ongoing',
      '/genre',
      '/search',
      '/notifications',
      '/history',
    ];
    if (index >= 0 && index < routes.length) {
      Navigator.pushNamed(context, routes[index]);
    }
  }

  Widget _buildBody(BuildContext context) {
    final user = Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser;
    if (user == null) {
      return NimexxStateViews.emptyView(
        icon: Icons.login_rounded,
        title: 'Login Diperlukan',
        subtitle: 'Masuk untuk melacak riwayat episode terakhir yang kamu tonton.',
        actionLabel: 'Masuk Sekarang',
        onAction: () => Navigator.pushNamed(context, '/login'),
      );
    }

    final screenWidth = MediaQuery.of(context).size.width;
    final horizontalPad = screenWidth > 1200 ? 120.0 : 16.0;
    _ensureStreams(user.uid);

    return CustomScrollView(
      slivers: [
        if (kIsWeb && !widget.embedded)
          SliverToBoxAdapter(
            child: WebAppBar(
              selectedIndex: 7,
              onSelected: (index) => _onWebNavSelected(index, context),
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            horizontalPad,
            widget.embedded ? 12 : 20,
            horizontalPad,
            12,
          ),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                const Expanded(
                  child: NimexxSectionHeader(title: 'Riwayat Tontonan'),
                ),
                TextButton.icon(
                  onPressed: () => _showClearAllDialog(context, user.uid),
                  icon: const Icon(
                    Icons.delete_sweep_outlined,
                    size: 18,
                    color: NimexxColors.textSecondary,
                  ),
                  label: Text(
                    'Bersihkan',
                    style: NimexxTypography.caption(
                      color: NimexxColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPad),
          sliver: SliverToBoxAdapter(
            child: Column(
              children: [
                TextField(
                  onChanged: (value) => setState(() => _searchQuery = value),
                  style: NimexxTypography.body(color: NimexxColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Cari riwayat tontonan...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded),
                            onPressed: () => setState(() => _searchQuery = ''),
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 16),
                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: _historyStream,
                  builder: (context, snapshot) {
                    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      stream: _userDocStream,
                      builder: (context, userSnap) {
                        final firestoreItems = (snapshot.data?.docs ?? const [])
                            .map((d) => <String, dynamic>{
                                  'docId': d.id,
                                  ...d.data(),
                                })
                            .toList();
                        final userData = userSnap.data?.data();
                        final rawPublic = userData?['public_history'] ??
                            userData?['recent_history'] ??
                            userData?['history'];
                        final publicItems = rawPublic is List
                            ? rawPublic
                                  .whereType<Map>()
                                  .map((e) => Map<String, dynamic>.from(e))
                                  .toList()
                            : const <Map<String, dynamic>>[];
                        final localItems =
                            _historyService.getLocalWatchHistory(user.uid);

                        final mergedDocs =
                            HistoryService.mergeWatchHistorySources(
                          firestoreItems: firestoreItems,
                          publicItems: publicItems,
                          localItems: localItems,
                        );

                        if (snapshot.connectionState == ConnectionState.waiting &&
                            !snapshot.hasData &&
                            mergedDocs.isEmpty) {
                          return NimexxStateViews.listSkeleton(
                            count: 6,
                            shrinkWrap: true,
                          );
                        }

                        if (snapshot.hasError && mergedDocs.isEmpty) {
                          return NimexxStateViews.errorView(
                            message:
                                'Terjadi kesalahan saat mengambil riwayat tontonan.',
                            onRetry: () {
                              setState(() {
                                _streamUid = null;
                                _ensureStreams(user.uid);
                              });
                            },
                          );
                        }

                        if (mergedDocs.isEmpty) {
                          return NimexxStateViews.emptyView(
                            icon: Icons.history_rounded,
                            title: 'Belum Ada Riwayat',
                            subtitle:
                                'Anime dan episode yang sudah kamu tonton akan muncul di sini.',
                            actionLabel: 'Mulai Menonton',
                            onAction: () =>
                                Navigator.pushNamed(context, '/explore'),
                          );
                        }

                        final q = _searchQuery.toLowerCase();
                        final filteredDocs = q.isEmpty
                            ? mergedDocs
                            : mergedDocs.where((data) {
                                final title = (data['title'] ?? '')
                                    .toString()
                                    .toLowerCase();
                                final animeTitle = (data['animeTitle'] ?? '')
                                    .toString()
                                    .toLowerCase();
                                return title.contains(q) ||
                                    animeTitle.contains(q);
                              }).toList();

                        if (filteredDocs.isEmpty) {
                          return NimexxStateViews.emptyView(
                            icon: Icons.search_off_rounded,
                            title: 'Riwayat Tidak Ditemukan',
                            subtitle:
                                'Tidak ada judul yang cocok dengan "$_searchQuery".',
                            actionLabel: 'Reset Filter',
                            onAction: () => setState(() => _searchQuery = ''),
                          );
                        }

                        return ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: filteredDocs.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            return _buildHistoryCard(
                              filteredDocs[index],
                              user.uid,
                              context,
                            );
                          },
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: widget.embedded ? NimexxTokens.bottomBarClearance : 28,
          ),
        ),
      ],
    );
  }

  Widget _buildHistoryCard(
    Map<String, dynamic> data,
    String userId,
    BuildContext context,
  ) {
    final watchedAt = _parseTimestamp(
      data['watchedAt'] ??
          data['watchedAtMs'] ??
          data['timestamp'] ??
          data['createdAt'],
    );
    final docId = (data['docId'] ?? '').toString();
    final thumbUrl = (data['thumb'] ?? '').toString();
    final episodeId = (data['episodeId'] ?? '').toString();
    final title = (data['title'] ?? '-').toString();
    final animeTitle = (data['animeTitle'] ?? '-').toString();
    final lastPositionMs = (data['lastPositionMs'] as num?)?.toInt() ?? 0;
    final durationMs = (data['durationMs'] as num?)?.toInt() ?? 0;
    final progress = (durationMs > 0 && lastPositionMs >= 5000)
        ? (lastPositionMs / durationMs).clamp(0.0, 1.0)
        : 0.0;

    return NimexxAnimatedPress(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => EpisodePage(
            endpoint: episodeId,
            episodeTitle: title,
            animeTitle: animeTitle,
            thumbUrl: thumbUrl,
            animeEndpoint: data['animeEndpoint'],
          ),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: NimexxColors.surface,
          borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
          border: Border.all(color: NimexxColors.borderSubtle),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
              child: SizedBox(
                width: 66,
                height: 88,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    NimexxAnimeImage(
                      imageUrl: thumbUrl,
                      title: animeTitle,
                      endpoint: (data['animeEndpoint'] ?? '').toString(),
                      fit: BoxFit.cover,
                      memCacheWidth: 360,
                      fallback: Container(
                        color: NimexxColors.surfaceElevated,
                        child: const Icon(
                          Icons.movie_outlined,
                          color: NimexxColors.textMuted,
                          size: 24,
                        ),
                      ),
                    ),
                    Center(
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: NimexxColors.canvas.withValues(alpha: 0.72),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                    ),
                    if (progress > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 3,
                          backgroundColor: Colors.white24,
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            NimexxColors.accentBright,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    animeTitle,
                    style: NimexxTypography.subtitle(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    title,
                    style: NimexxTypography.caption(
                      color: NimexxColors.accentBright,
                    ).copyWith(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(
                        Icons.access_time_rounded,
                        size: 13,
                        color: NimexxColors.textMuted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        watchedAt != null
                            ? timeago.format(watchedAt, locale: 'id')
                            : 'Baru saja',
                        style: NimexxTypography.caption(),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(
                Icons.more_vert_rounded,
                color: NimexxColors.textSecondary,
                size: 20,
              ),
              color: NimexxColors.surfaceElevated,
              onSelected: (value) async {
                if (value == 'delete') {
                  final confirm =
                      await _showDeleteDialog(context, single: true);
                  if (confirm == true && context.mounted) {
                    await _deleteSingleHistory(
                      userId,
                      docId,
                      episodeId,
                      context,
                    );
                  }
                }
              },
              itemBuilder: (_) => [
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
    );
  }

  void _showClearAllDialog(
    BuildContext context,
    String userId,
  ) async {
    final confirm = await _showDeleteDialog(context, single: false);
    if (confirm == true && context.mounted) {
      await _clearAllHistory(userId, context);
    }
  }

  Future<bool?> _showDeleteDialog(
    BuildContext context, {
    required bool single,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: NimexxColors.surface,
        title: Row(
          children: [
            const Icon(
              Icons.delete_outline_rounded,
              color: NimexxColors.danger,
              size: 24,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                single ? 'Hapus Riwayat' : 'Bersihkan Semua Riwayat',
                style: NimexxTypography.title(),
              ),
            ),
          ],
        ),
        content: Text(
          single
              ? 'Item riwayat ini akan dihapus secara permanen.'
              : 'Seluruh riwayat tontonan akan dihapus secara permanen. Tindakan ini tidak dapat dibatalkan.',
          style: NimexxTypography.body(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: NimexxColors.accent,
              minimumSize: const Size(88, 42),
            ),
            child: Text(single ? 'Hapus' : 'Bersihkan'),
          ),
        ],
      ),
    );
  }

  Future<void> _clearAllHistory(
    String userId,
    BuildContext context,
  ) async {
    try {
      await _historyService.clearAllHistory(userId);
      if (mounted) setState(() {});
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Semua riwayat berhasil dibersihkan.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal membersihkan riwayat: $e')),
        );
      }
    }
  }

  Future<void> _deleteSingleHistory(
    String userId,
    String docId,
    String episodeId,
    BuildContext context,
  ) async {
    try {
      await _historyService.removeHistoryEntry(
        uid: userId,
        docId: docId,
        episodeId: episodeId,
      );
      if (mounted) setState(() {});

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Riwayat berhasil dihapus.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal menghapus riwayat: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return _buildBody(context);
    }

    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      appBar: !kIsWeb
          ? AppBar(
              backgroundColor: NimexxColors.canvas,
              title: const NimexxSectionHeader(
                title: 'Riwayat Tontonan',
                fontSize: 18,
              ),
            )
          : null,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: NimexxColors.canvasGradient),
        child: _buildBody(context),
      ),
    );
  }
}
