// widgets/episode/modern_quality_section.dart
import 'package:flutter/material.dart';
import '../../model/episode_detail.dart';

class ModernQualitySection extends StatefulWidget {
  final EpisodeDetail episode;
  final Function(StreamLink) onStreamButtonPressed;
  final bool isFetchingStream;
  final StreamLink? activeStream;

  const ModernQualitySection({
    super.key,
    required this.episode,
    required this.onStreamButtonPressed,
    this.isFetchingStream = false,
    this.activeStream,
  });

  @override
  State<ModernQualitySection> createState() => _ModernQualitySectionState();
}

class _ModernQualitySectionState extends State<ModernQualitySection> {
  final Set<String> _expandedQualities = {};
  bool _initializedExpansion = false;

  // Modern color scheme
  static const Color primaryOrange = Color(0xFFE54B3C);
  static const Color ctaCrimson = Color(0xFFD93829);
  static const Color surfaceColor = Color(0xFF131620);
  static const Color surfaceElevated = Color(0xFF1B202E);

  List<StreamLink> _filteredLinks(List<StreamLink> raw) {
    final nativeOnly = raw.where((s) => s.isNativelyPlayable).toList();
    nativeOnly.sort((a, b) => (a.isDirect ? 0 : 1).compareTo(b.isDirect ? 0 : 1));
    return nativeOnly;
  }

  @override
  Widget build(BuildContext context) {
    final l1080 = _filteredLinks(widget.episode.mirror1080p);
    final l720 = _filteredLinks(widget.episode.mirror720p);
    final l480 = _filteredLinks(widget.episode.mirror480p);
    final l360 = _filteredLinks(widget.episode.mirror360p);

    final activeQ = (widget.activeStream?.quality ?? '').toLowerCase();
    if (!_initializedExpansion && activeQ.isNotEmpty) {
      _expandedQualities.add(activeQ);
      _initializedExpansion = true;
    }

    final int qualityCount = [l1080, l720, l480, l360]
        .where((list) => list.isNotEmpty)
        .length;
    final int totalServers =
        l360.length + l480.length + l720.length + l1080.length;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: primaryOrange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: primaryOrange.withValues(alpha: 0.25)),
                ),
                child: const Center(
                  child: Icon(Icons.high_quality, color: primaryOrange, size: 18),
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Kualitas Video',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    '$qualityCount pilihan kualitas • Player Native',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey[400],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (totalServers == 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Belum ada pilihan kualitas video tersedia.',
                style: TextStyle(fontSize: 12, color: Colors.grey[400]),
              ),
            )
          else ...[
            _buildQualityOption('1080p', 'Full HD', 'FHD', l1080),
            _buildQualityOption('720p', 'High Definition', 'HD', l720),
            _buildQualityOption('480p', 'Ringan & Jernih', 'SD', l480),
            _buildQualityOption('360p', 'Hemat Kuota', 'SD', l360),
          ],
        ],
      ),
    );
  }

  Widget _buildQualityOption(
    String quality,
    String description,
    String badge,
    List<StreamLink> links,
  ) {
    final isExpanded = _expandedQualities.contains(quality);
    final isActiveQuality =
        (widget.activeStream?.quality ?? '').toLowerCase() == quality;

    if (links.isEmpty) return const SizedBox.shrink();

    if (!isExpanded) {
      return GestureDetector(
        onTap: () {
          setState(() {
            _expandedQualities.add(quality);
          });
        },
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: surfaceElevated,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isActiveQuality
                  ? primaryOrange.withValues(alpha: 0.45)
                  : Colors.white.withValues(alpha: 0.05),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 24,
                    decoration: BoxDecoration(
                      color: isActiveQuality
                          ? primaryOrange
                          : Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Center(
                      child: Text(
                        badge,
                        style: TextStyle(
                          color: isActiveQuality ? Colors.white : Colors.grey[300],
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '$quality • $description',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isActiveQuality ? FontWeight.bold : FontWeight.w500,
                      color: isActiveQuality ? Colors.white : Colors.white70,
                    ),
                  ),
                  if (isActiveQuality) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: primaryOrange.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'Aktif',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: primaryOrange,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const Icon(Icons.keyboard_arrow_down, color: Colors.white54, size: 16),
            ],
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: primaryOrange.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primaryOrange.withValues(alpha: 0.28)),
      ),
      child: Column(
        children: [
          GestureDetector(
            onTap: () {
              setState(() {
                _expandedQualities.remove(quality);
              });
            },
            child: Container(
              padding: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: primaryOrange.withValues(alpha: 0.12)),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 28,
                        height: 24,
                        decoration: BoxDecoration(
                          color: ctaCrimson,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Center(
                          child: Text(
                            badge,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '$quality • $description',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  const Icon(Icons.keyboard_arrow_up, color: Colors.white54, size: 16),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              childAspectRatio: 2.5,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: links.length,
            itemBuilder: (context, index) {
              final link = links[index];
              final isSelected = widget.activeStream != null &&
                  widget.activeStream!.playableUrl == link.playableUrl;
              return _buildStreamButton(
                link,
                isSelected || (widget.activeStream == null && index == 0),
              );
            },
          ),
        ],
      ),
    );
  }

  String _subtitleFor(StreamLink link, bool isHighlighted) {
    if (widget.activeStream != null &&
        widget.activeStream!.playableUrl == link.playableUrl) {
      return 'Sedang diputar';
    }
    if (link.isDirect) {
      return isHighlighted ? 'Player Native • Cepat' : 'Player Native';
    }
    return 'Cadangan Native';
  }

  Widget _buildStreamButton(StreamLink link, bool isRecommended) {
    return GestureDetector(
      onTap: () => widget.onStreamButtonPressed(link),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: isRecommended ? ctaCrimson : surfaceElevated,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isRecommended
                ? Colors.transparent
                : Colors.white.withValues(alpha: 0.06),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    link.driver,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isRecommended ? FontWeight.bold : FontWeight.w600,
                      color: isRecommended ? Colors.white : Colors.grey[200],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (widget.isFetchingStream)
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        isRecommended ? Colors.white : Colors.grey,
                      ),
                    ),
                  )
                else
                  Icon(
                    Icons.play_circle_outline,
                    color: isRecommended ? Colors.white : Colors.grey[400],
                    size: 15,
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              _subtitleFor(link, isRecommended),
              style: TextStyle(
                fontSize: 10,
                color: isRecommended
                    ? Colors.white.withValues(alpha: 0.88)
                    : Colors.grey[400],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
