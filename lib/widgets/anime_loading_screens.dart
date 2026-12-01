import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../widgets/common/nimexx_state_view.dart';
import '../widgets/web_app_bar.dart';

class ModernLoadingScreens {
  static Widget buildLoadingScreen({
    int selectedIndex = 0,
    Function(int)? onMenuSelected,
  }) {
    final loadingContent = NimexxStateViews.posterGridSkeleton();

    if (kIsWeb && onMenuSelected != null) {
      return Column(
        children: [
          WebAppBar(selectedIndex: selectedIndex, onSelected: onMenuSelected),
          Expanded(child: loadingContent),
        ],
      );
    }

    return loadingContent;
  }

  static Widget buildErrorScreen(
    String error, {
    int selectedIndex = 0,
    Function(int)? onMenuSelected,
    VoidCallback? onRetry,
  }) {
    final errorContent = NimexxStateViews.errorView(
      message: error,
      onRetry: onRetry,
    );

    if (kIsWeb && onMenuSelected != null) {
      return Column(
        children: [
          WebAppBar(selectedIndex: selectedIndex, onSelected: onMenuSelected),
          Expanded(child: errorContent),
        ],
      );
    }

    return errorContent;
  }

  static Widget buildNoDataScreen({
    int selectedIndex = 0,
    Function(int)? onMenuSelected,
    VoidCallback? onRetry,
  }) {
    final noDataContent = NimexxStateViews.emptyView(
      title: 'Belum Ada Anime',
      subtitle: 'Daftar anime tidak ditemukan saat ini. Coba muat ulang halaman.',
      actionLabel: onRetry != null ? 'Muat Ulang' : null,
      onAction: onRetry,
    );

    if (kIsWeb && onMenuSelected != null) {
      return Column(
        children: [
          WebAppBar(selectedIndex: selectedIndex, onSelected: onMenuSelected),
          Expanded(child: noDataContent),
        ],
      );
    }

    return noDataContent;
  }
}
