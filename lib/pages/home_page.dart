import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../service/chat_service.dart';
import '../service/favorite_service.dart';
import '../service/messaging_service.dart';
import '../service/rank_service.dart';
import '../service/remote_config_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/completed_anime_section.dart';
import '../widgets/footer_widget.dart';
import '../widgets/frosted_glass_bottom_bar.dart';
import '../widgets/global_chat_preview.dart';
import '../widgets/hero_banner.dart';
import '../widgets/home_discovery_section.dart';
import '../widgets/home_personal_section.dart';
import '../widgets/home_rank_banner_switcher.dart';
import '../widgets/ongoing_anime_section.dart';
import '../widgets/user_avatar_widget.dart';
import '../widgets/web_app_bar.dart';
import 'chat_history_page.dart';
import 'collection_page.dart';
import 'explore_page.dart';
import 'nimexx_award_page.dart';
import 'profile_page.dart';
import 'search_page.dart';

class BerandaTabWebOrMobile extends StatelessWidget {
  final ValueChanged<int>? onSwitchTab;

  const BerandaTabWebOrMobile({super.key, this.onSwitchTab});

  @override
  Widget build(BuildContext context) {
    return kIsWeb
        ? const _BerandaTabWeb()
        : _BerandaTabMobile(onSwitchTab: onSwitchTab);
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _selectedIndex = 0;
  final ValueNotifier<bool> _navBarVisible = ValueNotifier<bool>(true);
  Timer? _scrollStopTimer;
  late final List<Widget> _pages = [
    BerandaTabWebOrMobile(onSwitchTab: _onSelected),
    const ExplorePage(embedded: true),
    const SearchPage(embedded: true),
    const CollectionPage(embedded: true),
    const ProfilePage(embedded: true),
  ];

  @override
  void initState() {
    super.initState();
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      RankService().syncUserHistoricalExp(user.uid);
      unawaited(FavoriteService.syncFavoriteTopics());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      MessagingService.markHomeReady();
    });
  }

  @override
  void dispose() {
    _scrollStopTimer?.cancel();
    _navBarVisible.dispose();
    super.dispose();
  }

  void _onScrollNotification(ScrollNotification notification) {
    if (notification is UserScrollNotification) {
      if (notification.direction == ScrollDirection.reverse) {
        _scrollStopTimer?.cancel();
        if (_navBarVisible.value) {
          _navBarVisible.value = false;
        }
      } else if (notification.direction == ScrollDirection.forward) {
        _scrollStopTimer?.cancel();
        if (!_navBarVisible.value) {
          _navBarVisible.value = true;
        }
      } else if (notification.direction == ScrollDirection.idle) {
        _scrollStopTimer?.cancel();
        _scrollStopTimer = Timer(const Duration(milliseconds: 320), () {
          if (mounted && !_navBarVisible.value) {
            _navBarVisible.value = true;
          }
        });
      }
    } else if (notification is ScrollEndNotification) {
      _scrollStopTimer?.cancel();
      _scrollStopTimer = Timer(const Duration(milliseconds: 320), () {
        if (mounted && !_navBarVisible.value) {
          _navBarVisible.value = true;
        }
      });
    }
  }

  void _onSelected(int index) {
    _scrollStopTimer?.cancel();
    _navBarVisible.value = true;
    setState(() {
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    const isWeb = kIsWeb;

    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      extendBody: true,
      body: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          _onScrollNotification(notification);
          return false;
        },
        child: IndexedStack(
          index: _selectedIndex,
          children: _pages,
        ),
      ),
      bottomNavigationBar: !isWeb
          ? ValueListenableBuilder<bool>(
              valueListenable: _navBarVisible,
              builder: (context, isVisible, _) {
                return FrostedGlassBottomBar(
                  currentIndex: _selectedIndex,
                  isVisible: isVisible,
                  onTap: _onSelected,
                  items: const [
                    FrostedGlassBarItem(
                      icon: Icons.home_outlined,
                      activeIcon: Icons.home_rounded,
                      label: 'Beranda',
                    ),
                    FrostedGlassBarItem(
                      icon: Icons.explore_outlined,
                      activeIcon: Icons.explore_rounded,
                      label: 'Jelajah',
                    ),
                    FrostedGlassBarItem(
                      icon: Icons.search_rounded,
                      activeIcon: Icons.search_rounded,
                      label: 'Cari',
                    ),
                    FrostedGlassBarItem(
                      icon: Icons.bookmarks_outlined,
                      activeIcon: Icons.bookmarks_rounded,
                      label: 'Koleksi',
                    ),
                    FrostedGlassBarItem(
                      icon: Icons.person_outline_rounded,
                      activeIcon: Icons.person_rounded,
                      label: 'Profil',
                    ),
                  ],
                );
              },
            )
          : null,
    );
  }
}

class _BerandaTabWeb extends StatelessWidget {
  const _BerandaTabWeb();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: NimexxColors.canvasGradient),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            WebAppBar(
              selectedIndex: 0,
              onSelected: (index) => _handleMenuSelected(context, index),
            ),
            const HeroBanner(),
            const _AdminAnnouncementStrip(
              padding: EdgeInsets.fromLTRB(60, 16, 60, 0),
            ),
            const NimexxAwardHomeBanner(
              padding: EdgeInsets.fromLTRB(60, 20, 60, 0),
            ),
            const SizedBox(height: 24),
            const OngoingAnimeSection(),
            const SizedBox(height: 32),
            const RecentlyCompletedSection(),
            const SizedBox(height: 32),
            const CompletedAnimeSection(),
            const SizedBox(height: 32),
            const FooterWidget(),
          ],
        ),
      ),
    );
  }

  void _handleMenuSelected(BuildContext context, int index) {
    switch (index) {
      case 0:
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
        break;
      case 1:
        Navigator.pushNamed(context, '/list');
        break;
      case 2:
        Navigator.pushNamed(context, '/schedule');
        break;
      case 3:
        Navigator.pushNamed(context, '/ongoing');
        break;
      case 4:
        Navigator.pushNamed(context, '/genre');
        break;
      case 5:
        Navigator.pushNamed(context, '/search');
        break;
      case 6:
        Navigator.pushNamed(context, '/profile');
        break;
    }
  }
}

class _BerandaTabMobile extends StatelessWidget {
  final ValueChanged<int>? onSwitchTab;

  const _BerandaTabMobile({this.onSwitchTab});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: NimexxColors.canvasGradient),
      child: SafeArea(
        bottom: false,
        child: ListView(
          cacheExtent: 650,
          padding: EdgeInsets.zero,
          children: [
            _MobileHeader(onSwitchTab: onSwitchTab),
            const SizedBox(height: 12),
            const RepaintBoundary(child: HeroBanner()),
            const _AdminAnnouncementStrip(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
            ),
            const RepaintBoundary(
              child: NimexxAwardHomeBanner(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
              ),
            ),
            const SizedBox(height: 18),
            const RepaintBoundary(child: HomeDiscoverySection()),
            const SizedBox(height: 20),
            const RepaintBoundary(child: HomeRankBannerSwitcher()),
            const SizedBox(height: 24),
            const RepaintBoundary(child: HomePersonalSection()),
            const SizedBox(height: 24),
            const RepaintBoundary(child: GlobalChatPreview()),
            const SizedBox(height: 20),
            const RepaintBoundary(child: OngoingAnimeSection()),
            const SizedBox(height: 28),
            const RepaintBoundary(child: RecentlyCompletedSection()),
            const SizedBox(height: 28),
            const RepaintBoundary(child: CompletedAnimeSection()),
            const SizedBox(height: NimexxTokens.bottomBarClearance),
          ],
        ),
      ),
    );
  }
}

class _MobileHeader extends StatelessWidget {
  final ValueChanged<int>? onSwitchTab;

  const _MobileHeader({this.onSwitchTab});

  String getGreeting() {
    final hour = DateTime.now().hour;
    if (hour >= 4 && hour < 10) return 'Selamat pagi';
    if (hour >= 10 && hour < 15) return 'Selamat siang';
    if (hour >= 15 && hour < 18) return 'Selamat sore';
    return 'Selamat malam';
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final greeting = getGreeting();

    if (user == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: NimexxColors.surface,
            borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
            border: Border.all(color: NimexxColors.borderSubtle),
          ),
          child: Row(
            children: [
              const UserAvatarWidget(
                photoUrl: null,
                displayName: 'Pengguna',
                radius: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      greeting,
                      style: NimexxTypography.caption(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Pengguna',
                      style: NimexxTypography.subtitle(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .snapshots(),
      builder: (context, snapshot) {
        String? photoUrl = user.photoURL;
        String userName = user.displayName ?? 'Pengguna';

        if (snapshot.hasData && snapshot.data!.data() != null) {
          final userData = snapshot.data!.data() as Map<String, dynamic>;
          photoUrl = userData['photoUrl'] ?? photoUrl;
          userName = userData['displayName'] ?? userName;
        }

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: NimexxColors.surface,
              borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
              border: Border.all(color: NimexxColors.borderSubtle),
              boxShadow: NimexxTokens.ambientShadow,
            ),
            child: Row(
              children: [
                UserAvatarWidget(
                  photoUrl: photoUrl,
                  displayName: userName,
                  radius: 21,
                  onTap: () {
                    if (onSwitchTab != null) {
                      onSwitchTab!(4);
                    } else {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const ProfilePage()),
                      );
                    }
                  },
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        greeting,
                        style: NimexxTypography.caption(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        userName,
                        style: NimexxTypography.subtitle().copyWith(fontSize: 15),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                StreamBuilder<int>(
                  stream: ChatService().getTotalUnreadFriendMessagesStream(),
                  builder: (context, unreadChatSnap) {
                    final unreadChats = unreadChatSnap.data ?? 0;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        NimexxIconButton(
                          icon: Icons.chat_bubble_outline_rounded,
                          size: 40,
                          iconSize: 19,
                          iconColor: NimexxColors.accentBright,
                          tooltip: 'Obrolan',
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const ChatHistoryPage(),
                            ),
                          ),
                        ),
                        if (unreadChats > 0)
                          Positioned(
                            right: -2,
                            top: -2,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: NimexxColors.accent,
                                border: Border.all(
                                  color: NimexxColors.surface,
                                  width: 1.5,
                                ),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                unreadChats > 9 ? '9+' : '$unreadChats',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(width: 6),
                StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('users')
                      .doc(user.uid)
                      .collection('notifications')
                      .where('read', isEqualTo: false)
                      .snapshots(),
                  builder: (context, notifSnap) {
                    final unread = notifSnap.data?.docs.length ?? 0;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        NimexxIconButton(
                          icon: Icons.notifications_outlined,
                          size: 40,
                          iconSize: 20,
                          tooltip: 'Notifikasi',
                          onTap: () => Navigator.pushNamed(
                            context,
                            '/notifications',
                          ),
                        ),
                        if (unread > 0)
                          Positioned(
                            right: -2,
                            top: -2,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: NimexxColors.accent,
                                border: Border.all(
                                  color: NimexxColors.surface,
                                  width: 1.5,
                                ),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                unread > 9 ? '9+' : '$unread',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AdminAnnouncementStrip extends StatefulWidget {
  final EdgeInsetsGeometry padding;

  const _AdminAnnouncementStrip({
    this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 0),
  });

  @override
  State<_AdminAnnouncementStrip> createState() =>
      _AdminAnnouncementStripState();
}

class _AdminAnnouncementStripState extends State<_AdminAnnouncementStrip> {
  String? _dismissedKey;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AnnouncementState>(
      valueListenable: RemoteConfigService.announcementNotifier,
      builder: (context, state, _) {
        if (!state.isVisible) return const SizedBox.shrink();
        final signature = '${state.title}|${state.message}';
        if (_dismissedKey == signature) return const SizedBox.shrink();

        return Padding(
          padding: widget.padding,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: NimexxColors.surface,
              borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
              border: Border.all(
                color: NimexxColors.accent.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: NimexxColors.accentSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.campaign_rounded,
                    color: NimexxColors.accent,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (state.title.trim().isNotEmpty)
                        Text(
                          state.title.trim(),
                          style: NimexxTypography.title().copyWith(
                            fontSize: 13.5,
                          ),
                        ),
                      if (state.message.trim().isNotEmpty) ...[
                        if (state.title.trim().isNotEmpty)
                          const SizedBox(height: 2),
                        Text(
                          state.message.trim(),
                          style: NimexxTypography.body(
                            color: NimexxColors.textSecondary,
                          ).copyWith(fontSize: 12.5),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Tutup pengumuman',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 17,
                    color: NimexxColors.textMuted,
                  ),
                  onPressed: () {
                    setState(() => _dismissedKey = signature);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
