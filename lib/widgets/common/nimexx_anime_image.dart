import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../service/artwork_recovery_service.dart';
import '../../theme/nimexx_theme.dart';

/// Displays an anime poster/thumbnail with automatic proxy migration and
/// title-based multi-source artwork recovery (AniList -> active API -> Kitsu)
/// whenever a stored URL from a previous API is empty or broken.
class NimexxAnimeImage extends StatefulWidget {
  final String imageUrl;
  final String title;
  final String endpoint;
  final BoxFit fit;
  final Alignment alignment;
  final FilterQuality filterQuality;
  final double? width;
  final double? height;
  final int? memCacheWidth;
  final Widget? placeholder;
  final Widget? fallback;

  const NimexxAnimeImage({
    super.key,
    required this.imageUrl,
    this.title = '',
    this.endpoint = '',
    this.fit = BoxFit.cover,
    this.alignment = const Alignment(0, -0.25),
    this.filterQuality = FilterQuality.medium,
    this.width,
    this.height,
    this.memCacheWidth,
    this.placeholder,
    this.fallback,
  });

  @override
  State<NimexxAnimeImage> createState() => _NimexxAnimeImageState();
}

class _NimexxAnimeImageState extends State<NimexxAnimeImage> {
  late String _activeUrl;
  bool _recoveryAttempted = false;
  bool _primaryFailed = false;

  @override
  void initState() {
    super.initState();
    _initUrl();
  }

  @override
  void didUpdateWidget(covariant NimexxAnimeImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.title != widget.title ||
        oldWidget.endpoint != widget.endpoint) {
      _recoveryAttempted = false;
      _primaryFailed = false;
      _initUrl();
    }
  }

  void _initUrl() {
    _activeUrl = ArtworkRecoveryService.instance.resolveDisplayUrl(
      widget.imageUrl,
      title: widget.title,
      endpoint: widget.endpoint,
    );
    if (_activeUrl.isEmpty) {
      _triggerRecovery();
    }
  }

  void _triggerRecovery() {
    if (_recoveryAttempted) return;
    if (widget.title.trim().isEmpty && widget.endpoint.trim().isEmpty) return;
    _recoveryAttempted = true;
    unawaited(_recoverAsync());
  }

  Future<void> _recoverAsync() async {
    final recovered = await ArtworkRecoveryService.instance.recoverCoverUrl(
      title: widget.title,
      endpoint: widget.endpoint,
      brokenUrl: _activeUrl.isNotEmpty ? _activeUrl : widget.imageUrl,
    );
    if (!mounted) return;
    if (recovered != null && recovered.isNotEmpty && recovered != _activeUrl) {
      setState(() {
        _activeUrl = recovered;
        _primaryFailed = false;
      });
    }
  }

  Widget _defaultPlaceholder() {
    return widget.placeholder ??
        const ColoredBox(color: NimexxColors.surfaceElevated);
  }

  Widget _defaultFallback() {
    return widget.fallback ??
        const ColoredBox(
          color: NimexxColors.surfaceElevated,
          child: Center(
            child: Icon(
              Icons.movie_outlined,
              color: NimexxColors.textMuted,
              size: 26,
            ),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    if (_activeUrl.isEmpty || _primaryFailed) {
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: _defaultFallback(),
      );
    }

    return CachedNetworkImage(
      imageUrl: _activeUrl,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      alignment: widget.alignment,
      filterQuality: widget.filterQuality,
      memCacheWidth: widget.memCacheWidth,
      placeholder: (_, __) => _defaultPlaceholder(),
      errorWidget: (_, __, ___) {
        if (!_recoveryAttempted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _triggerRecovery();
          });
          return _defaultPlaceholder();
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_primaryFailed) {
            setState(() => _primaryFailed = true);
          }
        });
        return _defaultFallback();
      },
    );
  }
}
