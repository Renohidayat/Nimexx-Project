import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../theme/nimexx_theme.dart';

/// Tactile press wrapper with smooth 180ms scale animation (`0.97`).
class NimexxAnimatedPress extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final bool enableHaptic;

  const NimexxAnimatedPress({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.97,
    this.enableHaptic = false,
  });

  @override
  State<NimexxAnimatedPress> createState() => _NimexxAnimatedPressState();
}

class _NimexxAnimatedPressState extends State<NimexxAnimatedPress> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final disabled = widget.onTap == null && widget.onLongPress == null;
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: disabled ? null : (_) => _setPressed(true),
      onTapUp: disabled ? null : (_) => _setPressed(false),
      onTapCancel: disabled ? null : () => _setPressed(false),
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.enableHaptic) {
                HapticFeedback.selectionClick();
              }
              widget.onTap!();
            },
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: (_pressed && !disableAnim) ? widget.pressedScale : 1.0,
        duration: NimexxTokens.animFast,
        curve: NimexxTokens.curveStandard,
        child: widget.child,
      ),
    );
  }
}

enum NimexxButtonVariant { primary, secondary, ghost }

/// Consistent pill button with tactile press and 48dp minimum touch height.
class NimexxButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final NimexxButtonVariant variant;
  final bool isLoading;
  final bool expand;
  final EdgeInsetsGeometry? padding;

  const NimexxButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.variant = NimexxButtonVariant.primary,
    this.isLoading = false,
    this.expand = false,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor = switch (variant) {
      NimexxButtonVariant.primary => NimexxColors.accent,
      NimexxButtonVariant.secondary => NimexxColors.surfaceElevated,
      NimexxButtonVariant.ghost => Colors.transparent,
    };

    final borderColor = switch (variant) {
      NimexxButtonVariant.primary => Colors.transparent,
      NimexxButtonVariant.secondary => NimexxColors.borderMedium,
      NimexxButtonVariant.ghost => NimexxColors.borderSubtle,
    };

    final fgColor = switch (variant) {
      NimexxButtonVariant.primary => Colors.white,
      NimexxButtonVariant.secondary => NimexxColors.textPrimary,
      NimexxButtonVariant.ghost => NimexxColors.textSecondary,
    };

    final buttonChild = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46, minWidth: 46),
      child: AnimatedContainer(
        duration: NimexxTokens.animFast,
        curve: NimexxTokens.curveStandard,
        padding: padding ??
            const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        decoration: BoxDecoration(
          color: onPressed == null && !isLoading
              ? NimexxColors.surfaceElevated
              : bgColor,
          borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isLoading)
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: fgColor,
                ),
              )
            else if (icon != null)
              Icon(icon, size: 18, color: fgColor),
            if (isLoading || icon != null) const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NimexxTypography.label(
                  color: onPressed == null && !isLoading
                      ? NimexxColors.textMuted
                      : fgColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return NimexxAnimatedPress(
      onTap: (onPressed != null && !isLoading) ? onPressed : null,
      child: buttonChild,
    );
  }
}

/// 44x44 circular/squircle icon button with Obsidian surface styling.
class NimexxIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final Color iconColor;
  final Color? backgroundColor;
  final Color? borderColor;
  final double size;
  final double iconSize;
  final String? tooltip;

  const NimexxIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.iconColor = NimexxColors.textPrimary,
    this.backgroundColor,
    this.borderColor,
    this.size = 44,
    this.iconSize = 20,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final btn = NimexxAnimatedPress(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: backgroundColor ?? NimexxColors.surfaceElevated.withValues(alpha: 0.9),
          shape: BoxShape.circle,
          border: Border.all(
            color: borderColor ?? NimexxColors.borderSubtle,
          ),
        ),
        child: Icon(icon, color: iconColor, size: iconSize),
      ),
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}

/// Consistent section header with Crimson accent bar and optional trailing action.
class NimexxSectionHeader extends StatelessWidget {
  final String title;
  final String? badgeText;
  final Color? badgeColor;
  final String? actionLabel;
  final VoidCallback? onActionTap;
  final EdgeInsetsGeometry padding;

  const NimexxSectionHeader({
    super.key,
    required this.title,
    this.badgeText,
    this.badgeColor,
    this.actionLabel,
    this.onActionTap,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 4,
            height: 22,
            decoration: BoxDecoration(
              color: NimexxColors.accentBright,
              borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NimexxTypography.title(),
                  ),
                ),
                if (badgeText != null && badgeText!.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: (badgeColor ?? NimexxColors.accentBright)
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(NimexxTokens.radiusXs),
                      border: Border.all(
                        color: (badgeColor ?? NimexxColors.accentBright)
                            .withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      badgeText!,
                      style: NimexxTypography.caption(
                        color: badgeColor ?? NimexxColors.accentBright,
                      ).copyWith(fontSize: 10, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (actionLabel != null && onActionTap != null)
            TextButton(
              onPressed: onActionTap,
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                foregroundColor: NimexxColors.textSecondary,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    actionLabel!,
                    style: NimexxTypography.label(
                      color: NimexxColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: NimexxColors.accentBright,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Interactive chip for genres, filters, and day selectors.
class NimexxFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  const NimexxFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return NimexxAnimatedPress(
      onTap: onTap,
      enableHaptic: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: AnimatedContainer(
          duration: NimexxTokens.animFast,
          curve: NimexxTokens.curveStandard,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? NimexxColors.accentSoft : NimexxColors.surface,
            borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
            border: Border.all(
              color: selected
                  ? NimexxColors.accentBright
                  : NimexxColors.borderSubtle,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 15,
                  color: selected
                      ? NimexxColors.accentBright
                      : NimexxColors.textSecondary,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: NimexxTypography.label(
                  color: selected
                      ? NimexxColors.textPrimary
                      : NimexxColors.textSecondary,
                ).copyWith(fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Standard Obsidian Cinema modal bottom sheet wrapper with drag handle.
Future<T?> showNimexxBottomSheet<T>({
  required BuildContext context,
  required Widget Function(BuildContext) builder,
  bool isScrollControlled = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    backgroundColor: NimexxColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      side: BorderSide(color: NimexxColors.borderSubtle),
    ),
    builder: (ctx) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 8),
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: NimexxColors.borderInteractive,
              borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
            ),
          ),
          Flexible(child: builder(ctx)),
        ],
      ),
    ),
  );
}

/// Horizontal pill tab bar for sub-navigation inside Explore and Collection.
class NimexxSegmentedPills extends StatelessWidget {
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final EdgeInsetsGeometry padding;

  const NimexxSegmentedPills({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        children: List.generate(labels.length, (i) {
          return Padding(
            padding: EdgeInsets.only(right: i < labels.length - 1 ? 8 : 0),
            child: NimexxFilterChip(
              label: labels[i],
              selected: i == selectedIndex,
              onTap: () => onChanged(i),
            ),
          );
        }),
      ),
    );
  }
}

/// Obsidian Cinema pagination bar shared by Ongoing, Completed, and Genre grids.
class NimexxPagination extends StatelessWidget {
  final int page;
  final int max;
  final bool busy;
  final ValueChanged<int> onJump;

  const NimexxPagination({
    super.key,
    required this.page,
    required this.max,
    required this.busy,
    required this.onJump,
  });

  @override
  Widget build(BuildContext context) {
    const maxButtons = 3;
    final int half = (maxButtons / 2).floor();
    int start = (page - half).clamp(1, max);
    final int end = (start + maxButtons - 1).clamp(1, max);
    if (end - start + 1 < maxButtons) {
      start = (end - maxButtons + 1).clamp(1, max);
    }

    return Center(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _navIconBtn(
              icon: Icons.chevron_left_rounded,
              enabled: page > 1 && !busy,
              onTap: () => onJump(page - 1),
            ),
            if (start > 1) _pageChip(1, false, () => onJump(1)),
            if (start > 2)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '...',
                  style: NimexxTypography.caption(
                    color: NimexxColors.textMuted,
                  ),
                ),
              ),
            for (int i = start; i <= end; i++)
              _pageChip(
                i,
                i == page,
                (i == page || busy) ? null : () => onJump(i),
              ),
            if (end < max - 1)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '...',
                  style: NimexxTypography.caption(
                    color: NimexxColors.textMuted,
                  ),
                ),
              ),
            if (end < max) _pageChip(max, false, () => onJump(max)),
            _navIconBtn(
              icon: Icons.chevron_right_rounded,
              enabled: page < max && !busy,
              onTap: () => onJump(page + 1),
            ),
          ],
        ),
      ),
    );
  }

  Widget _navIconBtn({
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: NimexxAnimatedPress(
        onTap: enabled ? onTap : null,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: enabled
                ? NimexxColors.surfaceElevated
                : NimexxColors.surface,
            borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
            border: Border.all(color: NimexxColors.borderSubtle),
          ),
          child: Icon(
            icon,
            size: 20,
            color: enabled ? NimexxColors.textPrimary : NimexxColors.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _pageChip(int number, bool selected, VoidCallback? onTap) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: NimexxAnimatedPress(
        onTap: onTap,
        child: AnimatedContainer(
          duration: NimexxTokens.animFast,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? NimexxColors.accent : NimexxColors.surface,
            borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
            border: Border.all(
              color: selected
                  ? NimexxColors.accentBright
                  : NimexxColors.borderSubtle,
            ),
          ),
          child: Text(
            '$number',
            style: NimexxTypography.numeric(
              color: selected ? Colors.white : NimexxColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
