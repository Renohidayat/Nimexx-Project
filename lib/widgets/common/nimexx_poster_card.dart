import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../theme/nimexx_theme.dart';
import 'nimexx_components.dart';

/// Reusable 3:4 anime poster card used across Home rails and Explore grids.
class NimexxPosterCard extends StatelessWidget {
  final String title;
  final String imageUrl;
  final VoidCallback onTap;
  final String? topBadge;
  final Color? topBadgeColor;
  final String? bottomBadge;
  final IconData? bottomIcon;
  final double? width;

  const NimexxPosterCard({
    super.key,
    required this.title,
    required this.imageUrl,
    required this.onTap,
    this.topBadge,
    this.topBadgeColor,
    this.bottomBadge,
    this.bottomIcon,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    final badgeBg = topBadgeColor ?? NimexxColors.accent;

    return NimexxAnimatedPress(
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 3 / 4,
              child: Container(
                decoration: BoxDecoration(
                  color: NimexxColors.surface,
                  borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                  border: Border.all(color: NimexxColors.borderSubtle),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (imageUrl.isNotEmpty)
                      CachedNetworkImage(
                        imageUrl: imageUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 420,
                        placeholder: (_, __) => const DecoratedBox(
                          decoration: BoxDecoration(color: NimexxColors.surface),
                        ),
                        errorWidget: (_, __, ___) => const _PosterFallback(),
                      )
                    else
                      const _PosterFallback(),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              NimexxColors.canvas.withValues(alpha: 0.78),
                            ],
                            stops: const [0.55, 1.0],
                          ),
                        ),
                      ),
                    ),
                    if (topBadge != null && topBadge!.isNotEmpty)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: badgeBg.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(
                              NimexxTokens.radiusXs,
                            ),
                          ),
                          child: Text(
                            topBadge!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NimexxTypography.caption(color: Colors.white)
                                .copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ),
                    if (bottomBadge != null && bottomBadge!.isNotEmpty)
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 8,
                        child: Row(
                          children: [
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: NimexxColors.canvas
                                      .withValues(alpha: 0.82),
                                  borderRadius: BorderRadius.circular(
                                    NimexxTokens.radiusXs,
                                  ),
                                  border: Border.all(
                                    color: NimexxColors.borderSubtle,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (bottomIcon != null) ...[
                                      Icon(
                                        bottomIcon,
                                        size: 11,
                                        color: NimexxColors.accentBright,
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    Flexible(
                                      child: Text(
                                        bottomBadge!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: NimexxTypography.caption(
                                          color: NimexxColors.textPrimary,
                                        ).copyWith(fontSize: 11),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: NimexxTypography.label(
                color: NimexxColors.textPrimary,
              ).copyWith(fontSize: 13, height: 1.25),
            ),
          ],
        ),
      ),
    );
  }
}

/// 16:9 horizontal card for "Continue Watching" with play pill and progress bar.
class NimexxContinueCard extends StatelessWidget {
  final String title;
  final String episodeLabel;
  final String imageUrl;
  final double progress;
  final VoidCallback onTap;
  final double? width;

  const NimexxContinueCard({
    super.key,
    required this.title,
    required this.episodeLabel,
    required this.imageUrl,
    required this.progress,
    required this.onTap,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    return NimexxAnimatedPress(
      onTap: onTap,
      child: Container(
        width: width,
        decoration: BoxDecoration(
          color: NimexxColors.surface,
          borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
          border: Border.all(color: NimexxColors.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: imageUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.cover,
                          memCacheWidth: 480,
                          placeholder: (_, __) => const DecoratedBox(
                            decoration: BoxDecoration(
                              color: NimexxColors.surfaceElevated,
                            ),
                          ),
                          errorWidget: (_, __, ___) => const _PosterFallback(),
                        )
                      : const _PosterFallback(),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          NimexxColors.canvas.withValues(alpha: 0.85),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: NimexxColors.accent.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(
                        NimexxTokens.radiusXs,
                      ),
                    ),
                    child: Text(
                      episodeLabel,
                      style: NimexxTypography.caption(color: Colors.white)
                          .copyWith(fontSize: 10.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Center(
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: NimexxColors.canvas.withValues(alpha: 0.72),
                        shape: BoxShape.circle,
                        border: Border.all(color: NimexxColors.borderMedium),
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                  ),
                ),
                if (progress > 0)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      value: progress.clamp(0.0, 1.0),
                      minHeight: 3,
                      backgroundColor: Colors.white24,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        NimexxColors.accentBright,
                      ),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: NimexxTypography.label().copyWith(
                  fontSize: 13,
                  height: 1.25,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PosterFallback extends StatelessWidget {
  const _PosterFallback();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: NimexxColors.surfaceElevated,
      child: const Center(
        child: Icon(
          Icons.movie_outlined,
          color: NimexxColors.textMuted,
          size: 32,
        ),
      ),
    );
  }
}
