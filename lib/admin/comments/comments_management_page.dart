import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../theme/nimexx_theme.dart';
import '../../widgets/common/nimexx_components.dart';
import '../../widgets/common/nimexx_state_view.dart';
import '../../widgets/sidebar_admin.dart';

/// Admin moderation & QoE console handling Broken Streams (`stream_reports`),
/// Reported Comments (`reports`), and Telemetry/Error logs (`telemetry_events`).
class CommentsManagementPage extends StatefulWidget {
  const CommentsManagementPage({super.key});

  @override
  State<CommentsManagementPage> createState() => _CommentsManagementPageState();
}

class _CommentsManagementPageState extends State<CommentsManagementPage> {
  int _tabIndex = 0;

  Future<void> _resolveStreamReport(String docId) async {
    await FirebaseFirestore.instance
        .collection('stream_reports')
        .doc(docId)
        .delete();
  }

  Future<void> _dismissCommentReport(String reportId) async {
    await FirebaseFirestore.instance
        .collection('reports')
        .doc(reportId)
        .delete();
  }

  Future<void> _deleteTelemetryEvent(String docId) async {
    await FirebaseFirestore.instance
        .collection('telemetry_events')
        .doc(docId)
        .delete();
  }

  Future<void> _clearCollectionBatch(String collectionName) async {
    final snap = await FirebaseFirestore.instance
        .collection(collectionName)
        .limit(50)
        .get();
    if (snap.docs.isEmpty) return;
    final batch = FirebaseFirestore.instance.batch();
    for (final doc in snap.docs) {
      batch.delete(doc.reference);
    }
    await batch.commit();
  }

  Future<void> _deleteReportedComment({
    required String reportId,
    required String episodeId,
    required String commentId,
  }) async {
    if (episodeId.isNotEmpty && commentId.isNotEmpty) {
      final safeEpisodeId = episodeId.replaceAll('/', '__');
      await FirebaseFirestore.instance
          .collection('episodes')
          .doc(safeEpisodeId)
          .collection('comments')
          .doc(commentId)
          .delete();
    }
    await _dismissCommentReport(reportId);
  }

  String _formatWhen(dynamic val) {
    DateTime? dt;
    if (val is Timestamp) dt = val.toDate();
    if (val is int) dt = DateTime.fromMillisecondsSinceEpoch(val);
    if (val is String) dt = DateTime.tryParse(val);
    if (dt == null) return '';
    return timeago.format(dt, locale: 'id');
  }

  @override
  Widget build(BuildContext context) {
    return AdminScaffold(
      currentRoute: '/admin/comments',
      title: 'Moderasi & Telemetri',
      subtitle: 'Tindak lanjuti stream rusak, komentar terlapor, & log error',
      actions: [
        if (_tabIndex == 0 || _tabIndex == 2)
          IconButton(
            tooltip: 'Bersihkan antrean tab ini',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: () async {
              final target =
                  _tabIndex == 0 ? 'stream_reports' : 'telemetry_events';
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: NimexxColors.surface,
                  title: Text(
                    'Bersihkan Tab Ini?',
                    style: NimexxTypography.title(),
                  ),
                  content: Text(
                    'Menghapus hingga 50 item teratas di $target.',
                    style: NimexxTypography.body(
                      color: NimexxColors.textSecondary,
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Batal'),
                    ),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: NimexxColors.danger,
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Bersihkan'),
                    ),
                  ],
                ),
              );
              if (ok == true) {
                await _clearCollectionBatch(target);
              }
            },
          ),
      ],
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: NimexxSegmentedPills(
                labels: const [
                  'Stream Rusak',
                  'Komentar Terlapor',
                  'Telemetri & Error',
                ],
                selectedIndex: _tabIndex,
                onChanged: (idx) => setState(() => _tabIndex = idx),
              ),
            ),
          ),
          Expanded(
            child: _tabIndex == 0
                ? _buildStreamReportsTab()
                : (_tabIndex == 1
                    ? _buildCommentReportsTab()
                    : _buildTelemetryTab()),
          ),
        ],
      ),
    );
  }

  Widget _buildStreamReportsTab() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('stream_reports')
          .orderBy('createdAtMs', descending: true)
          .limit(80)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return NimexxStateViews.listSkeleton(count: 5);
        }
        if (snapshot.hasError) {
          return NimexxStateViews.errorView(
            title: 'Gagal memuat laporan stream',
            message: 'Periksa aturan Firestore admin untuk stream_reports.',
            onRetry: () => setState(() {}),
          );
        }
        final docs = snapshot.data?.docs ?? const [];
        if (docs.isEmpty) {
          return NimexxStateViews.emptyView(
            icon: Icons.check_circle_outline_rounded,
            title: 'Tidak Ada Stream Rusak',
            subtitle:
                'Laporan server video bermasalah dari pengguna akan muncul di sini.',
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          itemCount: docs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (_, idx) {
            final doc = docs[idx];
            final d = doc.data();
            final title = (d['animeTitle'] ?? 'Anime').toString();
            final epId = (d['episodeId'] ?? '').toString();
            final driver = (d['activeDriver'] ?? '-').toString();
            final quality = (d['quality'] ?? '').toString();
            final note = (d['note'] ?? '').toString();
            final when = _formatWhen(d['createdAt'] ?? d['createdAtMs']);

            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: NimexxColors.surface,
                borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                border: Border.all(color: NimexxColors.borderSubtle),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$title ($epId)',
                          style: NimexxTypography.subtitle(),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Server: $driver'
                          '${quality.isNotEmpty ? " • $quality" : ""}'
                          '${when.isNotEmpty ? " • $when" : ""}',
                          style: NimexxTypography.caption(
                            color: NimexxColors.textSecondary,
                          ),
                        ),
                        if (note.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Catatan: $note',
                            style: NimexxTypography.body(
                              color: NimexxColors.textPrimary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton(
                    onPressed: () => _resolveStreamReport(doc.id),
                    child: const Text('Selesai'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildCommentReportsTab() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('reports')
          .limit(80)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return NimexxStateViews.listSkeleton(count: 5);
        }
        if (snapshot.hasError) {
          return NimexxStateViews.errorView(
            title: 'Gagal memuat laporan komentar',
            message: 'Periksa koneksi dan izin admin Firestore.',
            onRetry: () => setState(() {}),
          );
        }
        final docs = snapshot.data?.docs ?? const [];
        if (docs.isEmpty) {
          return NimexxStateViews.emptyView(
            icon: Icons.verified_user_outlined,
            title: 'Tidak Ada Komentar Terlapor',
            subtitle: 'Antrean moderasi komentar bersih.',
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          itemCount: docs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (_, idx) {
            final doc = docs[idx];
            final d = doc.data();
            final reportType = (d['type'] ?? 'comment').toString();
            final episodeId = (d['episodeId'] ?? '').toString();
            final commentId = (d['commentId'] ?? '').toString();
            final targetName = (d['targetName'] ?? '').toString();
            final commentContent = (d['commentContent'] ?? '').toString();
            final reason = (d['reason'] ?? 'Dilaporkan pengguna').toString();
            final when = _formatWhen(d['createdAt'] ?? d['reportedAt'] ?? d['timestamp']);
            final canDeleteComment =
                episodeId.isNotEmpty && commentId.isNotEmpty && reportType == 'comment';
            final headerTitle = episodeId.isNotEmpty
                ? 'Episode: $episodeId'
                : (targetName.isNotEmpty
                    ? 'Laporan $reportType: $targetName'
                    : 'Laporan $reportType');

            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: NimexxColors.surface,
                borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                border: Border.all(color: NimexxColors.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          headerTitle,
                          style: NimexxTypography.subtitle(),
                        ),
                      ),
                      if (when.isNotEmpty)
                        Text(
                          when,
                          style: NimexxTypography.caption(
                            color: NimexxColors.textMuted,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Alasan: $reason',
                    style: NimexxTypography.body(
                      color: NimexxColors.textSecondary,
                    ),
                  ),
                  if (commentContent.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: NimexxColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: NimexxColors.borderSubtle),
                      ),
                      child: Text(
                        commentContent,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: NimexxTypography.caption(
                          color: NimexxColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => _dismissCommentReport(doc.id),
                        child: const Text('Abaikan'),
                      ),
                      if (canDeleteComment) ...[
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () => _deleteReportedComment(
                            reportId: doc.id,
                            episodeId: episodeId,
                            commentId: commentId,
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: NimexxColors.accent,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('Hapus Komentar'),
                        ),
                      ],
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

  Widget _buildTelemetryTab() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('telemetry_events')
          .orderBy('createdAt', descending: true)
          .limit(80)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return NimexxStateViews.listSkeleton(count: 5);
        }
        if (snapshot.hasError) {
          return NimexxStateViews.errorView(
            title: 'Gagal memuat log telemetri',
            message: 'Periksa aturan Firestore admin untuk telemetry_events.',
            onRetry: () => setState(() {}),
          );
        }
        final docs = snapshot.data?.docs ?? const [];
        if (docs.isEmpty) {
          return NimexxStateViews.emptyView(
            icon: Icons.monitor_heart_outlined,
            title: 'Log Telemetri Bersih',
            subtitle: 'Belum ada error aplikasi atau kegagalan player terbaru.',
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          itemCount: docs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (_, idx) {
            final doc = docs[idx];
            final d = doc.data();
            final type = (d['type'] ?? 'error').toString();
            final fatal = d['fatal'] == true;
            final title = type == 'qoe'
                ? 'Player ${d['event'] ?? 'qoe'} (${d['episodeId'] ?? '-'})'
                : 'Error: ${d['context'] ?? 'unhandled'}';
            final msg = (d['message'] ?? d['detail'] ?? '').toString();
            final platform = (d['platform'] ?? '-').toString();
            final when = _formatWhen(d['createdAt'] ?? d['ts']);
            final tagColor = fatal
                ? NimexxColors.danger
                : (type == 'qoe' ? NimexxColors.info : NimexxColors.warning);

            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: NimexxColors.surface,
                borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                border: Border.all(color: NimexxColors.borderSubtle),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: tagColor.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                fatal
                                    ? 'FATAL'
                                    : type.toUpperCase(),
                                style: TextStyle(
                                  color: tagColor,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '$platform ${when.isNotEmpty ? "• $when" : ""}',
                              style: NimexxTypography.caption(
                                color: NimexxColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NimexxTypography.subtitle().copyWith(
                            fontSize: 13.5,
                          ),
                        ),
                        if (msg.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            msg,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: NimexxTypography.caption(
                              color: NimexxColors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Hapus log',
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: NimexxColors.textMuted,
                    ),
                    onPressed: () => _deleteTelemetryEvent(doc.id),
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
