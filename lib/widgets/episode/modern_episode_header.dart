// widgets/episode/modern_episode_header.dart
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../model/episode_detail.dart';

class ModernEpisodeHeader extends StatelessWidget {
  final EpisodeDetail episode;
  final VoidCallback onBackPressed;
  final bool isWeb;
  final VoidCallback? onMinimizePressed;
  final VoidCallback? onCastPressed;
  final bool isCastActive;
  final bool canMinimize;

  const ModernEpisodeHeader({
    super.key,
    required this.episode,
    required this.onBackPressed,
    this.isWeb = false,
    this.onMinimizePressed,
    this.onCastPressed,
    this.isCastActive = false,
    this.canMinimize = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF0B0D13).withValues(alpha: 0.85),
        border: const Border(
          bottom: BorderSide(color: Colors.white10),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                GestureDetector(
                  onTap: onBackPressed,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFF131620), // surface
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: const Icon(Icons.arrow_back_ios_new, size: 16, color: Colors.white70),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: Color(0xFFE54B3C),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            "STREAMING SEKARANG",
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: const Color(0xFFE54B3C),
                              letterSpacing: 1.0,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        episode.title,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (onCastPressed != null) ...[
            const SizedBox(width: 8),
            Tooltip(
              message: 'Sambung ke TV / PC / Device Lain',
              child: InkWell(
                onTap: onCastPressed,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: isCastActive
                        ? const Color(0xFFD93829).withValues(alpha: 0.22)
                        : const Color(0xFF131620),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isCastActive
                          ? const Color(0xFFE54B3C).withValues(alpha: 0.7)
                          : Colors.white10,
                    ),
                  ),
                  child: Icon(
                    isCastActive
                        ? Icons.cast_connected_rounded
                        : Icons.cast_rounded,
                    size: 18,
                    color: isCastActive
                        ? const Color(0xFFE54B3C)
                        : Colors.white70,
                  ),
                ),
              ),
            ),
          ],
          if (canMinimize && onMinimizePressed != null) ...[
            const SizedBox(width: 8),
            Tooltip(
              message: 'Perkecil pemutar (Mini-Player)',
              child: InkWell(
                onTap: onMinimizePressed,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: const Color(0xFF131620),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: const Icon(
                    Icons.picture_in_picture_alt_rounded,
                    size: 17,
                    color: Colors.white70,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
