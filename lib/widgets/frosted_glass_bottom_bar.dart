import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/nimexx_theme.dart';

/// Item data model for the floating Obsidian Glass bottom navigation bar.
class FrostedGlassBarItem {
  final IconData icon;
  final IconData? activeIcon;
  final String label;
  final Color color;

  const FrostedGlassBarItem({
    required this.icon,
    this.activeIcon,
    required this.label,
    this.color = NimexxColors.accentBright,
  });
}

/// Floating frosted-glass bottom bar with Cinema Crimson active capsule.
class FrostedGlassBottomBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<FrostedGlassBarItem> items;
  final bool isVisible;

  const FrostedGlassBottomBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
    this.isVisible = true,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final activeItem = items[currentIndex.clamp(0, items.length - 1)];

    return AnimatedSlide(
      offset: isVisible ? Offset.zero : const Offset(0, 1.8),
      duration: disableAnim ? Duration.zero : NimexxTokens.animSlow,
      curve: NimexxTokens.curveEmphasized,
      child: AnimatedOpacity(
        opacity: isVisible ? 1.0 : 0.0,
        duration: disableAnim ? Duration.zero : NimexxTokens.animNormal,
        child: Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            bottom: bottomInset > 0 ? bottomInset + 6 : 14,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Container(
                height: 68,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      NimexxColors.surfaceElevated.withValues(alpha: 0.84),
                      NimexxColors.surface.withValues(alpha: 0.90),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(
                    color: NimexxColors.borderMedium.withValues(alpha: 0.45),
                    width: 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.48),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                    BoxShadow(
                      color: activeItem.color.withValues(alpha: 0.14),
                      blurRadius: 18,
                      spreadRadius: -4,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Stack(
                  children: [
                    Positioned(
                      top: 0,
                      left: 40,
                      right: 40,
                      child: Container(
                        height: 1.0,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.transparent,
                              Colors.white.withValues(alpha: 0.35),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Row(
                          children: List.generate(items.length, (index) {
                            final item = items[index];
                            final isSelected = index == currentIndex;

                            return Expanded(
                              child: _GlassTabItem(
                                item: item,
                                isSelected: isSelected,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  onTap(index);
                                },
                              ),
                            );
                          }),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassTabItem extends StatelessWidget {
  final FrostedGlassBarItem item;
  final bool isSelected;
  final VoidCallback onTap;

  const _GlassTabItem({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: Center(
          child: AnimatedContainer(
            duration: disableAnim ? Duration.zero : NimexxTokens.animNormal,
            curve: NimexxTokens.curveStandard,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: isSelected
                  ? item.color.withValues(alpha: 0.16)
                  : Colors.transparent,
              border: Border.all(
                color: isSelected
                    ? item.color.withValues(alpha: 0.45)
                    : Colors.transparent,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedScale(
                  scale: isSelected && !disableAnim ? 1.08 : 1.0,
                  duration: NimexxTokens.animFast,
                  curve: NimexxTokens.curveStandard,
                  child: Icon(
                    isSelected ? (item.activeIcon ?? item.icon) : item.icon,
                    size: 20,
                    color: isSelected ? item.color : NimexxColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 3),
                AnimatedDefaultTextStyle(
                  duration: NimexxTokens.animFast,
                  curve: NimexxTokens.curveStandard,
                  style: NimexxTypography.caption(
                    color: isSelected
                        ? NimexxColors.textPrimary
                        : NimexxColors.textMuted,
                  ).copyWith(
                    fontSize: 10.5,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  ),
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
