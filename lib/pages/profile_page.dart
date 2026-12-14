import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../service/app_lock_service.dart';
import '../service/auth_service.dart';
import '../service/comment_service.dart';
import '../service/favorite_service.dart';
import '../service/history_service.dart';
import '../service/notification_service.dart';
import '../service/rank_service.dart';
import '../service/remote_config_service.dart';
import '../service/schedule_reminder_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_anime_image.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/common/nimexx_poster_card.dart';
import '../widgets/common/nimexx_state_view.dart';
import '../widgets/moderation/account_deletion_dialog.dart';
import '../widgets/rank_badge_widget.dart';
import 'anime_detail_page.dart';
import 'chat_history_page.dart';
import 'edit_profile_page.dart';
import 'episode_page.dart';
import 'friend_list_page.dart';
import 'leaderboard_page.dart';
import 'nimexx_award_page.dart';
import 'privacy_policy_page.dart';

class ProfilePage extends StatefulWidget {
  final bool embedded;

  const ProfilePage({super.key, this.embedded = false});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _currentUser =
      Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser;
  final _historyService = HistoryService();
  late final CommentService _commentService;

  String? _cachedStreamUid;
  Stream<DocumentSnapshot<Map<String, dynamic>>>? _userDocStream;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _watchHistoryStream;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _favoritesStream;
  late final String _heroPhotoTag =
      'profile_photo_${_currentUser?.uid ?? 'guest'}_$hashCode';

  int _selectedTab = 0; // 0: Tontonan, 1: Favorit, 2: Komentar
  List<Map<String, dynamic>> _userComments = [];
  bool _isLoadingComments = true;

  @override
  void initState() {
    super.initState();
    _commentService = CommentService(NotificationService());
    if (_currentUser != null) {
      _ensureStreams(_currentUser.uid);
    }
    _loadComments();
    _syncHistoricalRank();
  }

  void _ensureStreams(String uid) {
    if (_cachedStreamUid == uid &&
        _userDocStream != null &&
        _watchHistoryStream != null &&
        _favoritesStream != null) {
      return;
    }
    _cachedStreamUid = uid;
    _userDocStream =
        FirebaseFirestore.instance.collection('users').doc(uid).snapshots();
    _watchHistoryStream = _historyService.getUserWatchHistoryStream(uid);
    _favoritesStream = FavoriteService.getUserFavoritesStream(uid);
  }

  void _syncHistoricalRank() {
    if (_currentUser != null) {
      RankService().syncUserHistoricalExp(_currentUser.uid);
    }
  }

  Future<void> _loadComments() async {
    final user =
        Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _isLoadingComments = false);
      return;
    }
    final comments = await _commentService.getUserComments(user.uid);
    if (mounted) {
      setState(() {
        _userComments = comments;
        _isLoadingComments = false;
      });
    }
  }

  String _formatAccountAge(DateTime? createdDate) {
    if (createdDate == null) return 'Member Baru';
    final days = DateTime.now().difference(createdDate).inDays;
    if (days < 30) {
      return days <= 0 ? 'Baru Bergabung' : '< 1 Bulan';
    }
    final months = (days / 30).floor();
    return '$months Bulan';
  }

  void _openPhotoPreview(
    BuildContext context,
    String photoUrl,
    String displayName,
  ) {
    if (photoUrl.isEmpty) return;
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierDismissible: true,
        barrierColor: NimexxColors.canvas.withValues(alpha: 0.94),
        pageBuilder: (context, _, __) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              leading: IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.pop(context),
              ),
              title: Text(displayName, style: NimexxTypography.title()),
            ),
            body: Center(
              child: Hero(
                tag: _heroPhotoTag,
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4.0,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
                    child: CachedNetworkImage(
                      imageUrl: photoUrl,
                      fit: BoxFit.contain,
                      placeholder: (_, __) => const Center(
                        child: CircularProgressIndicator(
                          color: NimexxColors.accentBright,
                        ),
                      ),
                      errorWidget: (_, __, ___) => const Icon(
                        Icons.broken_image_outlined,
                        size: 72,
                        color: NimexxColors.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_currentUser == null) {
      final prompt = NimexxStateViews.emptyView(
        icon: Icons.person_outline_rounded,
        title: 'Belum Masuk Akun',
        subtitle:
            'Masuk untuk menyimpan riwayat tontonan, favorit, dan peringkat XP.',
        actionLabel: 'Masuk Sekarang',
        onAction: () => Navigator.pushNamed(context, '/login'),
      );
      return widget.embedded
          ? prompt
          : Scaffold(backgroundColor: NimexxColors.canvas, body: prompt);
    }

    _ensureStreams(_currentUser.uid);
    final bodyContent = StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _userDocStream,
      builder: (context, snapshot) {
        if (snapshot.hasError && !snapshot.hasData) {
          return NimexxStateViews.errorView(
            title: 'Gagal Memuat Profil',
            message: 'Periksa koneksi internet Anda lalu coba muat ulang.',
            onRetry: () {
              setState(() {
                _cachedStreamUid = null;
                _ensureStreams(_currentUser.uid);
              });
            },
          );
        }
        if (!snapshot.hasData) {
          return NimexxStateViews.detailSkeleton();
        }

        final userData = snapshot.data!.data() ?? {};
        final photoUrl = (userData['photoUrl'] ?? _currentUser.photoURL ?? '')
            .toString();
        final displayName = (userData['displayName'] ??
                _currentUser.displayName ??
                'Pengguna')
            .toString();
        final username = (userData['username'] ?? '').toString();
        final bio = (userData['bio'] ?? '').toString();
        final friends = userData['friends'] ?? [];
        final role = (userData['role'] ?? '').toString();

        final userLevel = userData['level'] as int? ?? 1;
        final userExp = userData['exp'] as int? ?? 0;
        final activeBadge = (userData['active_badge'] ?? 'E').toString();
        final unlockedBadges =
            List<dynamic>.from(userData['unlocked_badges'] ?? ['E']);
        final rankInfo = RankService.getRankForLevel(userLevel);
        final expNeeded = RankService.getExpForNextLevel(userLevel);
        final expProgress =
            expNeeded > 0 ? (userExp / expNeeded).clamp(0.0, 1.0) : 0.0;

        final createdAt = (userData['createdAt'] as Timestamp?)?.toDate() ??
            _currentUser.metadata.creationTime;
        final accountAge = _formatAccountAge(createdAt);

        return RefreshIndicator(
          onRefresh: () async {
            await Future.wait([
              _loadComments(),
              RankService()
                  .syncUserHistoricalExp(_currentUser.uid, force: true),
            ]);
          },
          color: NimexxColors.accentBright,
          backgroundColor: NimexxColors.surface,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              SliverAppBar(
                expandedHeight: 240,
                pinned: true,
                automaticallyImplyLeading: !widget.embedded,
                backgroundColor: NimexxColors.canvas,
                leading: !widget.embedded && Navigator.canPop(context)
                    ? IconButton(
                        icon: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          size: 20,
                        ),
                        onPressed: () => Navigator.pop(context),
                      )
                    : null,
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: NimexxIconButton(
                      icon: Icons.edit_rounded,
                      size: 40,
                      iconSize: 18,
                      tooltip: 'Edit Profil',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const EditProfilePage(),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 14),
                    child: NimexxIconButton(
                      icon: Icons.logout_rounded,
                      size: 40,
                      iconSize: 18,
                      iconColor: NimexxColors.danger,
                      backgroundColor: NimexxColors.dangerSoft,
                      borderColor: NimexxColors.danger.withValues(alpha: 0.3),
                      tooltip: 'Keluar',
                      onTap: () => _showLogoutDialog(context),
                    ),
                  ),
                ],
                flexibleSpace: FlexibleSpaceBar(
                  background: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (photoUrl.isNotEmpty)
                        CachedNetworkImage(
                          imageUrl: photoUrl,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) =>
                              const ColoredBox(color: NimexxColors.surface),
                        )
                      else
                        const ColoredBox(color: NimexxColors.surface),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: NimexxColors.heroBottomScrim,
                        ),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: GestureDetector(
                            onTap: () => _openPhotoPreview(
                              context,
                              photoUrl,
                              displayName,
                            ),
                            child: Hero(
                              tag: _heroPhotoTag,
                              child: Stack(
                                alignment: Alignment.bottomRight,
                                children: [
                                  Container(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: NimexxColors.accentBright,
                                        width: 3,
                                      ),
                                    ),
                                    child: CircleAvatar(
                                      radius: 46,
                                      backgroundImage: photoUrl.isNotEmpty
                                          ? CachedNetworkImageProvider(photoUrl)
                                          : null,
                                      backgroundColor:
                                          NimexxColors.surfaceElevated,
                                      child: photoUrl.isEmpty
                                          ? Text(
                                              displayName.isNotEmpty
                                                  ? displayName[0].toUpperCase()
                                                  : '?',
                                              style: NimexxTypography
                                                  .displayLarge(),
                                            )
                                          : null,
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.all(5),
                                    decoration: const BoxDecoration(
                                      color: NimexxColors.accent,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.verified_rounded,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        displayName,
                        style: NimexxTypography.headline(),
                        textAlign: TextAlign.center,
                      ),
                      if (username.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          '@$username',
                          style: NimexxTypography.body(
                            color: NimexxColors.textSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      GestureDetector(
                        onTap: () => RankOverviewBottomSheet.show(
                          context,
                          uid: _currentUser.uid,
                          currentLevel: userLevel,
                          currentExp: userExp,
                          currentActiveBadge: activeBadge,
                          unlockedBadges: unlockedBadges,
                          onBadgeChanged: () => setState(() {}),
                        ),
                        child: RankBadgeWidget(
                          rankCode: activeBadge,
                          level: userLevel,
                          compact: false,
                          hero: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: NimexxColors.surface,
                          borderRadius:
                              BorderRadius.circular(NimexxTokens.radiusPill),
                          border: Border.all(color: NimexxColors.borderSubtle),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.people_alt_rounded,
                              size: 14,
                              color: NimexxColors.accentBright,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${friends.length} Teman',
                              style: NimexxTypography.caption(
                                color: NimexxColors.textPrimary,
                              ),
                            ),
                            Container(
                              margin:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              width: 4,
                              height: 4,
                              decoration: const BoxDecoration(
                                color: NimexxColors.textMuted,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const Icon(
                              Icons.schedule_rounded,
                              size: 14,
                              color: NimexxColors.info,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'Aktif $accountAge',
                              style: NimexxTypography.caption(
                                color: NimexxColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Quick Menu Shortcuts (Easy Access Flow)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            NimexxFilterChip(
                              label: 'Obrolan',
                              icon: Icons.chat_bubble_outline_rounded,
                              selected: false,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const ChatHistoryPage(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            NimexxFilterChip(
                              label: 'Teman',
                              icon: Icons.people_outline_rounded,
                              selected: false,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const FriendListPage(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            NimexxFilterChip(
                              label: 'Peringkat',
                              icon: Icons.emoji_events_outlined,
                              selected: false,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const LeaderboardPage(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            NimexxFilterChip(
                              label: 'Notifikasi',
                              icon: Icons.notifications_outlined,
                              selected: false,
                              onTap: () => Navigator.pushNamed(
                                context,
                                '/notifications',
                              ),
                            ),
                            const SizedBox(width: 8),
                            NimexxFilterChip(
                              label: 'Privasi',
                              icon: Icons.shield_outlined,
                              selected: false,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const PrivacyPolicyPage(),
                                ),
                              ),
                            ),
                            if (role == 'admin') ...[
                              const SizedBox(width: 8),
                              NimexxFilterChip(
                                label: 'Panel Admin',
                                icon: Icons.admin_panel_settings_outlined,
                                selected: true,
                                onTap: () => Navigator.pushNamed(
                                  context,
                                  '/admin/dashboard',
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Bio Card
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: NimexxColors.surface,
                          borderRadius:
                              BorderRadius.circular(NimexxTokens.radiusLg),
                          border: Border.all(color: NimexxColors.borderSubtle),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: NimexxColors.accentSoft,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.format_quote_rounded,
                                color: NimexxColors.accentBright,
                                size: 16,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'BIO',
                                    style: NimexxTypography.caption(
                                      color: NimexxColors.textMuted,
                                    ).copyWith(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.8,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    bio.isNotEmpty
                                        ? bio
                                        : 'Belum ada bio. Ketuk ikon edit untuk menulis bio.',
                                    style: NimexxTypography.body(
                                      color: bio.isNotEmpty
                                          ? NimexxColors.textPrimary
                                          : NimexxColors.textMuted,
                                    ).copyWith(fontSize: 13.5),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      // Rank & EXP Progress Card
                      NimexxAnimatedPress(
                        onTap: () => RankOverviewBottomSheet.show(
                          context,
                          uid: _currentUser.uid,
                          currentLevel: userLevel,
                          currentExp: userExp,
                          currentActiveBadge: activeBadge,
                          unlockedBadges: unlockedBadges,
                          onBadgeChanged: () => setState(() {}),
                        ),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                NimexxColors.surface,
                                rankInfo.primaryColor.withValues(alpha: 0.14),
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius:
                                BorderRadius.circular(NimexxTokens.radiusLg),
                            border: Border.all(
                              color: rankInfo.primaryColor.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: SizedBox(
                                      width: 42,
                                      height: 42,
                                      child: Image.asset(
                                        rankInfo.assetImage,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => Container(
                                          color: rankInfo.primaryColor
                                              .withValues(alpha: 0.2),
                                          child: Icon(
                                            rankInfo.icon,
                                            color: rankInfo.primaryColor,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${rankInfo.badgeName} • Level $userLevel',
                                          style: NimexxTypography.subtitle(),
                                        ),
                                        Text(
                                          rankInfo.title,
                                          style: NimexxTypography.caption(),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: rankInfo.primaryColor
                                          .withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: rankInfo.primaryColor
                                            .withValues(alpha: 0.4),
                                      ),
                                    ),
                                    child: Text(
                                      'Badge',
                                      style: NimexxTypography.caption(
                                        color: rankInfo.primaryColor,
                                      ).copyWith(fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Progres EXP Level $userLevel',
                                    style: NimexxTypography.caption(),
                                  ),
                                  Text(
                                    '$userExp / $expNeeded EXP (${(expProgress * 100).toInt()}%)',
                                    style: NimexxTypography.numeric(
                                      fontSize: 11.5,
                                      color: NimexxColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value: expProgress,
                                  minHeight: 6,
                                  backgroundColor: NimexxColors.surfaceElevated,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    rankInfo.primaryColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      // 4 Stat Summary Card
                      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                        stream: _watchHistoryStream,
                        builder: (context, histSnap) {
                          final rawPublicHist = userData['public_history'] ??
                              userData['recent_history'] ??
                              userData['history'];
                          final publicHist = rawPublicHist is List
                              ? rawPublicHist
                                    .whereType<Map>()
                                    .map((e) => Map<String, dynamic>.from(e))
                                    .toList()
                              : const <Map<String, dynamic>>[];
                          final firestoreHist = (histSnap.data?.docs ?? const [])
                              .map((d) => <String, dynamic>{
                                    'docId': d.id,
                                    ...d.data(),
                                  })
                              .toList();
                          final mergedHistCount =
                              HistoryService.mergeWatchHistorySources(
                            firestoreItems: firestoreHist,
                            publicItems: publicHist,
                            localItems: _historyService
                                .getLocalWatchHistory(_currentUser.uid),
                          ).length;
                          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                            stream: _favoritesStream,
                            builder: (context, favSnap) {
                              final favCount = favSnap.data?.docs.length ?? 0;
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                  horizontal: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: NimexxColors.surface,
                                  borderRadius: BorderRadius.circular(
                                    NimexxTokens.radiusLg,
                                  ),
                                  border: Border.all(
                                    color: NimexxColors.borderSubtle,
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceAround,
                                  children: [
                                    _buildStatItem(
                                      'Tontonan',
                                      '$mergedHistCount',
                                      Icons.play_circle_fill_rounded,
                                    ),
                                    _buildStatDivider(),
                                    _buildStatItem(
                                      'Favorit',
                                      '$favCount',
                                      Icons.bookmark_rounded,
                                    ),
                                    _buildStatDivider(),
                                    _buildStatItem(
                                      'Komentar',
                                      '${_userComments.length}',
                                      Icons.chat_bubble_rounded,
                                    ),
                                    _buildStatDivider(),
                                    _buildStatItem(
                                      'Akun',
                                      accountAge,
                                      Icons.schedule_rounded,
                                    ),
                                  ],
                                ),
                              );
                            },
                          );
                        },
                      ),
                      const SizedBox(height: 14),
                      _buildFeatureAndSecurityStrip(
                        uid: _currentUser.uid,
                        displayName: displayName,
                        photoUrl: photoUrl,
                        userLevel: userLevel,
                        rankCode: activeBadge,
                      ),
                      const SizedBox(height: 14),
                      // Segmented Activity Tabs
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: NimexxColors.surface,
                          borderRadius:
                              BorderRadius.circular(NimexxTokens.radiusMd),
                          border: Border.all(color: NimexxColors.borderSubtle),
                        ),
                        child: Row(
                          children: [
                            _buildTabButton(0, 'Tontonan', Icons.play_arrow_rounded),
                            _buildTabButton(1, 'Favorit', Icons.favorite_rounded),
                            _buildTabButton(
                              2,
                              'Komentar (${_userComments.length})',
                              Icons.chat_bubble_outline_rounded,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
              _buildSelectedTabContent(_currentUser.uid, userData: userData),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: widget.embedded
                      ? NimexxTokens.bottomBarClearance
                      : 36,
                ),
              ),
            ],
          ),
        );
      },
    );

    if (widget.embedded) {
      return DecoratedBox(
        decoration: const BoxDecoration(gradient: NimexxColors.canvasGradient),
        child: bodyContent,
      );
    }

    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: NimexxColors.canvasGradient),
        child: bodyContent,
      ),
    );
  }

  Widget _buildStatItem(String label, String value, IconData icon) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: NimexxColors.accentBright),
            const SizedBox(width: 4),
            Text(value, style: NimexxTypography.numeric(fontSize: 15)),
          ],
        ),
        const SizedBox(height: 3),
        Text(label, style: NimexxTypography.caption(color: NimexxColors.textMuted)),
      ],
    );
  }

  Widget _buildStatDivider() {
    return Container(height: 24, width: 1, color: NimexxColors.borderSubtle);
  }

  Widget _buildTabButton(int index, String label, IconData icon) {
    final isSelected = _selectedTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() => _selectedTab = index);
          if (index == 2) _loadComments();
        },
        child: AnimatedContainer(
          duration: NimexxTokens.animFast,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? NimexxColors.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: isSelected ? Colors.white : NimexxColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: NimexxTypography.caption(
                    color: isSelected ? Colors.white : NimexxColors.textSecondary,
                  ).copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedTabContent(
    String uid, {
    Map<String, dynamic> userData = const {},
  }) {
    switch (_selectedTab) {
      case 0:
        return _buildWatchHistorySliver(uid, userData: userData);
      case 1:
        return _buildFavoritesSliver(uid);
      case 2:
        return _buildCommentsSliver();
      default:
        return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
  }

  Widget _buildWatchHistorySliver(
    String uid, {
    Map<String, dynamic> userData = const {},
  }) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _watchHistoryStream,
      builder: (context, snapshot) {
        final firestoreItems = (snapshot.data?.docs ?? const [])
            .map((d) => <String, dynamic>{'docId': d.id, ...d.data()})
            .toList();
        final rawPublic = userData['public_history'] ??
            userData['recent_history'] ??
            userData['history'];
        final publicItems = rawPublic is List
            ? rawPublic
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
            : const <Map<String, dynamic>>[];
        final localItems = _historyService.getLocalWatchHistory(uid);
        final docs = HistoryService.mergeWatchHistorySources(
          firestoreItems: firestoreItems,
          publicItems: publicItems,
          localItems: localItems,
        );

        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData &&
            docs.isEmpty) {
          return SliverToBoxAdapter(
            child: NimexxStateViews.listSkeleton(count: 4, shrinkWrap: true),
          );
        }

        if (docs.isEmpty) {
          return _buildEmptySliver(
            Icons.play_circle_outline_rounded,
            'Belum ada riwayat tontonan.',
          );
        }

        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final item = docs[index];
                final episodeTitle = (item['title'] ?? 'Episode').toString();
                final animeTitle = (item['animeTitle'] ?? 'Anime').toString();
                final thumb = (item['thumb'] ?? '').toString();
                final episodeId = (item['episodeId'] ?? '').toString();
                final animeEndpoint = (item['animeEndpoint'] ?? '').toString();
                final watchedAt = _parseDateTime(
                  item['watchedAt'] ??
                      item['watchedAtMs'] ??
                      item['timestamp'] ??
                      item['createdAt'],
                );
                final timeStr = watchedAt != null
                    ? timeago.format(watchedAt, locale: 'id')
                    : '';

                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: NimexxColors.surface,
                    borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                    border: Border.all(color: NimexxColors.borderSubtle),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(10),
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
                      child: SizedBox(
                        width: 76,
                        height: 54,
                        child: NimexxAnimeImage(
                          imageUrl: thumb,
                          title: animeTitle,
                          endpoint: animeEndpoint,
                          fit: BoxFit.cover,
                          fallback: const ColoredBox(
                            color: NimexxColors.surfaceElevated,
                            child: Icon(Icons.movie_outlined),
                          ),
                        ),
                      ),
                    ),
                    title: Text(
                      animeTitle,
                      style: NimexxTypography.subtitle().copyWith(fontSize: 14),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 2),
                        Text(
                          episodeTitle,
                          style: NimexxTypography.caption(
                            color: NimexxColors.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (timeStr.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            timeStr,
                            style: NimexxTypography.caption(
                              color: NimexxColors.accentBright,
                            ).copyWith(fontSize: 11),
                          ),
                        ],
                      ],
                    ),
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      color: NimexxColors.textMuted,
                    ),
                    onTap: () {
                      if (episodeId.isNotEmpty) {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => EpisodePage(
                              endpoint: episodeId,
                              episodeTitle: episodeTitle,
                              animeTitle: animeTitle,
                              thumbUrl: thumb,
                              animeEndpoint: animeEndpoint.isNotEmpty
                                  ? animeEndpoint
                                  : null,
                            ),
                          ),
                        );
                      }
                    },
                  ),
                );
              },
              childCount: docs.length,
            ),
          ),
        );
      },
    );
  }

  Widget _buildFavoritesSliver(String uid) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _favoritesStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return SliverToBoxAdapter(
            child: NimexxStateViews.posterGridSkeleton(
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
          );
        }

        final docs = List.of(snapshot.data?.docs ?? []);
        docs.sort((a, b) {
          final aTime = _parseDateTime(
            a.data()['savedAt'] ?? a.data()['timestamp'] ?? a.data()['createdAt'],
          );
          final bTime = _parseDateTime(
            b.data()['savedAt'] ?? b.data()['timestamp'] ?? b.data()['createdAt'],
          );
          if (aTime == null && bTime == null) return 0;
          if (aTime == null) return 1;
          if (bTime == null) return -1;
          return bTime.compareTo(aTime);
        });

        if (docs.isEmpty) {
          return _buildEmptySliver(
            Icons.bookmark_border_rounded,
            'Belum ada anime favorit yang disimpan.',
          );
        }

        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              childAspectRatio: 0.58,
              crossAxisSpacing: 12,
              mainAxisSpacing: 14,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final fav = docs[index].data();
                final title = (fav['title'] ?? 'Anime').toString();
                final endpoint = (fav['endpoint'] ?? '').toString();
                final thumb = (fav['thumb'] ?? '').toString();

                return NimexxPosterCard(
                  title: title,
                  endpoint: endpoint,
                  imageUrl: thumb,
                  onTap: () {
                    if (endpoint.isNotEmpty) {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AnimeDetailPage(
                            endpoint: endpoint,
                            title: title,
                          ),
                        ),
                      );
                    }
                  },
                );
              },
              childCount: docs.length,
            ),
          ),
        );
      },
    );
  }

  Widget _buildCommentsSliver() {
    if (_isLoadingComments) {
      return SliverToBoxAdapter(
        child: NimexxStateViews.listSkeleton(count: 4, shrinkWrap: true),
      );
    }

    if (_userComments.isEmpty) {
      return _buildEmptySliver(
        Icons.chat_bubble_outline_rounded,
        'Belum ada riwayat komentar.',
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final comment = _userComments[index];
            final content = (comment['content'] ?? '').toString();
            final animeTitle = (comment['animeTitle'] ?? 'Anime').toString();
            final episodeTitle =
                (comment['episodeTitle'] ?? 'Episode').toString();
            final episodeId = (comment['episodeId'] ?? '').toString();
            final thumbUrl = (comment['thumbUrl'] ?? '').toString();
            final commentDate = _parseDateTime(comment['timestamp']);
            final timeStr = commentDate != null
                ? timeago.format(commentDate, locale: 'id')
                : '';

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: NimexxColors.surface,
                borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                border: Border.all(color: NimexxColors.borderSubtle),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
                    child: SizedBox(
                      width: 62,
                      height: 84,
                      child: NimexxAnimeImage(
                        imageUrl: thumbUrl,
                        title: animeTitle,
                        endpoint: episodeId,
                        fit: BoxFit.cover,
                        fallback: const ColoredBox(
                          color: NimexxColors.surfaceElevated,
                          child: Icon(
                            Icons.movie_outlined,
                            color: NimexxColors.accentBright,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                animeTitle,
                                style: NimexxTypography.subtitle()
                                    .copyWith(fontSize: 14),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (timeStr.isNotEmpty)
                              Text(timeStr, style: NimexxTypography.caption()),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: NimexxColors.accentSoft,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            episodeTitle,
                            style: NimexxTypography.caption(
                              color: NimexxColors.accentBright,
                            ).copyWith(fontSize: 10.5, fontWeight: FontWeight.w700),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          content,
                          style: NimexxTypography.body(
                            color: NimexxColors.textPrimary,
                          ).copyWith(fontSize: 13),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (episodeId.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => EpisodePage(
                                    endpoint: episodeId,
                                    episodeTitle: episodeTitle,
                                    animeTitle: animeTitle,
                                    thumbUrl: thumbUrl,
                                  ),
                                ),
                              ),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(44, 34),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('Buka Episode'),
                                  SizedBox(width: 4),
                                  Icon(Icons.arrow_forward_rounded, size: 14),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
          childCount: _userComments.length,
        ),
      ),
    );
  }

  Widget _buildEmptySliver(IconData icon, String message) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
        child: NimexxStateViews.emptyView(
          icon: icon,
          title: 'Belum Ada Aktivitas',
          subtitle: message,
        ),
      ),
    );
  }

  Future<void> _openAwardShowcase({
    required String uid,
    required String displayName,
    required String photoUrl,
    required int userLevel,
    required String rankCode,
  }) {
    return NimexxAwardPage.openForUser(
      context,
      uid: uid,
      displayName: displayName,
      photoUrl: photoUrl,
      userLevel: userLevel,
      rankCode: rankCode,
      commentCount: _userComments.length,
      year: RemoteConfigService.awardEventYear,
    );
  }

  Widget _buildFeatureAndSecurityStrip({
    required String uid,
    required String displayName,
    required String photoUrl,
    required int userLevel,
    required String rankCode,
  }) {
    final isEventActive = RemoteConfigService.isAwardEventActive;
    final awardYear = RemoteConfigService.awardEventYear;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NimexxAwardBannerCard(
          year: awardYear,
          isEventActive: isEventActive,
          onOpenAward: () => _openAwardShowcase(
            uid: uid,
            displayName: displayName,
            photoUrl: photoUrl,
            userLevel: userLevel,
            rankCode: rankCode,
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ListenableBuilder(
                listenable: AppLockService.instance,
                builder: (_, __) {
                  final lockedOn = AppLockService.instance.isLockEnabled;
                  return ActionChip(
                    avatar: Icon(
                      lockedOn ? Icons.lock_rounded : Icons.lock_open_rounded,
                      size: 16,
                      color: lockedOn ? NimexxColors.success : Colors.white70,
                    ),
                    label: Text(
                      lockedOn ? 'Kunci App: Aktif' : 'Kunci App',
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                    backgroundColor: NimexxColors.surface,
                    side: const BorderSide(color: NimexxColors.borderSubtle),
                    onPressed: _openAppLockSettingsDialog,
                  );
                },
              ),
              const SizedBox(width: 8),
              ActionChip(
                avatar: const Icon(Icons.notifications_active_outlined,
                    size: 16, color: NimexxColors.warning),
                label: Text(
                    !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
                        ? 'Pengingat Rilis'
                        : 'Widget & Pengingat',
                    style: const TextStyle(color: Colors.white, fontSize: 12)),
                backgroundColor: NimexxColors.surface,
                side: const BorderSide(color: NimexxColors.borderSubtle),
                onPressed: () async {
                  final today = await ScheduleReminderService.instance
                      .syncTodayWidgetAndReminders();
                  if (!mounted) return;
                  final isIos =
                      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        today.isEmpty
                            ? (isIos
                                ? 'Pengingat jadwal diperbarui (belum ada rilis favorit hari ini).'
                                : 'Widget Home diperbarui (belum ada rilis favorit hari ini).')
                            : (isIos
                                ? 'Pengingat rilis disinkronkan (${today.length} anime hari ini).'
                                : 'Widget Home disinkronkan (${today.length} anime hari ini).'),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 8),
              ActionChip(
                avatar: const Icon(
                  Icons.delete_forever_outlined,
                  size: 16,
                  color: NimexxColors.danger,
                ),
                label: const Text(
                  'Hapus Akun',
                  style: TextStyle(color: NimexxColors.danger, fontSize: 12),
                ),
                backgroundColor: NimexxColors.surface,
                side: BorderSide(
                  color: NimexxColors.danger.withValues(alpha: 0.35),
                ),
                onPressed: () => AccountDeletionDialog.show(context),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openAppLockSettingsDialog() async {
    final svc = AppLockService.instance;
    if (svc.isLockEnabled) {
      // Verify identity (biometric or current PIN) before turning off App Lock
      bool verified = false;
      if (svc.isBiometricPreferred) {
        verified = await svc.unlockWithBiometric();
      }
      if (!verified && mounted) {
        final verifyPinCtrl = TextEditingController();
        String? errMsg;
        verified = await showDialog<bool>(
              context: context,
              builder: (ctx) => StatefulBuilder(
                builder: (ctx, setDialogState) => AlertDialog(
                  backgroundColor: NimexxColors.surface,
                  title: Text(
                    'Verifikasi Nonaktifkan Kunci',
                    style: NimexxTypography.title(),
                  ),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Masukkan PIN Anda saat ini untuk menonaktifkan Kunci Aplikasi.',
                        style: NimexxTypography.body(),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: verifyPinCtrl,
                        keyboardType: TextInputType.number,
                        obscureText: true,
                        maxLength: 6,
                        decoration: InputDecoration(
                          hintText: 'PIN saat ini',
                          errorText: errMsg,
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Batal'),
                    ),
                    ElevatedButton(
                      onPressed: () {
                        if (svc.verifyPin(verifyPinCtrl.text)) {
                          Navigator.pop(ctx, true);
                        } else {
                          setDialogState(() => errMsg = 'PIN salah.');
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: NimexxColors.accent,
                      ),
                      child: const Text('Nonaktifkan'),
                    ),
                  ],
                ),
              ),
            ) ??
            false;
      }
      if (verified) await svc.disableLock();
      return;
    }

    final pinCtrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NimexxColors.surface,
        title: Text('Aktifkan Kunci App', style: NimexxTypography.title()),
        content: TextField(
          controller: pinCtrl,
          keyboardType: TextInputType.number,
          obscureText: true,
          maxLength: 6,
          decoration: const InputDecoration(
            hintText: 'Masukkan PIN minimal 4 angka',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
                backgroundColor: NimexxColors.accentBright),
            child: const Text('Aktifkan'),
          ),
        ],
      ),
    );
    if (confirm == true && pinCtrl.text.trim().length >= 4) {
      await svc.enableWithPin(pinCtrl.text.trim(), useBiometric: true);
    }
  }

  void _showLogoutDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: NimexxColors.surface,
        title: Text('Keluar Akun', style: NimexxTypography.title()),
        content: Text(
          'Apakah Anda yakin ingin keluar dari akun Nimexx?',
          style: NimexxTypography.body(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () async {
              final nav = Navigator.of(context, rootNavigator: true);
              nav.pop();
              try {
                await AuthService().signOut();
              } finally {
                nav.pushNamedAndRemoveUntil('/', (route) => false);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: NimexxColors.accent,
              minimumSize: const Size(88, 42),
            ),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
  }

  static DateTime? _parseDateTime(dynamic val) {
    if (val == null) return null;
    if (val is Timestamp) return val.toDate();
    if (val is int) return DateTime.fromMillisecondsSinceEpoch(val);
    if (val is DateTime) return val;
    if (val is String) return DateTime.tryParse(val);
    return null;
  }
}
