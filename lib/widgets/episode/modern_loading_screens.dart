import 'package:flutter/material.dart';
import '../../widgets/common/nimexx_state_view.dart';

class ModernLoadingScreens {
  static Widget buildLoadingScreen() => NimexxStateViews.detailSkeleton();

  static Widget buildErrorScreen(String error, {VoidCallback? onRetry}) {
    return NimexxStateViews.errorView(
      title: 'Gagal Memuat Episode',
      message: error,
      onRetry: onRetry,
    );
  }

  static Widget buildNoDataScreen({VoidCallback? onRetry}) {
    return NimexxStateViews.emptyView(
      title: 'Episode Tidak Tersedia',
      subtitle: 'Stream episode tidak ditemukan. Coba muat ulang beberapa saat lagi.',
      actionLabel: onRetry != null ? 'Muat Ulang' : null,
      onAction: onRetry,
    );
  }
}
