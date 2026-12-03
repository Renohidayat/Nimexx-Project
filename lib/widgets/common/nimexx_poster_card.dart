import 'package:flutter/material.dart';
import '../../theme/nimexx_theme.dart';
import 'nimexx_anime_image.dart';
import 'nimexx_components.dart';

/// Reusable 3:4 anime poster card used across Home rails and Explore grids.
class NimexxPosterCard extends StatelessWidget {
  final String title;
  final String imageUrl;
  final String endpoint;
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
    this.endpoint = '',
    required this.onTap,
    this.topBadge,
    this.topBadgeColor,
    this.bottomBadge,
    this.bottomIcon,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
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
                    NimexxAnimeImage(
                      imageUrl: imageUrl,
                      title: title,
                      endpoint: endpoint,
                      fit: BoxFit.cover,
                      memCacheWidth: 360,
                      placeholder: const DecoratedBox(
                        decoration: BoxDecoration(color: NimexxColors.surface),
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
                              NimexxColors.canvas.withValues(alpha: 0.78),
                            ],
                            stops: const [0.55, 1.0],
                          ),
                        ),
                      ),
                    ),
                    if (bottomBadge != null && bottomBadge!.isNotEmpty)
                      Positioned(
                        left: 10,
                        right: 10,
                        bottom: 8,
                        child: Row(
                          children: [
                            if (bottomIcon != null) ...[
                              Icon(
                                bottomIcon,
                                size: 12,
                                color: NimexxColors.textPrimary,
                              ),
                              const SizedBox(width: 4),
                            ],
                            Expanded(
                              child: Text(
                                bottomBadge!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NimexxTypography.caption(
                                  color: NimexxColors.textPrimary,
                                ).copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  shadows: const [
                                    Shadow(
                                      color: Colors.black87,
                                      blurRadius: 6,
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

/// Resume watching card using a true 3:4 portrait poster beside progress metadata
/// so anime artwork is never zoomed or cropped into a wide 16:9 frame.
class NimexxContinueCard extends StatelessWidget {
  final String title;
  final String episodeLabel;
  final String imageUrl;
  final String endpoint;
  final double progress;
  final VoidCallback onTap;
  final double? width;

  const NimexxContinueCard({
    super.key,
    required this.title,
    required this.episodeLabel,
    required this.imageUrl,
    this.endpoint = '',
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
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
                    child: SizedBox(
                      width: 68,
                      height: 90,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          NimexxAnimeImage(
                            imageUrl: imageUrl,
                            title: title,
                            endpoint: endpoint,
                            fit: BoxFit.cover,
                            memCacheWidth: 240,
                          ),
                          Positioned.fill(
                            child: Center(
                              child: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: NimexxColors.canvas
                                      .withValues(alpha: 0.72),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: NimexxColors.borderMedium,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 18,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: NimexxColors.accent,
                            borderRadius: BorderRadius.circular(
                              NimexxTokens.radiusXs,
                            ),
                          ),
                          child: Text(
                            episodeLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NimexxTypography.caption(color: Colors.white)
                                .copyWith(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NimexxTypography.label().copyWith(
                            fontSize: 13,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (progress > 0)
              LinearProgressIndicator(
                value: progress.clamp(0.0, 1.0),
                minHeight: 3,
                backgroundColor: Colors.white12,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  NimexxColors.accentBright,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
