import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import '../service/achievement_service.dart';
import '../service/device_platform_service.dart';
import '../service/rank_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_anime_image.dart';
import '../widgets/user_avatar_widget.dart';

/// Complete payload driving the multi-slide Nimexx Award / Recap story experience.
class NimexxAwardData {
  final String displayName;
  final String photoUrl;
  final int userLevel;
  final String rankCode;
  final int totalEpisodes;
  final int totalFavorites;
  final int totalComments;
  final int streakDays;
  final int year;
  final List<Map<String, dynamic>> topFavorites;
  final List<Map<String, dynamic>> recentHistory;

  const NimexxAwardData({
    required this.displayName,
    this.photoUrl = '',
    this.userLevel = 1,
    this.rankCode = 'E',
    required this.totalEpisodes,
    required this.totalFavorites,
    required this.totalComments,
    required this.streakDays,
    required this.year,
    this.topFavorites = const [],
    this.recentHistory = const [],
  });

  String get hoursWatched => ((totalEpisodes * 24) / 60).toStringAsFixed(1);

  RankTier get rankTier => RankService.getRankForLevel(userLevel);

  List<NimexxBadge> get badges => AchievementService.instance.evaluateBadges(
        totalEpisodes: totalEpisodes,
        totalFavorites: totalFavorites,
        totalComments: totalComments,
        streakDays: streakDays,
      );

  /// Merges top favorites with recent watched entries so Slide 2 always displays up to 5 picks.
  List<Map<String, dynamic>> get showcaseFavorites {
    final result = <Map<String, dynamic>>[];
    final seen = <String>{};

    for (final fav in topFavorites) {
      final title = (fav['title'] ?? '').toString().trim();
      final ep = (fav['endpoint'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      final key = (ep.isNotEmpty ? ep : title).toLowerCase();
      if (seen.add(key)) {
        result.add({
          'title': title,
          'thumb': (fav['thumb'] ?? fav['thumbUrl'] ?? '').toString(),
          'endpoint': ep,
        });
      }
      if (result.length >= 5) return result;
    }

    for (final hist in recentHistory) {
      final title = (hist['animeTitle'] ?? hist['title'] ?? '').toString().trim();
      final ep = (hist['animeEndpoint'] ?? hist['episodeId'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      final key = (ep.isNotEmpty ? ep : title).toLowerCase();
      if (seen.add(key)) {
        result.add({
          'title': title,
          'thumb': (hist['thumb'] ?? hist['thumbUrl'] ?? '').toString(),
          'endpoint': ep,
        });
      }
      if (result.length >= 5) break;
    }

    return result;
  }

  String buildShareSummaryText() {
    final unlocked = badges.where((b) => b.unlocked).map((b) => b.title).toList();
    final topNames = showcaseFavorites
        .take(5)
        .indexed
        .map((e) => '${e.$1 + 1}. ${e.$2['title']}')
        .join('\n');
    return 'Nimexx Award $year — $displayName (${rankTier.badgeName} • Lv.$userLevel)\n'
        '$totalEpisodes Episode ditonton ($hoursWatched Jam) | Streak $streakDays Hari\n'
        '${unlocked.isNotEmpty ? 'Lencana: ${unlocked.join(', ')}\n' : ''}'
        '${topNames.isNotEmpty ? 'Anime Favorit:\n$topNames' : ''}'
        .trim();
  }
}

/// Interactive Recap & Award Hero Banner Card matching the entry card in ProfilePage.
class NimexxAwardBannerCard extends StatelessWidget {
  final int year;
  final VoidCallback onOpenAward;

  const NimexxAwardBannerCard({
    super.key,
    required this.year,
    required this.onOpenAward,
  });

  @override
  Widget build(BuildContext context) {
    final digits = year.toString().split('');
    const digitColors = [
      Color(0xFFF4F5F7),
      Color(0xFFE54B3C),
      Color(0xFF2563EB),
      Color(0xFFF43F5E),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFF1E27), Color(0xFFD92638), Color(0xFF8B1320)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (int i = 0; i < digits.length; i++)
                Transform.rotate(
                  angle: i.isEven ? -0.07 : 0.07,
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: 44,
                    height: 48,
                    decoration: BoxDecoration(
                      color: digitColors[i % digitColors.length],
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.55),
                        width: 1.5,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black38,
                          blurRadius: 8,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      digits[i],
                      style: GoogleFonts.oswald(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: (i == 0) ? const Color(0xFF111827) : Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Nimexx Award & Recap',
            style: GoogleFonts.outfit(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Kenang perjalanan anime & lencana terbaikmu',
            textAlign: TextAlign.center,
            style: NimexxTypography.caption(
              color: Colors.white.withValues(alpha: 0.88),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onOpenAward,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF111827),
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child: Text(
                'Buka Nimexx Award',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-screen multi-slide interactive story experience for Nimexx Award & Recap.
class NimexxAwardPage extends StatefulWidget {
  final NimexxAwardData data;
  final bool autoAdvance;

  const NimexxAwardPage({
    super.key,
    required this.data,
    this.autoAdvance = true,
  });

  static Future<void> open(
    BuildContext context, {
    required NimexxAwardData data,
  }) {
    return Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        pageBuilder: (_, anim, __) => FadeTransition(
          opacity: anim,
          child: NimexxAwardPage(data: data),
        ),
        transitionDuration: const Duration(milliseconds: 280),
      ),
    );
  }

  @override
  State<NimexxAwardPage> createState() => _NimexxAwardPageState();
}

class _NimexxAwardPageState extends State<NimexxAwardPage>
    with TickerProviderStateMixin {
  static const int _slideCount = 6;
  static const Duration _slideDuration = Duration(milliseconds: 6500);

  int _currentSlide = 0;
  bool _isPaused = false;
  bool _isSharing = false;
  int _activeCalendarQuarter = 0;

  // Interactive 3D card drag state (used on Slide 3 metallic plaque & Slide 6 collectible trophy)
  double _tiltX = 0.0;
  double _tiltY = 0.0;

  late final AnimationController _progressCtrl;
  late final AnimationController _ambientCtrl;
  late final AnimationController _enterCtrl;
  final List<GlobalKey> _boundaryKeys =
      List.generate(_slideCount, (_) => GlobalKey());

  @override
  void initState() {
    super.initState();
    _progressCtrl = AnimationController(vsync: this, duration: _slideDuration);
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    )..repeat();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..forward();

    _progressCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed &&
          widget.autoAdvance &&
          !_isPaused &&
          mounted) {
        if (_currentSlide < _slideCount - 1) {
          _goToSlide(_currentSlide + 1);
        }
      }
    });

    if (widget.autoAdvance) {
      _progressCtrl.forward();
    } else {
      _progressCtrl.value = 1.0;
    }
  }

  @override
  void dispose() {
    _progressCtrl.dispose();
    _ambientCtrl.dispose();
    _enterCtrl.dispose();
    super.dispose();
  }

  void _goToSlide(int index) {
    final target = index.clamp(0, _slideCount - 1);
    setState(() {
      _currentSlide = target;
      _tiltX = 0.0;
      _tiltY = 0.0;
    });
    _enterCtrl
      ..reset()
      ..forward();
    _progressCtrl.reset();
    if (widget.autoAdvance && !_isPaused) {
      _progressCtrl.forward();
    } else if (!widget.autoAdvance) {
      _progressCtrl.value = 1.0;
    }
  }

  void _togglePause() {
    setState(() => _isPaused = !_isPaused);
    if (_isPaused) {
      _progressCtrl.stop();
    } else if (widget.autoAdvance && _progressCtrl.value < 1.0) {
      _progressCtrl.forward();
    }
  }

  void _onDragUpdate3D(DragUpdateDetails d) {
    setState(() {
      _tiltY = (_tiltY + d.delta.dx * 0.008).clamp(-0.36, 0.36);
      _tiltX = (_tiltX - d.delta.dy * 0.008).clamp(-0.36, 0.36);
    });
  }

  void _onDragEnd3D(DragEndDetails _) {
    setState(() {
      _tiltX = 0.0;
      _tiltY = 0.0;
    });
  }

  Future<File?> _captureCurrentSlideFile() async {
    try {
      final ctx = _boundaryKeys[_currentSlide].currentContext;
      if (ctx == null) return null;
      final boundary = ctx.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;

      final image = await boundary.toImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return null;
      final bytes = byteData.buffer.asUint8List();

      final baseDir = await DevicePlatformService.instance.getAppStorageDir() ??
          Directory.systemTemp.path;
      final outDir = Directory('$baseDir/nimexx_awards');
      if (!outDir.existsSync()) {
        await outDir.create(recursive: true);
      }
      final file = File(
        '${outDir.path}/nimexx_award_${widget.data.year}_card_${_currentSlide + 1}.png',
      );
      await file.writeAsBytes(bytes, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  Future<void> _shareCurrentAward({bool downloadOnly = false}) async {
    if (_isSharing) return;
    final wasPaused = _isPaused;
    if (!wasPaused) _progressCtrl.stop();
    setState(() => _isSharing = true);

    try {
      final summary = widget.data.buildShareSummaryText();
      if (kIsWeb) {
        await SharePlus.instance.share(ShareParams(text: summary));
        return;
      }

      final file = await _captureCurrentSlideFile();
      if (!mounted) return;

      if (downloadOnly && file != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Kartu Award tersimpan: ${file.path.split('/').last}'),
            action: SnackBarAction(
              label: 'Bagikan',
              onPressed: () {
                unawaited(
                  SharePlus.instance.share(
                    ShareParams(files: [XFile(file.path)], text: summary),
                  ),
                );
              },
            ),
          ),
        );
        return;
      }

      if (file != null) {
        await SharePlus.instance.share(
          ShareParams(files: [XFile(file.path)], text: summary),
        );
      } else {
        await SharePlus.instance.share(ShareParams(text: summary));
      }
    } finally {
      if (mounted) {
        setState(() => _isSharing = false);
        if (!wasPaused && widget.autoAdvance && _progressCtrl.value < 1.0) {
          _progressCtrl.forward();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            // Active story canvas wrapped cleanly inside RepaintBoundary for crisp PNG export
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onLongPressStart: (_) {
                  if (!_isPaused) _togglePause();
                },
                onLongPressEnd: (_) {
                  if (_isPaused) _togglePause();
                },
                onTapUp: (details) {
                  final width = MediaQuery.sizeOf(context).width;
                  if (details.localPosition.dx < width * 0.30) {
                    if (_currentSlide > 0) _goToSlide(_currentSlide - 1);
                  } else {
                    if (_currentSlide < _slideCount - 1) {
                      _goToSlide(_currentSlide + 1);
                    }
                  }
                },
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 340),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: KeyedSubtree(
                    key: ValueKey('award_slide_$_currentSlide'),
                    child: RepaintBoundary(
                      key: _boundaryKeys[_currentSlide],
                      child: _buildSlideContent(_currentSlide),
                    ),
                  ),
                ),
              ),
            ),

            // Top progress segments + control header
            Positioned(
              top: 10,
              left: 12,
              right: 12,
              child: Column(
                children: [
                  Row(
                    children: [
                      for (int i = 0; i < _slideCount; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: SizedBox(
                                height: 3.2,
                                child: i < _currentSlide
                                    ? const ColoredBox(color: Colors.white)
                                    : (i == _currentSlide
                                        ? AnimatedBuilder(
                                            animation: _progressCtrl,
                                            builder: (_, __) => LinearProgressIndicator(
                                              value: _progressCtrl.value,
                                              backgroundColor:
                                                  Colors.white.withValues(alpha: 0.3),
                                              valueColor:
                                                  const AlwaysStoppedAnimation<Color>(
                                                Colors.white,
                                              ),
                                            ),
                                          )
                                        : ColoredBox(
                                            color:
                                                Colors.white.withValues(alpha: 0.28),
                                          )),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.play_arrow_rounded,
                              color: NimexxColors.accentBright,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Nimexx Award ${widget.data.year}',
                              style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Slide Sebelumnya',
                              visualDensity: VisualDensity.compact,
                              onPressed: _currentSlide > 0
                                  ? () => _goToSlide(_currentSlide - 1)
                                  : null,
                              icon: Icon(
                                Icons.chevron_left_rounded,
                                color: _currentSlide > 0
                                    ? Colors.white
                                    : Colors.white38,
                              ),
                            ),
                            IconButton(
                              tooltip: _isPaused ? 'Lanjutkan' : 'Jeda',
                              visualDensity: VisualDensity.compact,
                              onPressed: _togglePause,
                              icon: Icon(
                                _isPaused
                                    ? Icons.play_arrow_rounded
                                    : Icons.pause_rounded,
                                color: Colors.white,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Slide Berikutnya',
                              visualDensity: VisualDensity.compact,
                              onPressed: _currentSlide < _slideCount - 1
                                  ? () => _goToSlide(_currentSlide + 1)
                                  : null,
                              icon: Icon(
                                Icons.chevron_right_rounded,
                                color: _currentSlide < _slideCount - 1
                                    ? Colors.white
                                    : Colors.white38,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Tutup',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => Navigator.pop(context),
                              icon: const Icon(
                                Icons.close_rounded,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Bottom Share & Download Bar matching the video layout
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Row(
                children: [
                  Material(
                    color: Colors.black.withValues(alpha: 0.72),
                    shape: const CircleBorder(
                      side: BorderSide(color: Colors.white24),
                    ),
                    child: IconButton(
                      tooltip: 'Simpan Kartu PNG',
                      onPressed: _isSharing
                          ? null
                          : () => _shareCurrentAward(downloadOnly: true),
                      icon: const Icon(
                        Icons.download_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isSharing
                          ? null
                          : () => _shareCurrentAward(downloadOnly: false),
                      icon: _isSharing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.share_rounded, size: 18),
                      label: Text(
                        _isSharing ? 'Menyiapkan Kartu...' : 'Bagikan',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.black.withValues(alpha: 0.78),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                          side: const BorderSide(color: Colors.white24),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditorialCaption(String text, {String? subtext}) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 310),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.black, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Colors.black45,
            blurRadius: 12,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              color: const Color(0xFF111827),
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
          ),
          if (subtext != null && subtext.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtext,
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                color: const Color(0xFF4B5563),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOvalPillTitle(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 10),
      decoration: ShapeDecoration(
        color: Colors.white,
        shape: StadiumBorder(
          side: const BorderSide(color: Colors.black, width: 1.6),
        ),
        shadows: const [
          BoxShadow(
            color: Colors.black26,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Text(
        label.toUpperCase(),
        textAlign: TextAlign.center,
        style: GoogleFonts.oswald(
          color: const Color(0xFF111827),
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.3,
        ),
      ),
    );
  }

  Widget _buildSlideContent(int index) {
    switch (index) {
      case 0:
        return _buildSlide1Opener();
      case 1:
        return _buildSlide2Favorites();
      case 2:
        return _buildSlide3Trophy3D();
      case 3:
        return _buildSlide4LedStats();
      case 4:
        return _buildSlide5Calendar();
      default:
        return _buildSlide6FinalAwardCard();
    }
  }

  // Slide 1: Vivid coral-red backdrop + orbiting 3D glossy awards + editorial callout
  Widget _buildSlide1Opener() {
    return AnimatedBuilder(
      animation: Listenable.merge([_ambientCtrl, _enterCtrl]),
      builder: (_, __) {
        final t = _ambientCtrl.value * 2 * math.pi;
        final enter = Curves.easeOutBack.transform(_enterCtrl.value.clamp(0.0, 1.0));
        return Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0.0, -0.1),
              radius: 0.95,
              colors: [Color(0xFFFFEDE8), Color(0xFFFF6E61), Color(0xFFD92638)],
              stops: [0.0, 0.55, 1.0],
            ),
          ),
          child: Stack(
            children: [
              // Floating glossy Chrome Play Award (top-right)
              Positioned(
                top: 130 + math.sin(t) * 10,
                right: 26 + math.cos(t) * 6,
                child: Transform.rotate(
                  angle: -0.22 + math.sin(t) * 0.08,
                  child: _buildGlossySilverPlaque(size: 108, mini: true),
                ),
              ),
              // Floating Rainbow Gloss Ring (top-left)
              Positioned(
                top: 90 + math.cos(t * 0.9) * 12,
                left: -18,
                child: Transform.rotate(
                  angle: 0.4 + math.sin(t) * 0.06,
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        width: 24,
                        color: const Color(0xFF60A5FA).withValues(alpha: 0.85),
                      ),
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 16),
                      ],
                    ),
                  ),
                ),
              ),
              // Floating crimson star bottom-right
              Positioned(
                bottom: 130 + math.sin(t + 1.4) * 14,
                right: 34,
                child: Transform.rotate(
                  angle: t * 0.25,
                  child: const Icon(
                    Icons.star_rounded,
                    size: 72,
                    color: Colors.white,
                  ),
                ),
              ),
              // Sparkle glints
              Positioned(
                top: 240,
                left: 56 + math.sin(t * 1.4) * 6,
                child: const Icon(Icons.auto_awesome, color: Colors.white, size: 28),
              ),
              Center(
                child: Transform.scale(
                  scale: enter.clamp(0.8, 1.08),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: _buildEditorialCaption(
                      'Tahun luar biasa di Nimexx pun berlalu',
                      subtext: '${widget.data.displayName} • ${widget.data.year}',
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // Slide 2: Sky-blue backdrop + floating circular anime medallions + Top 5 Ranked List
  Widget _buildSlide2Favorites() {
    final items = widget.data.showcaseFavorites;
    return AnimatedBuilder(
      animation: Listenable.merge([_ambientCtrl, _enterCtrl]),
      builder: (_, __) {
        final t = _ambientCtrl.value * 2 * math.pi;
        return Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.35),
              radius: 1.05,
              colors: [Color(0xFFE0F4FF), Color(0xFF7DD3FC), Color(0xFF1D4ED8)],
              stops: [0.0, 0.55, 1.0],
            ),
          ),
          padding: const EdgeInsets.fromLTRB(20, 88, 20, 88),
          child: Column(
            children: [
              _buildOvalPillTitle('Anime Favorit'),
              const SizedBox(height: 18),
              // Floating Circular Medallions Cluster
              SizedBox(
                height: 148,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (items.length > 1)
                      Positioned(
                        left: 16,
                        top: 24 + math.sin(t + 1) * 7,
                        child: _buildCircularPosterMedallion(
                          items[1],
                          size: 76,
                          rank: 2,
                        ),
                      ),
                    if (items.length > 2)
                      Positioned(
                        right: 16,
                        top: 20 + math.cos(t + 2) * 7,
                        child: _buildCircularPosterMedallion(
                          items[2],
                          size: 72,
                          rank: 3,
                        ),
                      ),
                    if (items.isNotEmpty)
                      Positioned(
                        top: 8 + math.sin(t) * 5,
                        child: _buildCircularPosterMedallion(
                          items[0],
                          size: 112,
                          rank: 1,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.black, width: 1.4),
                  ),
                  child: items.isEmpty
                      ? Center(
                          child: Text(
                            'Simpan anime ke Favorit untuk menampilkan daftar teratasmu di Award berikutnya!',
                            textAlign: TextAlign.center,
                            style: NimexxTypography.body(
                              color: const Color(0xFF1F2937),
                            ),
                          ),
                        )
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            for (int i = 0; i < items.length; i++)
                              _buildRankedLineRow(
                                rank: i + 1,
                                title: (items[i]['title'] ?? '').toString(),
                                revealProgress: (_enterCtrl.value * 1.4 - i * 0.14)
                                    .clamp(0.0, 1.0),
                              ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCircularPosterMedallion(
    Map<String, dynamic> item, {
    required double size,
    required int rank,
  }) {
    final thumb = (item['thumb'] ?? '').toString();
    final title = (item['title'] ?? '').toString();
    final ep = (item['endpoint'] ?? '').toString();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: rank == 1 ? const Color(0xFFFFD700) : Colors.white,
          width: rank == 1 ? 3.5 : 2.5,
        ),
        boxShadow: const [
          BoxShadow(color: Colors.black38, blurRadius: 12, offset: Offset(0, 6)),
        ],
      ),
      child: ClipOval(
        child: NimexxAnimeImage(
          imageUrl: thumb,
          title: title,
          endpoint: ep,
          fit: BoxFit.cover,
        ),
      ),
    );
  }

  Widget _buildRankedLineRow({
    required int rank,
    required String title,
    required double revealProgress,
  }) {
    return Opacity(
      opacity: revealProgress,
      child: Transform.translate(
        offset: Offset((1 - revealProgress) * 18, 0),
        child: Row(
          children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: rank == 1
                    ? const Color(0xFFD93829)
                    : const Color(0xFFF3F4F6),
                border: Border.all(color: Colors.black, width: 1.2),
              ),
              child: Text(
                '$rank',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: rank == 1 ? Colors.white : Colors.black,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.oswald(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                  letterSpacing: 0.7,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Slide 3: Interactive 3D Metallic Nimexx Trophy Charm on Chain (Drag to rotate + Sheen)
  Widget _buildSlide3Trophy3D() {
    final top = widget.data.showcaseFavorites.firstOrNull;
    final topTitle = (top?['title'] ?? 'Petualangan Anime').toString();
    final topThumb = (top?['thumb'] ?? '').toString();
    final topEndpoint = (top?['endpoint'] ?? '').toString();

    return AnimatedBuilder(
      animation: _ambientCtrl,
      builder: (_, __) {
        final sway = math.sin(_ambientCtrl.value * 2 * math.pi) * 0.04;
        return GestureDetector(
          onPanUpdate: _onDragUpdate3D,
          onPanEnd: _onDragEnd3D,
          child: Container(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0.1, 0.05),
                radius: 1.0,
                colors: [Color(0xFFFFFFFF), Color(0xFFBFE6FF), Color(0xFF3B82F6)],
                stops: [0.0, 0.52, 1.0],
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Chain visual suspending the award charm
                Positioned(
                  top: 60,
                  child: CustomPaint(
                    size: const Size(120, 120),
                    painter: _MetallicChainPainter(),
                  ),
                ),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(height: 36),
                    Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.0014)
                        ..rotateX(_tiltX)
                        ..rotateY(_tiltY + sway),
                      child: _buildGlossySilverPlaque(
                        size: 215,
                        title: topTitle,
                        thumbUrl: topThumb,
                        endpoint: topEndpoint,
                        rankBadge: widget.data.rankTier.badgeName,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.touch_app_rounded,
                            color: Colors.white70,
                            size: 14,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Geser kartu untuk efek 3D',
                            style: NimexxTypography.caption(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _buildEditorialCaption(
                      top != null
                          ? 'Satu anime benar-benar mencuri perhatianmu'
                          : 'Perjalanan rank & koleksimu bersinar terang',
                      subtext: '$topTitle • ${widget.data.rankTier.title}',
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildGlossySilverPlaque({
    required double size,
    bool mini = false,
    String title = '',
    String thumbUrl = '',
    String endpoint = '',
    String rankBadge = '',
  }) {
    final sheenShift = (_tiltY * 1.8).clamp(-1.0, 1.0);
    return Container(
      width: size,
      height: size * 0.72,
      padding: EdgeInsets.all(mini ? 8 : 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(mini ? 18 : 26),
        gradient: LinearGradient(
          begin: Alignment(-1.0 + sheenShift, -1.0),
          end: Alignment(1.0 + sheenShift, 1.0),
          colors: const [
            Color(0xFFFFFFFF),
            Color(0xFFD1D5DB),
            Color(0xFF9CA3AF),
            Color(0xFFF3F4F6),
            Color(0xFF6B7280),
          ],
          stops: const [0.0, 0.28, 0.55, 0.78, 1.0],
        ),
        border: Border.all(color: Colors.white, width: mini ? 1.5 : 2.5),
        boxShadow: const [
          BoxShadow(
            color: Colors.black45,
            blurRadius: 22,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: mini
          ? Center(
              child: Container(
                width: size * 0.42,
                height: size * 0.30,
                decoration: BoxDecoration(
                  color: const Color(0xFF1F2937),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
            )
          : Row(
              children: [
                if (thumbUrl.isNotEmpty || title.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: size * 0.36,
                      height: double.infinity,
                      child: NimexxAnimeImage(
                        imageUrl: thumbUrl,
                        title: title,
                        endpoint: endpoint,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: NimexxColors.accent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'NIMEXX #1',
                          style: GoogleFonts.oswald(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.oswald(
                          color: const Color(0xFF111827),
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                      if (rankBadge.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          rankBadge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: const Color(0xFF374151),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  // Slide 4: Glossy 3D Crimson LED Counter ("2026" style watch stats)
  Widget _buildSlide4LedStats() {
    return AnimatedBuilder(
      animation: Listenable.merge([_ambientCtrl, _enterCtrl]),
      builder: (_, __) {
        final animVal = Curves.easeOutCubic.transform(_enterCtrl.value);
        final epsCount = (widget.data.totalEpisodes * animVal).round();
        final t = _ambientCtrl.value * 2 * math.pi;

        return Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(-0.2, 0.1),
              radius: 0.95,
              colors: [Color(0xFFFFD8D6), Color(0xFFFF3838), Color(0xFF990D1C)],
              stops: [0.0, 0.56, 1.0],
            ),
          ),
          padding: const EdgeInsets.fromLTRB(22, 92, 22, 92),
          child: Stack(
            children: [
              Positioned(
                top: 0,
                right: 4,
                child: Transform.rotate(
                  angle: -0.14 + math.sin(t) * 0.04,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE11D48),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white60, width: 1.4),
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 8),
                      ],
                    ),
                    child: Text(
                      'STATISTIK TONTON',
                      style: GoogleFonts.oswald(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _buildEditorialCaption(
                    'Kebiasaan menontonmu di ${widget.data.year} unik juga',
                  ),
                  const SizedBox(height: 26),
                  // 3D Translucent Crimson LED Display
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFF4D5A), Color(0xFFC81E2B)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.55),
                        width: 2,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black45,
                          blurRadius: 20,
                          offset: Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Text(
                          '$epsCount EPISODE',
                          style: GoogleFonts.oswald(
                            color: Colors.white,
                            fontSize: 40,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2.0,
                            shadows: [
                              Shadow(
                                color: Colors.white.withValues(alpha: 0.65),
                                blurRadius: 12,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(height: 1, color: Colors.white24),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _buildLedSubStat('${widget.data.hoursWatched} JAM', 'DURASI'),
                            _buildLedSubStat('${widget.data.streakDays} HARI', 'STREAK'),
                            _buildLedSubStat('LV.${widget.data.userLevel}', widget.data.rankTier.code),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLedSubStat(String val, String label) {
    return Column(
      children: [
        Text(
          val,
          style: GoogleFonts.oswald(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
          ),
        ),
        Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white70,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  // Slide 5: Tactile Spiral Calendar ("KALENDER TONTONANMU") with expandable cards
  Widget _buildSlide5Calendar() {
    final milestones = widget.data.recentHistory.isNotEmpty
        ? widget.data.recentHistory
        : widget.data.showcaseFavorites;
    final sections = [
      (
        'AWAL TAHUN',
        const Color(0xFFBAE6FD),
        milestones.isNotEmpty ? milestones[0] : null,
      ),
      (
        'MARATON FAVORIT',
        const Color(0xFFFEF08A),
        milestones.length > 1 ? milestones[1] : null,
      ),
      (
        'MOMEN SERU',
        const Color(0xFFFBCFE8),
        milestones.length > 2 ? milestones[2] : null,
      ),
      (
        'REKAMAN TERBARU',
        const Color(0xFFFCA5A5),
        milestones.length > 3
            ? milestones[3]
            : (milestones.isNotEmpty ? milestones.last : null),
      ),
    ];

    return Container(
      color: const Color(0xFFFAF8F5),
      padding: const EdgeInsets.fromLTRB(18, 86, 18, 88),
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              _buildOvalPillTitle('Kalender Tontonanmu'),
              Positioned(
                right: -14,
                bottom: -14,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: Colors.black, width: 1.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'KETUK TAB!',
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.black,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.black, width: 1.5),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 14,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: const BoxDecoration(
                      color: Color(0xFFE53935),
                      border: Border(bottom: BorderSide(color: Colors.black, width: 1.4)),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${widget.data.year}',
                      style: GoogleFonts.oswald(
                        color: Colors.white,
                        fontSize: 38,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 3.0,
                        height: 1.0,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        for (int i = 0; i < sections.length; i++)
                          Expanded(
                            flex: _activeCalendarQuarter == i ? 3 : 1,
                            child: GestureDetector(
                              onTap: () => setState(() => _activeCalendarQuarter = i),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 240),
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: sections[i].$2,
                                  border: const Border(
                                    top: BorderSide(color: Colors.black26),
                                  ),
                                ),
                                child: _activeCalendarQuarter == i
                                    ? _buildExpandedCalendarTab(
                                        label: sections[i].$1,
                                        item: sections[i].$3,
                                      )
                                    : Row(
                                        children: [
                                          Text(
                                            sections[i].$1,
                                            style: GoogleFonts.oswald(
                                              color: const Color(0xFF111827),
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 0.8,
                                            ),
                                          ),
                                          const Spacer(),
                                          const Icon(
                                            Icons.expand_more_rounded,
                                            color: Colors.black54,
                                            size: 18,
                                          ),
                                        ],
                                      ),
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
        ],
      ),
    );
  }

  Widget _buildExpandedCalendarTab({
    required String label,
    required Map<String, dynamic>? item,
  }) {
    final title = (item?['animeTitle'] ?? item?['title'] ?? 'Belum ada tontonan').toString();
    final ep = (item?['title'] ?? '').toString();
    final thumb = (item?['thumb'] ?? item?['thumbUrl'] ?? '').toString();
    final endpoint = (item?['animeEndpoint'] ?? item?['endpoint'] ?? '').toString();

    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 64,
            height: double.infinity,
            child: NimexxAnimeImage(
              imageUrl: thumb,
              title: title,
              endpoint: endpoint,
              fit: BoxFit.cover,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: GoogleFonts.plusJakartaSans(
                  color: const Color(0xFF4B5563),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.oswald(
                  color: const Color(0xFF111827),
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
              if (ep.isNotEmpty && ep != title) ...[
                const SizedBox(height: 2),
                Text(
                  ep,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    color: const Color(0xFF374151),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // Slide 6: Final Collectible Nimexx Award Card + Unlocked Achievements (Ready to share!)
  Widget _buildSlide6FinalAwardCard() {
    final tier = widget.data.rankTier;
    final badges = widget.data.badges;
    final top = widget.data.showcaseFavorites.firstOrNull;
    final sheenShift = (_tiltY * 1.6).clamp(-1.0, 1.0);

    return GestureDetector(
      onPanUpdate: _onDragUpdate3D,
      onPanEnd: _onDragEnd3D,
      child: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.0, -0.2),
            radius: 1.0,
            colors: [Color(0xFF281219), Color(0xFF0E121B), Color(0xFF07080D)],
          ),
        ),
        padding: const EdgeInsets.fromLTRB(20, 88, 20, 88),
        child: Center(
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateX(_tiltX)
              ..rotateY(_tiltY),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(
                  begin: Alignment(-1.0 + sheenShift, -1.0),
                  end: Alignment(1.0 + sheenShift, 1.0),
                  colors: [
                    const Color(0xFF1F2436),
                    Color.lerp(const Color(0xFF151824), tier.primaryColor, 0.18)!,
                    const Color(0xFF11141F),
                  ],
                ),
                border: Border.all(
                  color: tier.primaryColor.withValues(alpha: 0.72),
                  width: 1.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: tier.primaryColor.withValues(alpha: 0.25),
                    blurRadius: 28,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      UserAvatarWidget(
                        photoUrl: widget.data.photoUrl,
                        displayName: widget.data.displayName,
                        radius: 26,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.data.displayName.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.oswald(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.0,
                              ),
                            ),
                            Text(
                              '${tier.badgeName} • Lv.${widget.data.userLevel}',
                              style: NimexxTypography.caption(
                                color: tier.primaryColor,
                              ).copyWith(fontWeight: FontWeight.w700),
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
                          color: NimexxColors.accent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${widget.data.year}',
                          style: GoogleFonts.oswald(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Stat strip
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildCardMiniStat('${widget.data.totalEpisodes}', 'Episode'),
                        _buildCardMiniStat('${widget.data.hoursWatched}j', 'Durasi'),
                        _buildCardMiniStat('${widget.data.streakDays}h', 'Streak'),
                        _buildCardMiniStat(
                          '${badges.where((b) => b.unlocked).length}/${badges.length}',
                          'Lencana',
                        ),
                      ],
                    ),
                  ),
                  if (top != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.24),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 40,
                              height: 54,
                              child: NimexxAnimeImage(
                                imageUrl: (top['thumb'] ?? '').toString(),
                                title: (top['title'] ?? '').toString(),
                                endpoint: (top['endpoint'] ?? '').toString(),
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '#1 ANIME FAVORIT',
                                  style: NimexxTypography.caption(
                                    color: NimexxColors.accentBright,
                                  ).copyWith(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  (top['title'] ?? '').toString(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NimexxTypography.subtitle().copyWith(
                                    fontSize: 13.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'PENGHARGAAN NIMEXX',
                      style: GoogleFonts.oswald(
                        color: Colors.white70,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: badges.map((b) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: b.unlocked
                              ? b.color.withValues(alpha: 0.18)
                              : Colors.white.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: b.unlocked
                                ? b.color.withValues(alpha: 0.8)
                                : Colors.white12,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              b.unlocked ? b.icon : Icons.lock_outline_rounded,
                              size: 14,
                              color: b.unlocked ? b.color : Colors.white38,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              b.title,
                              style: GoogleFonts.plusJakartaSans(
                                color: b.unlocked ? Colors.white : Colors.white38,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Geser kartu untuk putar 3D • Bagikan ke Sosmed!',
                    style: NimexxTypography.caption(color: NimexxColors.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCardMiniStat(String val, String label) {
    return Column(
      children: [
        Text(
          val,
          style: GoogleFonts.oswald(
            color: Colors.white,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          label,
          style: NimexxTypography.caption(color: NimexxColors.textMuted),
        ),
      ],
    );
  }
}

class _MetallicChainPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final linkPaint = Paint()
      ..color = const Color(0xFFD1D5DB)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2;

    final cx = size.width / 2;
    for (int i = 0; i < 4; i++) {
      final y = i * 16.0 + 8;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, y), width: 14, height: 20),
          const Radius.circular(7),
        ),
        linkPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
