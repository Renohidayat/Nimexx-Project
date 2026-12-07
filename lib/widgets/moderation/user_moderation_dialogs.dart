import 'package:flutter/material.dart';
import '../../service/user_moderation_service.dart';
import '../../theme/nimexx_theme.dart';

/// Shared dialogs for reporting abusive UGC and blocking/unblocking users.
class UserModerationDialogs {
  UserModerationDialogs._();

  static const List<String> _reasons = [
    'Spam atau promosi tidak relevan',
    'Ujaran kebencian atau pelecehan',
    'Spoiler tanpa peringatan',
    'Konten tidak pantas / melanggar aturan',
    'Lainnya',
  ];

  static Future<bool> showReportDialog(
    BuildContext context, {
    required String targetUid,
    required String type,
    required String targetName,
    String? contentId,
    String? episodeId,
    String? contentSnippet,
  }) async {
    String selectedReason = _reasons.first;
    bool alsoBlock = false;
    final noteCtrl = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            backgroundColor: NimexxColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: NimexxColors.borderSubtle),
            ),
            title: Text(
              'Laporkan ${targetName.trim().isEmpty ? 'Konten' : targetName.trim()}',
              style: NimexxTypography.title().copyWith(fontSize: 16),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Pilih alasan laporan agar tim moderasi dapat meninjau konten ini.',
                    style: NimexxTypography.caption(),
                  ),
                  const SizedBox(height: 10),
                  ..._reasons.map((r) {
                    final selected = selectedReason == r;
                    return InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setDialogState(() => selectedReason = r),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Row(
                          children: [
                            Icon(
                              selected
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              size: 18,
                              color: selected
                                  ? NimexxColors.accentBright
                                  : NimexxColors.textMuted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                r,
                                style: NimexxTypography.body().copyWith(
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 2,
                    maxLength: 200,
                    style: NimexxTypography.body().copyWith(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Catatan tambahan (opsional)',
                      hintStyle: NimexxTypography.caption(
                        color: NimexxColors.textMuted,
                      ),
                      filled: true,
                      fillColor: NimexxColors.surfaceElevated,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(
                          color: NimexxColors.borderSubtle,
                        ),
                      ),
                    ),
                  ),
                  if (targetUid.trim().isNotEmpty &&
                      !UserModerationService.instance.isBlocked(targetUid))
                    CheckboxListTile(
                      value: alsoBlock,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      activeColor: NimexxColors.danger,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        'Sekaligus blokir pengguna ini',
                        style: NimexxTypography.caption(
                          color: NimexxColors.textPrimary,
                        ),
                      ),
                      onChanged: (v) =>
                          setDialogState(() => alsoBlock = v == true),
                    ),
                ],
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
                  backgroundColor: NimexxColors.accent,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Kirim Laporan'),
              ),
            ],
          ),
        ),
      );

      if (confirmed != true) return false;
      final note = noteCtrl.text.trim();
      final fullReason =
          note.isNotEmpty ? '$selectedReason: $note' : selectedReason;
      final ok = await UserModerationService.instance.submitReport(
        targetUid: targetUid,
        type: type,
        reason: fullReason,
        targetName: targetName,
        contentId: contentId,
        episodeId: episodeId,
        contentSnippet: contentSnippet,
      );
      if (ok && alsoBlock) {
        await UserModerationService.instance.blockUser(targetUid);
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor:
                ok ? NimexxColors.surfaceElevated : NimexxColors.danger,
            content: Text(
              ok
                  ? (alsoBlock
                      ? 'Laporan terkirim dan pengguna telah diblokir.'
                      : 'Laporan terkirim ke tim moderasi.')
                  : 'Gagal mengirim laporan. Pastikan Anda sudah login.',
              style: const TextStyle(color: Colors.white),
            ),
          ),
        );
      }
      return ok;
    } finally {
      noteCtrl.dispose();
    }
  }

  static Future<bool> confirmToggleBlock(
    BuildContext context, {
    required String targetUid,
    required String targetName,
  }) async {
    final svc = UserModerationService.instance;
    final currentlyBlocked = svc.isBlocked(targetUid);
    final label = targetName.trim().isEmpty ? 'pengguna ini' : targetName.trim();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NimexxColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: NimexxColors.borderSubtle),
        ),
        title: Text(
          currentlyBlocked ? 'Buka Blokir $label?' : 'Blokir $label?',
          style: NimexxTypography.title().copyWith(fontSize: 16),
        ),
        content: Text(
          currentlyBlocked
              ? 'Pesan dan komentar dari pengguna ini akan kembali ditampilkan.'
              : 'Pesan dan komentar dari pengguna ini akan disembunyikan dari tampilan Anda dan mereka tidak dapat mengirimi Anda pesan pribadi.',
          style: NimexxTypography.body(
            color: NimexxColors.textSecondary,
          ).copyWith(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  currentlyBlocked ? NimexxColors.accent : NimexxColors.danger,
              foregroundColor: Colors.white,
            ),
            child: Text(currentlyBlocked ? 'Buka Blokir' : 'Blokir'),
          ),
        ],
      ),
    );

    if (confirmed != true) return false;
    final ok = currentlyBlocked
        ? await svc.unblockUser(targetUid)
        : await svc.blockUser(targetUid);

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor:
              ok ? NimexxColors.surfaceElevated : NimexxColors.danger,
          content: Text(
            ok
                ? (currentlyBlocked
                    ? '$label tidak lagi diblokir.'
                    : '$label telah diblokir.')
                : 'Gagal memperbarui status blokir.',
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );
    }
    return ok;
  }
}
