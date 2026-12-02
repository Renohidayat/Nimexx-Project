import 'package:flutter/material.dart';
import '../pages/episode_page.dart';
import '../service/download_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_state_view.dart';

/// Displays queued, downloading, paused, and completed offline episode downloads.
class OfflineDownloadsView extends StatelessWidget {
  final bool embedded;

  const OfflineDownloadsView({super.key, this.embedded = true});

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DownloadService.instance,
      builder: (context, _) {
        final items = DownloadService.instance.items;
        if (items.isEmpty) {
          return NimexxStateViews.emptyView(
            icon: Icons.download_for_offline_outlined,
            title: 'Belum Ada Unduhan Offline',
            subtitle:
                'Unduh episode dari halaman pemutar video untuk menonton kapan saja tanpa kuota.',
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final item = items[index];
            final bool isDone = item.isCompleted;
            final bool isActive =
                item.status == OfflineDownloadStatus.downloading;
            final bool isPaused = item.status == OfflineDownloadStatus.paused;
            final bool isFailed = item.status == OfflineDownloadStatus.failed;

            String statusLabel;
            Color statusColor;
            if (isDone) {
              statusLabel = 'Siap Offline • ${item.quality.toUpperCase()}';
              statusColor = NimexxColors.success;
            } else if (isActive) {
              statusLabel =
                  'Mengunduh ${(item.progress * 100).round()}% • ${item.quality.toUpperCase()}';
              statusColor = NimexxColors.accentBright;
            } else if (isPaused) {
              statusLabel = 'Dijeda (${(item.progress * 100).round()}%)';
              statusColor = Colors.amber;
            } else if (isFailed) {
              statusLabel = 'Gagal mengunduh';
              statusColor = Colors.redAccent;
            } else {
              statusLabel = 'Dalam antrean...';
              statusColor = NimexxColors.textSecondary;
            }

            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: NimexxColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: NimexxColors.borderSubtle),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 60,
                      height: 80,
                      color: NimexxColors.surfaceElevated,
                      child: item.thumbUrl.startsWith('http')
                          ? Image.network(
                              item.thumbUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const Icon(
                                Icons.movie_rounded,
                                color: Colors.white54,
                              ),
                            )
                          : const Icon(
                              Icons.movie_rounded,
                              color: Colors.white54,
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.animeTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.episodeTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.grey[400],
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '$statusLabel (${_formatBytes(item.bytesDownloaded)}'
                          '${item.totalBytes > 0 ? ' / ${_formatBytes(item.totalBytes)}' : ''})',
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (!isDone) ...[
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: item.totalBytes > 0 ? item.progress : null,
                              minHeight: 4,
                              backgroundColor: Colors.white12,
                              color: statusColor,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isDone)
                        IconButton(
                          tooltip: 'Putar Offline',
                          icon: const Icon(
                            Icons.play_circle_fill_rounded,
                            color: NimexxColors.accentBright,
                            size: 28,
                          ),
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => EpisodePage(
                                  endpoint: item.episodeId,
                                  episodeTitle: item.episodeTitle,
                                  animeTitle: item.animeTitle,
                                  thumbUrl: item.thumbUrl,
                                  animeEndpoint: item.animeEndpoint,
                                ),
                              ),
                            );
                          },
                        )
                      else if (isActive) ...[
                        IconButton(
                          tooltip: 'Jeda Unduhan',
                          icon: const Icon(
                            Icons.pause_circle_outline_rounded,
                            color: Colors.white70,
                          ),
                          onPressed: () =>
                              DownloadService.instance.pauseDownload(item.episodeId),
                        ),
                        IconButton(
                          tooltip: 'Batalkan Unduhan',
                          icon: const Icon(
                            Icons.cancel_outlined,
                            color: Colors.redAccent,
                            size: 20,
                          ),
                          onPressed: () =>
                              DownloadService.instance.cancelDownload(item.episodeId),
                        ),
                      ] else ...[
                        IconButton(
                          tooltip: 'Lanjutkan Unduhan',
                          icon: const Icon(
                            Icons.play_arrow_rounded,
                            color: NimexxColors.accentBright,
                          ),
                          onPressed: () =>
                              DownloadService.instance.resumeDownload(item.episodeId),
                        ),
                        IconButton(
                          tooltip: 'Batalkan Unduhan',
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.redAccent,
                            size: 20,
                          ),
                          onPressed: () =>
                              DownloadService.instance.cancelDownload(item.episodeId),
                        ),
                      ],
                      if (isDone)
                        IconButton(
                          tooltip: 'Hapus Unduhan',
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: Colors.redAccent,
                            size: 20,
                          ),
                          onPressed: () =>
                              DownloadService.instance.deleteDownload(item.episodeId),
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
