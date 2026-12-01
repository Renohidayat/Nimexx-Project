import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../service/remote_config_service.dart';
import '../theme/nimexx_theme.dart';
import 'common/nimexx_components.dart';

/// Unbypassable gate screen displayed over all routes when `maintenance == true`
/// or when the installed app version/build fails `min_version` / `min_build_number`.
class AppGateScreen extends StatefulWidget {
  final AppGateState gate;
  final Future<void> Function()? onCheckStatus;
  final Future<void> Function(String url)? onOpenUpdateUrl;

  const AppGateScreen({
    super.key,
    required this.gate,
    this.onCheckStatus,
    this.onOpenUpdateUrl,
  });

  @override
  State<AppGateScreen> createState() => _AppGateScreenState();
}

class _AppGateScreenState extends State<AppGateScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnim;
  bool _isLaunchingUrl = false;
  bool _isCheckingLocal = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: NimexxTokens.animSlow,
      vsync: this,
    );
    _fadeAnim = CurvedAnimation(
      parent: _controller,
      curve: NimexxTokens.curveStandard,
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _formatDate(String? dateString) {
    if (dateString == null || dateString.trim().isEmpty) {
      return 'Menunggu konfirmasi';
    }
    try {
      final date = DateTime.parse(dateString.trim());
      return DateFormat('dd MMM yyyy, HH:mm', 'id_ID').format(date);
    } catch (_) {
      return dateString;
    }
  }

  String _formatDuration(int? minutes) {
    if (minutes == null || minutes <= 0) return 'Secepatnya';
    if (minutes < 60) return '$minutes menit';
    final hours = minutes ~/ 60;
    final mins = minutes % 60;
    if (mins == 0) return '$hours jam';
    return '$hours jam $mins menit';
  }

  Future<void> _openUpdateLink() async {
    if (_isLaunchingUrl) return;
    final safeUrl = RemoteConfigService.sanitizeUpdateUrl(
      widget.gate.downloadUrl,
    );

    if (widget.onOpenUpdateUrl != null) {
      await widget.onOpenUpdateUrl!(safeUrl);
      return;
    }

    setState(() => _isLaunchingUrl = true);
    HapticFeedback.lightImpact();

    try {
      final uri = Uri.parse(safeUrl);
      bool opened = false;
      if (await canLaunchUrl(uri)) {
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      if (!opened) {
        opened = await launchUrl(uri, mode: LaunchMode.platformDefault);
      }

      if (!mounted) return;
      if (!opened) {
        await Clipboard.setData(ClipboardData(text: safeUrl));
        if (!mounted) return;
        _showFeedback(
          'Browser tidak merespons. Link unduhan sudah disalin ke clipboard.',
          isError: true,
        );
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: safeUrl));
      if (mounted) {
        _showFeedback(
          'Gagal membuka link langsung. Link unduhan disalin ke clipboard.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isLaunchingUrl = false);
    }
  }

  Future<void> _copyLink() async {
    final safeUrl = RemoteConfigService.sanitizeUpdateUrl(
      widget.gate.downloadUrl,
    );
    await Clipboard.setData(ClipboardData(text: safeUrl));
    if (mounted) {
      _showFeedback('Link pembaruan disalin ke clipboard.');
    }
  }

  Future<void> _handleCheckStatus() async {
    if (_isCheckingLocal || widget.gate.isChecking) return;
    setState(() => _isCheckingLocal = true);
    HapticFeedback.selectionClick();
    try {
      if (widget.onCheckStatus != null) {
        await widget.onCheckStatus!();
        return;
      }
      final ok = await RemoteConfigService.forceCheckGate();
      if (!mounted) return;
      final currentGate = RemoteConfigService.gateNotifier.value;
      if (!ok) {
        _showFeedback(
          'Tidak dapat terhubung ke server. Periksa koneksi internet Anda.',
          isError: true,
        );
      } else if (currentGate.isMaintenance) {
        _showFeedback('Sistem masih dalam masa pemeliharaan.');
      } else if (currentGate.isForceUpdate) {
        _showFeedback(
          'Pembaruan ke v${currentGate.targetVersionLabel} tetap wajib sebelum melanjutkan.',
        );
      }
    } finally {
      if (mounted) setState(() => _isCheckingLocal = false);
    }
  }

  void _showFeedback(String msg, {bool isError = false}) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? NimexxColors.accent : NimexxColors.surfaceElevated,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gate = widget.gate;
    final isForceUpdate = gate.isForceUpdate;
    final busyChecking = _isCheckingLocal || gate.isChecking;
    final hasValidLink =
        RemoteConfigService.sanitizeUpdateUrl(gate.downloadUrl, fallback: '')
            .isNotEmpty;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: NimexxColors.canvas,
        body: Stack(
          children: [
            Positioned(
              top: -110,
              right: -70,
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (isForceUpdate
                          ? NimexxColors.accent
                          : NimexxColors.warning)
                      .withValues(alpha: 0.14),
                ),
              ),
            ),
            SafeArea(
              child: FadeTransition(
                opacity: _fadeAnim,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Padding(
                      padding: const EdgeInsets.all(NimexxTokens.spaceLg),
                      child: Column(
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              physics: const BouncingScrollPhysics(),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  const SizedBox(height: NimexxTokens.spaceLg),
                                  _buildHeroBadge(isForceUpdate),
                                  const SizedBox(height: NimexxTokens.spaceBase),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isForceUpdate
                                          ? NimexxColors.accentSoft
                                          : NimexxColors.warningSoft,
                                      borderRadius: BorderRadius.circular(
                                        NimexxTokens.radiusPill,
                                      ),
                                      border: Border.all(
                                        color: isForceUpdate
                                            ? NimexxColors.accentBorder
                                            : NimexxColors.warning
                                                .withValues(alpha: 0.4),
                                      ),
                                    ),
                                    child: Text(
                                      isForceUpdate
                                          ? 'KEAMANAN & PEMBARUAN WAJIB'
                                          : 'PEMELIHARAAN SISTEM',
                                      style: NimexxTypography.caption(
                                        color: isForceUpdate
                                            ? NimexxColors.accentBright
                                            : NimexxColors.warning,
                                      ).copyWith(
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: NimexxTokens.spaceMd),
                                  Text(
                                    gate.title.isNotEmpty
                                        ? gate.title
                                        : (isForceUpdate
                                            ? 'Pembaruan Wajib Tersedia'
                                            : 'Pemeliharaan Sistem'),
                                    textAlign: TextAlign.center,
                                    style: NimexxTypography.headline(),
                                  ),
                                  const SizedBox(height: NimexxTokens.spaceSm),
                                  Text(
                                    gate.reason,
                                    textAlign: TextAlign.center,
                                    style: NimexxTypography.body(
                                      color: NimexxColors.textSecondary,
                                    ).copyWith(height: 1.55),
                                  ),
                                  const SizedBox(height: NimexxTokens.spaceLg),
                                  if (isForceUpdate)
                                    _buildVersionComparisonCard(gate)
                                  else
                                    _buildMaintenanceInfoCard(gate),
                                  if (gate.newFeatures.isNotEmpty) ...[
                                    const SizedBox(height: NimexxTokens.spaceBase),
                                    _buildChangelogCard(gate.newFeatures),
                                  ],
                                  const SizedBox(height: NimexxTokens.spaceLg),
                                ],
                              ),
                            ),
                          ),
                          if (isForceUpdate) ...[
                            NimexxButton(
                              label: 'Unduh & Update Aplikasi',
                              icon: Icons.system_update_alt_rounded,
                              expand: true,
                              isLoading: _isLaunchingUrl,
                              onPressed: hasValidLink ? _openUpdateLink : null,
                            ),
                            const SizedBox(height: NimexxTokens.spaceSm),
                            Row(
                              children: [
                                Expanded(
                                  child: NimexxButton(
                                    label: 'Salin Link',
                                    icon: Icons.copy_rounded,
                                    variant: NimexxButtonVariant.secondary,
                                    expand: true,
                                    onPressed: hasValidLink ? _copyLink : null,
                                  ),
                                ),
                                const SizedBox(width: NimexxTokens.spaceSm),
                                Expanded(
                                  child: NimexxButton(
                                    label: 'Cek Ulang',
                                    icon: Icons.refresh_rounded,
                                    variant: NimexxButtonVariant.secondary,
                                    expand: true,
                                    isLoading: busyChecking,
                                    onPressed: _handleCheckStatus,
                                  ),
                                ),
                              ],
                            ),
                          ] else ...[
                            NimexxButton(
                              label: 'Periksa Status Server',
                              icon: Icons.refresh_rounded,
                              expand: true,
                              isLoading: busyChecking,
                              onPressed: _handleCheckStatus,
                            ),
                            if (hasValidLink) ...[
                              const SizedBox(height: NimexxTokens.spaceSm),
                              NimexxButton(
                                label: 'Buka Link Pembaruan',
                                icon: Icons.open_in_new_rounded,
                                variant: NimexxButtonVariant.secondary,
                                expand: true,
                                isLoading: _isLaunchingUrl,
                                onPressed: _openUpdateLink,
                              ),
                            ],
                          ],
                          const SizedBox(height: NimexxTokens.spaceMd),
                          Text(
                            isForceUpdate
                                ? 'Akses versi lama dinonaktifkan demi keamanan pengguna.'
                                : 'Aplikasi akan terbuka otomatis saat pemeliharaan selesai.',
                            textAlign: TextAlign.center,
                            style: NimexxTypography.caption(
                              color: NimexxColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroBadge(bool isForceUpdate) {
    final badgeColor =
        isForceUpdate ? NimexxColors.accentBright : NimexxColors.warning;
    return Container(
      width: 76,
      height: 76,
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(NimexxTokens.radiusXl),
        border: Border.all(color: badgeColor.withValues(alpha: 0.38)),
      ),
      child: Icon(
        isForceUpdate
            ? Icons.verified_user_rounded
            : Icons.construction_rounded,
        size: 38,
        color: badgeColor,
      ),
    );
  }

  Widget _buildVersionComparisonCard(AppGateState gate) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(NimexxTokens.spaceBase),
      decoration: BoxDecoration(
        color: NimexxColors.surface,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
        border: Border.all(color: NimexxColors.borderSubtle),
      ),
      child: Column(
        children: [
          _versionRow(
            icon: Icons.phone_android_rounded,
            label: 'Versi Terpasang',
            value: 'v${gate.currentVersion} (Build ${gate.currentBuildNumber})',
            badge: 'Versi Lama',
            badgeColor: NimexxColors.danger,
            badgeBg: NimexxColors.dangerSoft,
          ),
          const Divider(color: NimexxColors.borderSubtle, height: 22),
          _versionRow(
            icon: Icons.new_releases_rounded,
            label: 'Versi Minimum Wajib',
            value:
                'v${gate.targetVersionLabel} (Build ${gate.minBuildNumber}+)',
            badge: 'Wajib Update',
            badgeColor: NimexxColors.success,
            badgeBg: NimexxColors.successSoft,
          ),
        ],
      ),
    );
  }

  Widget _versionRow({
    required IconData icon,
    required String label,
    required String value,
    required String badge,
    required Color badgeColor,
    required Color badgeBg,
  }) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: NimexxColors.surfaceElevated,
            borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
          ),
          child: Icon(icon, size: 20, color: NimexxColors.textSecondary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: NimexxTypography.caption(color: NimexxColors.textMuted),
              ),
              const SizedBox(height: 2),
              Text(value, style: NimexxTypography.numeric()),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: badgeBg,
            borderRadius: BorderRadius.circular(NimexxTokens.radiusXs),
          ),
          child: Text(
            badge,
            style: NimexxTypography.caption(color: badgeColor)
                .copyWith(fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget _buildMaintenanceInfoCard(AppGateState gate) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(NimexxTokens.spaceBase),
      decoration: BoxDecoration(
        color: NimexxColors.surface,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
        border: Border.all(color: NimexxColors.borderSubtle),
      ),
      child: Column(
        children: [
          _infoItem(
            Icons.schedule_rounded,
            'Mulai Pemeliharaan',
            _formatDate(gate.startDate),
          ),
          const Divider(color: NimexxColors.borderSubtle, height: 20),
          _infoItem(
            Icons.event_available_rounded,
            'Estimasi Selesai',
            _formatDate(gate.endDate),
          ),
          if (gate.durationMinutes != null && gate.durationMinutes! > 0) ...[
            const Divider(color: NimexxColors.borderSubtle, height: 20),
            _infoItem(
              Icons.hourglass_bottom_rounded,
              'Perkiraan Durasi',
              _formatDuration(gate.durationMinutes),
            ),
          ],
        ],
      ),
    );
  }

  Widget _infoItem(IconData icon, String label, String value) {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: NimexxColors.surfaceElevated,
            borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
          ),
          child: Icon(icon, size: 18, color: NimexxColors.textSecondary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: NimexxTypography.caption(color: NimexxColors.textMuted),
              ),
              const SizedBox(height: 2),
              Text(value, style: NimexxTypography.body(color: NimexxColors.textPrimary)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildChangelogCard(List<String> features) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(NimexxTokens.spaceBase),
      decoration: BoxDecoration(
        color: NimexxColors.accentSoft,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
        border: Border.all(color: NimexxColors.accentBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: NimexxColors.accentBright,
              ),
              const SizedBox(width: 8),
              Text(
                'Pembaruan di Versi Baru',
                style: NimexxTypography.subtitle(),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...features.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.only(top: 7, right: 10),
                    decoration: const BoxDecoration(
                      color: NimexxColors.accentBright,
                      shape: BoxShape.circle,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      item,
                      style: NimexxTypography.body(
                        color: NimexxColors.textPrimary,
                      ),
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
}

/// Backward-compatible wrapper preserving the legacy `MaintenanceDialog` API.
class MaintenanceDialog extends StatelessWidget {
  final String downloadUrl;
  final String? startDate;
  final String? endDate;
  final String? reason;
  final List<String>? newFeatures;
  final String? title;
  final int? durationMinutes;

  const MaintenanceDialog({
    super.key,
    required this.downloadUrl,
    this.startDate,
    this.endDate,
    this.reason,
    this.newFeatures,
    this.title,
    this.durationMinutes,
  });

  @override
  Widget build(BuildContext context) {
    final gate = AppGateState(
      mode: AppGateMode.maintenance,
      currentVersion: RemoteConfigService.installedVersion,
      currentBuildNumber: RemoteConfigService.installedBuildNumber,
      minVersion: RemoteConfigService.minVersion,
      minBuildNumber: RemoteConfigService.minBuildNumber,
      latestVersion: RemoteConfigService.latestVersion,
      title: (title ?? '').trim().isNotEmpty ? title!.trim() : 'Pemeliharaan Sistem',
      reason: (reason ?? '').trim().isNotEmpty
          ? reason!.trim()
          : 'Aplikasi sedang dalam tahap pemeliharaan untuk meningkatkan performa dan keamanan layanan.',
      downloadUrl: RemoteConfigService.sanitizeUpdateUrl(downloadUrl),
      startDate: startDate,
      endDate: endDate,
      durationMinutes: durationMinutes,
      newFeatures: newFeatures ?? const [],
    );
    return AppGateScreen(gate: gate);
  }
}

/// Backward-compatible standalone MaterialApp entry when launched directly.
class MaintenanceApp extends StatelessWidget {
  final String downloadUrl;
  final String? startDate;
  final String? endDate;
  final String? reason;
  final List<String>? newFeatures;
  final String? title;
  final int? durationMinutes;

  const MaintenanceApp({
    super.key,
    required this.downloadUrl,
    this.startDate,
    this.endDate,
    this.reason,
    this.newFeatures,
    this.title,
    this.durationMinutes,
  });

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(NimexxTokens.systemOverlayStyle);
    return MaterialApp(
      title: 'Pemeliharaan Nimexx',
      debugShowCheckedModeBanner: false,
      theme: buildNimexxDarkTheme(),
      home: MaintenanceDialog(
        downloadUrl: downloadUrl,
        startDate: startDate,
        endDate: endDate,
        reason: reason,
        newFeatures: newFeatures,
        title: title,
        durationMinutes: durationMinutes,
      ),
    );
  }
}
