import 'package:flutter/material.dart';
import '../../service/auth_service.dart';
import '../../theme/nimexx_theme.dart';

/// Shared in-app permanent account deletion flow (Play Store policy compliant).
class AccountDeletionDialog {
  AccountDeletionDialog._();

  static Future<void> show(BuildContext context) async {
    final confirmCtrl = TextEditingController();
    bool confirmed = false;
    try {
      confirmed = await showDialog<bool>(
            context: context,
            builder: (ctx) => StatefulBuilder(
              builder: (ctx, setDialogState) {
                final canConfirm =
                    confirmCtrl.text.trim().toUpperCase() == 'HAPUS';
                return AlertDialog(
                  backgroundColor: NimexxColors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: const BorderSide(color: NimexxColors.borderSubtle),
                  ),
                  title: Row(
                    children: [
                      const Icon(
                        Icons.delete_forever_rounded,
                        color: NimexxColors.danger,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Hapus Akun Permanen',
                          style: NimexxTypography.title().copyWith(fontSize: 17),
                        ),
                      ),
                    ],
                  ),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tindakan ini permanen dan tidak dapat dibatalkan. Data profil, favorit, riwayat tontonan, dan notifikasi akun Anda akan dihapus.',
                          style: NimexxTypography.body(
                            color: NimexxColors.textSecondary,
                          ).copyWith(fontSize: 13),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Ketik HAPUS untuk mengonfirmasi:',
                          style: NimexxTypography.caption(
                            color: NimexxColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: confirmCtrl,
                          textCapitalization: TextCapitalization.characters,
                          style: NimexxTypography.body(),
                          onChanged: (_) => setDialogState(() {}),
                          decoration: InputDecoration(
                            hintText: 'HAPUS',
                            hintStyle: NimexxTypography.body(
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
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Batal'),
                    ),
                    ElevatedButton(
                      onPressed: canConfirm ? () => Navigator.pop(ctx, true) : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: NimexxColors.danger,
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Hapus Akun'),
                    ),
                  ],
                );
              },
            ),
          ) ??
          false;
    } finally {
      confirmCtrl.dispose();
    }

    if (!confirmed || !context.mounted) return;

    final authService = AuthService();
    String? password;
    String? error = await _runWithProgress(
      context,
      () => authService.deleteCurrentAccount(),
    );

    if (error == 'requires-recent-login' && context.mounted) {
      password = await _promptPasswordReauth(context);
      if (password == null || password.isEmpty || !context.mounted) return;
      error = await _runWithProgress(
        context,
        () => authService.deleteCurrentAccount(password: password),
      );
    }

    if (!context.mounted) return;
    if (error == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: NimexxColors.surfaceElevated,
          content: Text(
            'Akun Anda berhasil dihapus secara permanen.',
            style: TextStyle(color: Colors.white),
          ),
        ),
      );
      Navigator.of(context, rootNavigator: true)
          .pushNamedAndRemoveUntil('/', (_) => false);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: NimexxColors.danger,
          content: Text(error, style: const TextStyle(color: Colors.white)),
        ),
      );
    }
  }

  static Future<String?> _runWithProgress(
    BuildContext context,
    Future<String?> Function() action,
  ) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(
          child: CircularProgressIndicator(color: NimexxColors.accentBright),
        ),
      ),
    );
    try {
      return await action();
    } finally {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }
  }

  static Future<String?> _promptPasswordReauth(BuildContext context) async {
    final pwdCtrl = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: NimexxColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: NimexxColors.borderSubtle),
          ),
          title: Text(
            'Verifikasi Kata Sandi',
            style: NimexxTypography.title().copyWith(fontSize: 16),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Untuk keamanan, masukkan kata sandi akun Anda sebelum menghapus permanen.',
                style: NimexxTypography.body(
                  color: NimexxColors.textSecondary,
                ).copyWith(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pwdCtrl,
                obscureText: true,
                style: NimexxTypography.body(),
                decoration: InputDecoration(
                  hintText: 'Kata sandi',
                  filled: true,
                  fillColor: NimexxColors.surfaceElevated,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, pwdCtrl.text.trim()),
              style: ElevatedButton.styleFrom(
                backgroundColor: NimexxColors.danger,
                foregroundColor: Colors.white,
              ),
              child: const Text('Konfirmasi'),
            ),
          ],
        ),
      );
    } finally {
      pwdCtrl.dispose();
    }
  }
}
