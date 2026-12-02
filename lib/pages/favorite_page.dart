import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../service/favorite_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/common/nimexx_state_view.dart';
import '../widgets/web_app_bar.dart';
import 'anime_detail_mobile.dart';
import 'anime_detail_web.dart';

class FavoritePage extends StatefulWidget {
  final bool embedded;

  const FavoritePage({super.key, this.embedded = false});

  @override
  State<FavoritePage> createState() => _FavoritePageState();
}

class _FavoritePageState extends State<FavoritePage> {
  bool _isDeleting = false;
  String _selectedStatusFilter = 'all';

  Future<void> _deleteFavorite(String endpoint) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('favorites')
          .doc(endpoint.replaceAll('/', '__'))
          .delete();

      if (mounted) {
        _showSnackBar('Anime dihapus dari favorit.', NimexxColors.success);
      }
    } catch (e) {
      if (mounted) {
        _showSnackBar('Gagal menghapus anime: $e', NimexxColors.danger);
      }
    }
  }

  Future<void> _deleteAllFavorites() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    setState(() => _isDeleting = true);

    try {
      final favs = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('favorites')
          .get();

      final batch = FirebaseFirestore.instance.batch();
      for (var doc in favs.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();

      if (mounted) {
        _showSnackBar('Semua anime favorit berhasil dihapus.', NimexxColors.success);
      }
    } catch (e) {
      if (mounted) {
        _showSnackBar('Gagal menghapus semua favorit: $e', NimexxColors.danger);
      }
    } finally {
      if (mounted) setState(() => _isDeleting = false);
    }
  }

  void _showSnackBar(String message, Color accentColor) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: NimexxTypography.body(color: NimexxColors.textPrimary),
        ),
        backgroundColor: NimexxColors.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
          side: BorderSide(color: accentColor.withValues(alpha: 0.45)),
        ),
      ),
    );
  }

  Future<bool?> _showDeleteDialog({required bool deleteAll}) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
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
                deleteAll ? 'Hapus Semua Favorit' : 'Hapus dari Favorit',
                style: NimexxTypography.title(),
              ),
            ),
          ],
        ),
        content: Text(
          deleteAll
              ? 'Semua anime favorit akan dihapus secara permanen. Tindakan ini tidak dapat dibatalkan.'
              : 'Anime ini akan dihapus dari daftar favorit Anda.',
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
            child: Text(deleteAll ? 'Hapus Semua' : 'Hapus'),
          ),
        ],
      ),
    );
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
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return NimexxStateViews.emptyView(
        icon: Icons.login_rounded,
        title: 'Login Diperlukan',
        subtitle: 'Masuk dengan akun Anda untuk menyimpan dan melihat anime favorit.',
        actionLabel: 'Masuk Sekarang',
        onAction: () => Navigator.pushNamed(context, '/login'),
      );
    }

    final screenWidth = MediaQuery.of(context).size.width;
    final horizontalPad = screenWidth > 1200 ? 120.0 : 16.0;
    final favoriteStream = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('favorites')
        .orderBy('savedAt', descending: true)
        .snapshots();

    return CustomScrollView(
      slivers: [
        if (kIsWeb && !widget.embedded)
          SliverToBoxAdapter(
            child: WebAppBar(
              selectedIndex: -1,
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
                  child: NimexxSectionHeader(title: 'Anime Favorit & Watchlist'),
                ),
                TextButton.icon(
                  onPressed: _isDeleting
                      ? null
                      : () async {
                          final confirm =
                              await _showDeleteDialog(deleteAll: true);
                          if (confirm == true) {
                            await _deleteAllFavorites();
                          }
                        },
                  icon: _isDeleting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: NimexxColors.danger,
                          ),
                        )
                      : const Icon(
                          Icons.delete_sweep_outlined,
                          size: 18,
                          color: NimexxColors.textSecondary,
                        ),
                  label: Text(
                    'Hapus Semua',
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
          padding: EdgeInsets.fromLTRB(horizontalPad, 0, horizontalPad, 12),
          sliver: SliverToBoxAdapter(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final s in const [
                    ('all', 'Semua'),
                    ('watching', 'Sedang Ditonton'),
                    ('plan_to_watch', 'Rencana Tonton'),
                    ('completed', 'Tamat'),
                    ('on_hold', 'Ditunda'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(s.$2, style: const TextStyle(fontSize: 11.5)),
                        selected: _selectedStatusFilter == s.$1,
                        selectedColor: NimexxColors.accentBright,
                        backgroundColor: NimexxColors.surfaceElevated,
                        labelStyle: TextStyle(
                          color: _selectedStatusFilter == s.$1
                              ? Colors.white
                              : NimexxColors.textSecondary,
                        ),
                        onSelected: (_) =>
                            setState(() => _selectedStatusFilter = s.$1),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPad),
          sliver: SliverToBoxAdapter(
            child: StreamBuilder<QuerySnapshot>(
              stream: favoriteStream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return NimexxStateViews.posterGridSkeleton(
                    padding: EdgeInsets.zero,
                  );
                }

                if (snapshot.hasError) {
                  return NimexxStateViews.errorView(
                    message: 'Terjadi kesalahan saat mengambil daftar favorit.',
                    onRetry: () => setState(() {}),
                  );
                }

                final allFavorites = snapshot.data?.docs ?? [];
                final favorites = _selectedStatusFilter == 'all'
                    ? allFavorites
                    : allFavorites.where((doc) {
                        final data = doc.data() as Map<String, dynamic>;
                        return (data['watchStatus'] ?? 'watching') ==
                            _selectedStatusFilter;
                      }).toList();
                if (favorites.isEmpty) {
                  return NimexxStateViews.emptyView(
                    icon: Icons.favorite_border_rounded,
                    title: 'Belum Ada Favorit',
                    subtitle:
                        'Simpan anime kesukaanmu agar lebih mudah diakses dan dipantau updatenya.',
                    actionLabel: 'Jelajah Anime',
                    onAction: () => Navigator.pushNamed(context, '/explore'),
                  );
                }

                int crossAxisCount = 2;
                if (screenWidth > 1200) {
                  crossAxisCount = 5;
                } else if (screenWidth > 900) {
                  crossAxisCount = 4;
                } else if (screenWidth > 540) {
                  crossAxisCount = 3;
                }

                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    childAspectRatio: 0.60,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 16,
                  ),
                  itemCount: favorites.length,
                  itemBuilder: (context, index) =>
                      _buildAnimeCard(favorites[index]),
                );
              },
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

  Widget _buildAnimeCard(QueryDocumentSnapshot fav) {
    final data = fav.data() as Map<String, dynamic>;
    final title = (data['title'] ?? 'Tanpa Judul').toString();
    final endpoint = (data['endpoint'] ?? '').toString();
    final thumb = (data['thumb'] ?? '').toString();

    return NimexxAnimatedPress(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => kIsWeb
                ? AnimeDetailWeb(endpoint: endpoint, title: title)
                : AnimeDetailMobile(endpoint: endpoint, title: title),
          ),
        );
      },
      child: Container(
        decoration: BoxDecoration(
          color: NimexxColors.surface,
          borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
          border: Border.all(color: NimexxColors.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (thumb.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: thumb,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => const ColoredBox(
                        color: NimexxColors.surfaceElevated,
                      ),
                      errorWidget: (_, __, ___) => const ColoredBox(
                        color: NimexxColors.surfaceElevated,
                        child: Icon(
                          Icons.broken_image_outlined,
                          color: NimexxColors.textMuted,
                        ),
                      ),
                    )
                  else
                    const ColoredBox(
                      color: NimexxColors.surfaceElevated,
                      child: Icon(
                        Icons.movie_outlined,
                        color: NimexxColors.textMuted,
                      ),
                    ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            NimexxColors.canvas.withValues(alpha: 0.7),
                          ],
                          stops: const [0.55, 1.0],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: NimexxColors.canvas.withValues(alpha: 0.78),
                        shape: BoxShape.circle,
                        border: Border.all(color: NimexxColors.borderSubtle),
                      ),
                      child: PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        icon: const Icon(
                          Icons.more_vert_rounded,
                          color: NimexxColors.textPrimary,
                          size: 18,
                        ),
                        color: NimexxColors.surfaceElevated,
                        onSelected: (value) async {
                          if (value == 'delete') {
                            final confirm =
                                await _showDeleteDialog(deleteAll: false);
                            if (confirm == true) {
                              await _deleteFavorite(endpoint);
                            }
                          } else if (FavoriteService.watchlistStatuses
                              .contains(value)) {
                            await FavoriteService.setWatchlistStatus(
                              endpoint: endpoint,
                              status: value,
                            );
                          }
                        },
                        itemBuilder: (_) => [
                          for (final st in FavoriteService.watchlistStatuses)
                            PopupMenuItem(
                              value: st,
                              child: Text(
                                FavoriteService.watchlistLabel(st),
                                style: NimexxTypography.body(
                                  color: NimexxColors.textPrimary,
                                ),
                              ),
                            ),
                          const PopupMenuDivider(),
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
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: NimexxTypography.label().copyWith(fontSize: 13),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Builder(builder: (_) {
                    final st = (data['watchStatus'] ?? 'watching').toString();
                    final curEp = data['currentEp'];
                    final totEp = data['totalEp'];
                    final epText = (curEp != null && totEp != null)
                        ? ' • Ep $curEp/$totEp'
                        : '';
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: NimexxColors.accentSoft,
                        borderRadius: BorderRadius.circular(NimexxTokens.radiusXs),
                      ),
                      child: Text(
                        '${FavoriteService.watchlistLabel(st)}$epText',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NimexxTypography.caption(
                          color: NimexxColors.accentBright,
                        ).copyWith(fontSize: 10.5, fontWeight: FontWeight.w600),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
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
              title: Text('Anime Favorit', style: NimexxTypography.title()),
            )
          : null,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: NimexxColors.canvasGradient),
        child: _buildBody(context),
      ),
    );
  }
}
