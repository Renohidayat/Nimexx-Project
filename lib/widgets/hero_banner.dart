import 'package:cached_network_image/cached_network_image.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../model/ongoing_anime.dart';
import '../pages/anime_detail_page.dart';
import '../service/anime_service.dart';
import '../service/banner_artwork_service.dart';
import '../service/remote_config_service.dart';
import '../theme/nimexx_theme.dart';
import 'common/nimexx_components.dart';
import 'common/nimexx_state_view.dart';

class HeroBanner extends StatefulWidget {
  const HeroBanner({super.key});

  @override
  State<HeroBanner> createState() => _HeroBannerState();
}

class _HeroBannerState extends State<HeroBanner> {
  static final List<OngoingAnime> _fallbackItems = [
    OngoingAnime(
      title: 'One Piece',
      thumb: 'https://myanimelist.net/images/anime/1244/138851.jpg',
      endpoint: '1piece-sub-indo',
      totalEpisode: '#1 Terpopuler • Sub Indo',
      updatedOn: 'Terpopuler',
      rank: 1,
    ),
    OngoingAnime(
      title: 'Bleach',
      thumb: '',
      endpoint: 'bleach',
      totalEpisode: '#2 Terpopuler • Sub Indo',
      updatedOn: 'Terpopuler',
      rank: 2,
    ),
  ];

  final BannerArtworkService _artworkService = BannerArtworkService();
  late Future<List<OngoingAnime>> _bannerFuture;
  int _activeIndex = 0;

  @override
  void initState() {
    super.initState();
    _bannerFuture = _loadBannerItems();
  }

  Future<List<OngoingAnime>> _loadBannerItems() async {
    try {
      final popular = await AnimeService().fetchPopularAnime(period: 'all');
      if (popular.isNotEmpty) {
        return _artworkService.enrichPopularBanners(popular);
      }
    } catch (_) {}

    return _artworkService.enrichPopularBanners(_fallbackItems);
  }

  void _openAnime(OngoingAnime anime) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AnimeDetailPage(
          endpoint: anime.endpoint,
          title: anime.title,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isMobile = width < 600;
    final isTablet = width >= 600 && width < 900;

    final double bannerHeight = isMobile ? 256 : (isTablet ? 370 : 500);
    final double titleFontSize = isMobile ? 19 : (isTablet ? 26 : 36);
    final double descFontSize = isMobile ? 12 : 14;
    const double radius = NimexxTokens.radiusXl;

    return FutureBuilder<List<OngoingAnime>>(
      future: _bannerFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: isMobile ? 16 : 0,
              vertical: 8,
            ),
            child: NimexxStateViews.shimmerBox(
              width: double.infinity,
              height: bannerHeight - 16,
              radius: radius,
            ),
          );
        }

        final items =
            (snapshot.data != null && snapshot.data!.isNotEmpty)
                ? snapshot.data!
                : _fallbackItems;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CarouselSlider.builder(
              itemCount: items.length,
              options: CarouselOptions(
                height: bannerHeight,
                autoPlay: items.length > 1,
                autoPlayInterval: const Duration(seconds: 5),
                autoPlayAnimationDuration: const Duration(milliseconds: 550),
                viewportFraction: isMobile ? 0.90 : 1.0,
                enlargeCenterPage: isMobile,
                onPageChanged: (index, _) {
                  if (mounted) setState(() => _activeIndex = index);
                },
              ),
              itemBuilder: (context, index, realIndex) {
                final anime = items[index];
                final imageUrl = anime.bestBannerUrl(RemoteConfigService.baseUrl);
                final fallbackThumbUrl =
                    anime.proxyThumb(RemoteConfigService.baseUrl);
                final hasWideBanner = anime.bannerImage.trim().isNotEmpty;
                final rawMeta = anime.totalEpisode.trim();
                final subtitle = (rawMeta.isNotEmpty && rawMeta != 'Unknown')
                    ? rawMeta.replaceAll('★', '').trim()
                    : 'Paling Banyak Ditonton • Sub Indo';

                return RepaintBoundary(
                  child: NimexxAnimatedPress(
                    onTap: () => _openAnime(anime),
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: NimexxColors.surface,
                        borderRadius: BorderRadius.circular(radius),
                        border: Border.all(color: NimexxColors.borderSubtle),
                        boxShadow: NimexxTokens.ambientShadow,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(radius),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (imageUrl.isNotEmpty && hasWideBanner)
                              CachedNetworkImage(
                                imageUrl: imageUrl,
                                fit: BoxFit.cover,
                                alignment: Alignment.center,
                                memCacheWidth: 720,
                                filterQuality: FilterQuality.medium,
                                placeholder: (_, __) => const ColoredBox(
                                  color: NimexxColors.surface,
                                ),
                                errorWidget: (_, __, ___) {
                                  if (fallbackThumbUrl.isNotEmpty &&
                                      fallbackThumbUrl != imageUrl) {
                                    return _buildPortraitBackdropLayout(
                                      fallbackThumbUrl,
                                    );
                                  }
                                  return _buildFallbackArt();
                                },
                              )
                            else if (fallbackThumbUrl.isNotEmpty ||
                                imageUrl.isNotEmpty)
                              _buildPortraitBackdropLayout(
                                fallbackThumbUrl.isNotEmpty
                                    ? fallbackThumbUrl
                                    : imageUrl,
                              )
                            else
                              _buildFallbackArt(),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomLeft,
                                end: Alignment.topRight,
                                stops: const [0.0, 0.55, 1.0],
                                colors: [
                                  NimexxColors.canvas.withValues(alpha: 0.92),
                                  NimexxColors.canvas.withValues(alpha: 0.45),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            left: 18,
                            bottom: 18,
                            right: 18,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  anime.title.toUpperCase(),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.oswald(
                                    fontSize: titleFontSize,
                                    fontWeight: FontWeight.w700,
                                    color: NimexxColors.textPrimary,
                                    height: 1.15,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Icon(
                                      anime.rank != null ||
                                              anime.views.isNotEmpty
                                          ? Icons.trending_up_rounded
                                          : Icons.star_rounded,
                                      size: 14,
                                      color: NimexxColors.warning,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: NimexxTypography.caption(
                                          color: NimexxColors.textSecondary,
                                        ).copyWith(
                                          fontSize: descFontSize,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                NimexxButton(
                                  label: 'Mulai Menonton',
                                  icon: Icons.play_arrow_rounded,
                                  onPressed: () => _openAnime(anime),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
            ),
            if (items.length > 1) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(items.length, (i) {
                  final active = i == _activeIndex;
                  return AnimatedContainer(
                    duration: NimexxTokens.animNormal,
                    curve: NimexxTokens.curveStandard,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: active ? 18 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: active
                          ? NimexxColors.accentBright
                          : NimexxColors.borderMedium,
                      borderRadius: BorderRadius.circular(
                        NimexxTokens.radiusPill,
                      ),
                    ),
                  );
                }),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildPortraitBackdropLayout(String url) {
    return Stack(
      fit: StackFit.expand,
      children: [
        CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          alignment: const Alignment(0, -0.25),
          memCacheWidth: 160,
          filterQuality: FilterQuality.low,
          errorWidget: (_, __, ___) => _buildFallbackArt(),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                NimexxColors.canvas.withValues(alpha: 0.72),
                NimexxColors.canvas.withValues(alpha: 0.88),
              ],
            ),
          ),
        ),
        Positioned(
          top: 14,
          bottom: 14,
          right: 16,
          child: AspectRatio(
            aspectRatio: 3 / 4,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.16),
                ),
                boxShadow: NimexxTokens.ambientShadow,
              ),
              clipBehavior: Clip.antiAlias,
              child: CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                alignment: const Alignment(0, -0.25),
                memCacheWidth: 360,
                filterQuality: FilterQuality.medium,
                errorWidget: (_, __, ___) => _buildFallbackArt(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFallbackArt() {
    return Container(
      color: NimexxColors.surface,
      child: Image.asset(
        'assets/images/solo.jpg',
        fit: BoxFit.cover,
        cacheWidth: 480,
        errorBuilder: (_, __, ___) => const Center(
          child: Icon(
            Icons.movie_outlined,
            size: 48,
            color: NimexxColors.textMuted,
          ),
        ),
      ),
    );
  }
}
