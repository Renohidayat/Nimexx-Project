import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';
import '../../theme/nimexx_theme.dart';
import 'nimexx_components.dart';

/// Unified skeleton shimmer & empty/error state components (R-27 compliant).
abstract final class NimexxStateViews {
  static Widget shimmerBox({
    double? width,
    double height = 16,
    double radius = NimexxTokens.radiusSm,
  }) {
    return Shimmer.fromColors(
      baseColor: NimexxColors.shimmerBase,
      highlightColor: NimexxColors.shimmerHighlight,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: NimexxColors.shimmerBase,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }

  /// Shimmer grid mirroring anime poster cards.
  static Widget posterGridSkeleton({
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(16, 16, 16, 108),
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        int crossAxisCount = 2;
        if (width >= 1200) {
          crossAxisCount = 6;
        } else if (width >= 992) {
          crossAxisCount = 5;
        } else if (width >= 768) {
          crossAxisCount = 4;
        } else if (width >= 480) {
          crossAxisCount = 3;
        }

        return GridView.builder(
          padding: padding,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            childAspectRatio: 0.62,
            crossAxisSpacing: 12,
            mainAxisSpacing: 16,
          ),
          itemCount: crossAxisCount * 3,
          itemBuilder: (_, __) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Shimmer.fromColors(
                  baseColor: NimexxColors.shimmerBase,
                  highlightColor: NimexxColors.shimmerHighlight,
                  child: Container(
                    decoration: BoxDecoration(
                      color: NimexxColors.shimmerBase,
                      borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              shimmerBox(width: double.infinity, height: 13),
              const SizedBox(height: 5),
              shimmerBox(width: 78, height: 11),
            ],
          ),
        );
      },
    );
  }

  /// Shimmer placeholder for horizontal rail sections on Home.
  static Widget horizontalRailSkeleton({bool landscape = false, double width = 140}) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Row(
        children: List.generate(4, (idx) {
          return Padding(
            padding: const EdgeInsets.only(right: 12),
            child: SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  shimmerBox(
                    width: width,
                    height: landscape ? width * 9 / 16 : width * 4 / 3,
                    radius: NimexxTokens.radiusMd,
                  ),
                  const SizedBox(height: 8),
                  shimmerBox(width: width * 0.85, height: 12),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  /// Shimmer skeleton for AnimeDetail and Episode pages.
  static Widget detailSkeleton() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
      children: [
        shimmerBox(width: double.infinity, height: 220, radius: NimexxTokens.radiusLg),
        const SizedBox(height: 20),
        shimmerBox(width: 220, height: 22),
        const SizedBox(height: 10),
        shimmerBox(width: 150, height: 14),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(child: shimmerBox(height: 46, radius: NimexxTokens.radiusPill)),
            const SizedBox(width: 12),
            shimmerBox(width: 110, height: 46, radius: NimexxTokens.radiusPill),
          ],
        ),
        const SizedBox(height: 24),
        shimmerBox(width: double.infinity, height: 110, radius: NimexxTokens.radiusMd),
        const SizedBox(height: 20),
        ...List.generate(
          5,
          (_) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: shimmerBox(
              width: double.infinity,
              height: 54,
              radius: NimexxTokens.radiusMd,
            ),
          ),
        ),
      ],
    );
  }

  static Widget listSkeleton({int count = 6, bool shrinkWrap = false}) {
    return ListView.separated(
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      padding: shrinkWrap
          ? const EdgeInsets.symmetric(vertical: 8)
          : const EdgeInsets.fromLTRB(16, 16, 16, 108),
      itemCount: count,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, __) => Row(
        children: [
          shimmerBox(width: 56, height: 56, radius: NimexxTokens.radiusMd),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                shimmerBox(width: 180, height: 14),
                const SizedBox(height: 6),
                shimmerBox(width: 110, height: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget errorView({
    required String message,
    String title = 'Gagal Memuat Data',
    VoidCallback? onRetry,
    String retryLabel = 'Coba Lagi',
  }) {
    return NimexxStateCard(
      icon: Icons.cloud_off_rounded,
      iconColor: NimexxColors.danger,
      title: title,
      subtitle: message.isNotEmpty
          ? message
          : 'Periksa koneksi internet Anda lalu coba muat ulang.',
      actionLabel: onRetry != null ? retryLabel : null,
      onAction: onRetry,
    );
  }

  static Widget emptyView({
    required String title,
    required String subtitle,
    IconData icon = Icons.movie_filter_outlined,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return NimexxStateCard(
      icon: icon,
      iconColor: NimexxColors.accentBright,
      title: title,
      subtitle: subtitle,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }
}

class NimexxStateCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const NimexxStateCard({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 400),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: NimexxColors.surface,
            borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
            border: Border.all(color: NimexxColors.borderSubtle),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: iconColor.withValues(alpha: 0.35)),
                ),
                child: Icon(icon, size: 30, color: iconColor),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: NimexxTypography.title(),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                style: NimexxTypography.body(),
                textAlign: TextAlign.center,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 20),
                NimexxButton(
                  label: actionLabel!,
                  icon: Icons.refresh_rounded,
                  onPressed: onAction,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
