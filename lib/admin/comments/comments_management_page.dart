import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../theme/nimexx_theme.dart';
import '../../widgets/common/nimexx_components.dart';
import '../../widgets/common/nimexx_state_view.dart';
import '../../widgets/sidebar_admin.dart';

/// Admin moderation page handling both Broken Stream reports (`stream_reports`)
/// and Reported Comments (`reports`).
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

  Future<void> _deleteReportedComment({
    required String reportId,
    required String episodeId,
    required String commentId,
  }) async {
    if (episodeId.isNotEmpty && commentId.isNotEmpty) {
      await FirebaseFirestore.instance
          .collection('episodes')
          .doc(episodeId)
          .collection('comments')
          .doc(commentId)
          .delete();
    }
    await _dismissCommentReport(reportId);
  }

  @override
  Widget build(BuildContext context) {
    return AdminScaffold(
      currentRoute: '/admin/comments',
      title: 'Moderasi & Laporan',
      subtitle: 'Tindak lanjuti link video rusak dan komentar yang dilaporkan',
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: NimexxSegmentedPills(
              labels: const ['Stream Rusak', 'Komentar Terlapor'],
              selectedIndex: _tabIndex,
              onChanged: (idx) => setState(() => _tabIndex = idx),
            ),
          ),
          Expanded(
            child: _tabIndex == 0
                ? _buildStreamReportsTab()
                : _buildCommentReportsTab(),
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
                          'Server: $driver ${quality.isNotEmpty ? "• $quality" : ""}',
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
            final episodeId = (d['episodeId'] ?? '').toString();
            final commentId = (d['commentId'] ?? '').toString();
            final reason = (d['reason'] ?? 'Dilaporkan pengguna').toString();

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
                  Text(
                    'Episode: $episodeId',
                    style: NimexxTypography.subtitle(),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Alasan: $reason',
                    style: NimexxTypography.body(
                      color: NimexxColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => _dismissCommentReport(doc.id),
                        child: const Text('Abaikan'),
                      ),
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
