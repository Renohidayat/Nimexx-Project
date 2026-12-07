import 'package:flutter/material.dart';
import '../widgets/common/nimexx_state_view.dart';

class ModernLoadingScreens {
  static Widget buildLoadingScreen() => NimexxStateViews.detailSkeleton();

  static Widget buildErrorScreen(String error, {VoidCallback? onRetry}) {
    return NimexxStateViews.errorView(
      title: 'Gagal Memuat Anime',
      message: error,
      onRetry: onRetry,
    );
  }

  static Widget buildNoDataScreen({VoidCallback? onRetry}) {
    return NimexxStateViews.emptyView(
      title: 'Anime Tidak Tersedia',
      subtitle: 'Detail seri tidak ditemukan atau sedang mengalami gangguan.',
      actionLabel: onRetry != null ? 'Muat Ulang' : null,
      onAction: onRetry,
    );
  }
}
