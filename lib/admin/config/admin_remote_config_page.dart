import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../service/remote_config_service.dart';
import '../../theme/nimexx_theme.dart';
import '../../widgets/common/nimexx_components.dart';
import '../../widgets/maintenance_dialog.dart';
import '../../widgets/sidebar_admin.dart';

/// Live operational Remote Control inside Admin Studio.
/// Persists overrides to Firestore (`app_config/global`), propagating immediately
/// to all clients without touching Firebase Console.
class AdminRemoteConfigPage extends StatefulWidget {
  final http.Client? testHttpClient;

  const AdminRemoteConfigPage({super.key, this.testHttpClient});

  @override
  State<AdminRemoteConfigPage> createState() => _AdminRemoteConfigPageState();
}

class _AdminRemoteConfigPageState extends State<AdminRemoteConfigPage> {
  final _formKey = GlobalKey<FormState>();

  late bool _maintenance;
  late bool _forceUpdate;
  late bool _announcementEnabled;
  late String _awardEventMode;

  late TextEditingController _apiUrlCtrl;
  late TextEditingController _maintTitleCtrl;
  late TextEditingController _maintReasonCtrl;
  late TextEditingController _maintStartCtrl;
  late TextEditingController _maintEndCtrl;
  late TextEditingController _maintDurationCtrl;

  late TextEditingController _minVerCtrl;
  late TextEditingController _minBuildCtrl;
  late TextEditingController _latestVerCtrl;
  late TextEditingController _updateTitleCtrl;
  late TextEditingController _updateMsgCtrl;
  late TextEditingController _updateLinkCtrl;
  late TextEditingController _newFeaturesCtrl;

  late TextEditingController _awardYearCtrl;
  late TextEditingController _shareAwardUrlCtrl;
  late TextEditingController _announceTitleCtrl;
  late TextEditingController _announceMsgCtrl;

  bool _saving = false;
  bool _testingApi = false;
  String? _apiCheckStatus;
  bool? _apiCheckOk;
  String _lastUpdatedMeta = '';

  @override
  void initState() {
    super.initState();
    _initControllersFromSnapshot(RemoteConfigService.currentEffectiveSnapshot);
    _syncSnapshot();
  }

  void _initControllersFromSnapshot(Map<String, dynamic> snap) {
    _maintenance = snap['maintenance'] == true;
    _forceUpdate = snap['force_update'] == true;
    _announcementEnabled = snap['announcement_enabled'] == true;
    final rawMode = (snap['award_event_mode'] ?? 'auto').toString().trim();
    _awardEventMode =
        (rawMode == 'on' || rawMode == 'off') ? rawMode : 'auto';

    _apiUrlCtrl = TextEditingController(
      text: (snap['ylnime_api_base_url'] ?? '').toString(),
    );
    _maintTitleCtrl = TextEditingController(
      text: (snap['maintenance_title'] ?? '').toString(),
    );
    _maintReasonCtrl = TextEditingController(
      text: (snap['maintenance_reason'] ?? '').toString(),
    );
    _maintStartCtrl = TextEditingController(
      text: (snap['maintenance_start_date'] ?? '').toString(),
    );
    _maintEndCtrl = TextEditingController(
      text: (snap['maintenance_end_date'] ?? '').toString(),
    );
    _maintDurationCtrl = TextEditingController(
      text: ((snap['maintenance_duration_minutes'] ?? 0) as int) > 0
          ? snap['maintenance_duration_minutes'].toString()
          : '',
    );

    _minVerCtrl = TextEditingController(
      text: (snap['min_version'] ?? '1.0.0').toString(),
    );
    _minBuildCtrl = TextEditingController(
      text: (snap['min_build_number'] ?? 1).toString(),
    );
    _latestVerCtrl = TextEditingController(
      text: (snap['latest_version'] ?? '1.0.0').toString(),
    );
    _updateTitleCtrl = TextEditingController(
      text: (snap['update_title'] ?? '').toString(),
    );
    _updateMsgCtrl = TextEditingController(
      text: (snap['update_message'] ?? '').toString(),
    );
    _updateLinkCtrl = TextEditingController(
      text: (snap['update_link'] ?? '').toString(),
    );
    final features = snap['new_features'] is List
        ? (snap['new_features'] as List).join('\n')
        : '';
    _newFeaturesCtrl = TextEditingController(text: features);

    final awardYear = (snap['award_event_year'] as num?)?.toInt() ?? 0;
    _awardYearCtrl = TextEditingController(
      text: awardYear > 0 ? '$awardYear' : '',
    );
    _shareAwardUrlCtrl = TextEditingController(
      text: (snap['share_award_url'] ?? '').toString(),
    );
    _announceTitleCtrl = TextEditingController(
      text: (snap['announcement_title'] ?? '').toString(),
    );
    _announceMsgCtrl = TextEditingController(
      text: (snap['announcement_message'] ?? '').toString(),
    );

    final by = (snap['updatedBy'] ?? '').toString();
    final at = (snap['updatedAt'] ?? '').toString();
    _lastUpdatedMeta =
        by.isNotEmpty ? 'Diubah oleh $by ${at.isNotEmpty ? "($at)" : ""}' : '';
  }

  void _applySnapshotToFields(Map<String, dynamic> snap) {
    setState(() {
      _maintenance = snap['maintenance'] == true;
      _forceUpdate = snap['force_update'] == true;
      _announcementEnabled = snap['announcement_enabled'] == true;
      final rawMode = (snap['award_event_mode'] ?? 'auto').toString().trim();
      _awardEventMode =
          (rawMode == 'on' || rawMode == 'off') ? rawMode : 'auto';

      _apiUrlCtrl.text = (snap['ylnime_api_base_url'] ?? '').toString();
      _maintTitleCtrl.text = (snap['maintenance_title'] ?? '').toString();
      _maintReasonCtrl.text = (snap['maintenance_reason'] ?? '').toString();
      _maintStartCtrl.text = (snap['maintenance_start_date'] ?? '').toString();
      _maintEndCtrl.text = (snap['maintenance_end_date'] ?? '').toString();
      final dur = (snap['maintenance_duration_minutes'] as num?)?.toInt() ?? 0;
      _maintDurationCtrl.text = dur > 0 ? '$dur' : '';

      _minVerCtrl.text = (snap['min_version'] ?? '1.0.0').toString();
      _minBuildCtrl.text = (snap['min_build_number'] ?? 1).toString();
      _latestVerCtrl.text = (snap['latest_version'] ?? '1.0.0').toString();
      _updateTitleCtrl.text = (snap['update_title'] ?? '').toString();
      _updateMsgCtrl.text = (snap['update_message'] ?? '').toString();
      _updateLinkCtrl.text = (snap['update_link'] ?? '').toString();
      _newFeaturesCtrl.text = snap['new_features'] is List
          ? (snap['new_features'] as List).join('\n')
          : '';

      final awardYear = (snap['award_event_year'] as num?)?.toInt() ?? 0;
      _awardYearCtrl.text = awardYear > 0 ? '$awardYear' : '';
      _shareAwardUrlCtrl.text = (snap['share_award_url'] ?? '').toString();
      _announceTitleCtrl.text = (snap['announcement_title'] ?? '').toString();
      _announceMsgCtrl.text = (snap['announcement_message'] ?? '').toString();

      final by = (snap['updatedBy'] ?? '').toString();
      final at = (snap['updatedAt'] ?? '').toString();
      _lastUpdatedMeta = by.isNotEmpty
          ? 'Diubah oleh $by ${at.isNotEmpty ? "($at)" : ""}'
          : '';
    });
  }

  Future<void> _syncSnapshot() async {
    await RemoteConfigService.refreshInBackground();
    if (!mounted) return;
    _applySnapshotToFields(RemoteConfigService.currentEffectiveSnapshot);
  }

  @override
  void dispose() {
    _apiUrlCtrl.dispose();
    _maintTitleCtrl.dispose();
    _maintReasonCtrl.dispose();
    _maintStartCtrl.dispose();
    _maintEndCtrl.dispose();
    _maintDurationCtrl.dispose();
    _minVerCtrl.dispose();
    _minBuildCtrl.dispose();
    _latestVerCtrl.dispose();
    _updateTitleCtrl.dispose();
    _updateMsgCtrl.dispose();
    _updateLinkCtrl.dispose();
    _newFeaturesCtrl.dispose();
    _awardYearCtrl.dispose();
    _shareAwardUrlCtrl.dispose();
    _announceTitleCtrl.dispose();
    _announceMsgCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> _collectPayload() {
    return {
      'ylnime_api_base_url': _apiUrlCtrl.text.trim(),
      'maintenance': _maintenance,
      'maintenance_title': _maintTitleCtrl.text.trim(),
      'maintenance_reason': _maintReasonCtrl.text.trim(),
      'maintenance_start_date': _maintStartCtrl.text.trim(),
      'maintenance_end_date': _maintEndCtrl.text.trim(),
      'maintenance_duration_minutes':
          int.tryParse(_maintDurationCtrl.text.trim()) ?? 0,
      'force_update': _forceUpdate,
      'min_version': _minVerCtrl.text.trim(),
      'min_build_number': int.tryParse(_minBuildCtrl.text.trim()) ?? 1,
      'latest_version': _latestVerCtrl.text.trim(),
      'update_title': _updateTitleCtrl.text.trim(),
      'update_message': _updateMsgCtrl.text.trim(),
      'update_link': _updateLinkCtrl.text.trim(),
      'new_features': _newFeaturesCtrl.text
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      'award_event_mode': _awardEventMode,
      'award_event_year': int.tryParse(_awardYearCtrl.text.trim()) ?? 0,
      'share_award_url': _shareAwardUrlCtrl.text.trim(),
      'announcement_enabled': _announcementEnabled,
      'announcement_title': _announceTitleCtrl.text.trim(),
      'announcement_message': _announceMsgCtrl.text.trim(),
    };
  }

  Future<void> _saveConfig() async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? true)) return;

    setState(() => _saving = true);
    try {
      await RemoteConfigService.saveAdminConfig(_collectPayload());
      if (!mounted) return;
      _applySnapshotToFields(RemoteConfigService.currentEffectiveSnapshot);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Konfigurasi berhasil disimpan & langsung aktif ke seluruh pengguna.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menyimpan konfigurasi: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _resetDefaults() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NimexxColors.surface,
        title: Text('Reset Konfigurasi Live?', style: NimexxTypography.title()),
        content: Text(
          'Semua override dari Admin Panel akan dihapus dan kembali memakai default Firebase Remote Config.',
          style: NimexxTypography.body(color: NimexxColors.textSecondary),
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
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _saving = true);
    try {
      await RemoteConfigService.resetAdminConfig();
      if (!mounted) return;
      _applySnapshotToFields(RemoteConfigService.currentEffectiveSnapshot);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Konfigurasi kembali ke default.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mereset konfigurasi: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _testApiConnection() async {
    if (_testingApi) return;
    final raw = _apiUrlCtrl.text.trim().replaceAll(RegExp(r'/+$'), '');
    if (raw.isEmpty) return;

    setState(() {
      _testingApi = true;
      _apiCheckStatus = 'Menguji endpoint...';
      _apiCheckOk = null;
    });

    final testUri = Uri.parse(
      raw.endsWith('/api/v1') ? '$raw/ongoing' : '$raw/api/v1/ongoing',
    );
    final client = widget.testHttpClient ?? http.Client();
    final sw = Stopwatch()..start();
    try {
      final res = await client.get(testUri).timeout(const Duration(seconds: 6));
      sw.stop();
      if (!mounted) return;
      final ok = res.statusCode >= 200 && res.statusCode < 300;
      setState(() {
        _apiCheckOk = ok;
        _apiCheckStatus =
            'HTTP ${res.statusCode} • ${sw.elapsedMilliseconds} ms';
      });
    } catch (e) {
      sw.stop();
      if (!mounted) return;
      setState(() {
        _apiCheckOk = false;
        _apiCheckStatus = 'Gagal terhubung: $e';
      });
    } finally {
      if (widget.testHttpClient == null) client.close();
      if (mounted) setState(() => _testingApi = false);
    }
  }

  void _previewGateScreen() {
    final previewGate = RemoteConfigService.evaluateGateState(
      maintenance: _maintenance,
      currentVersion: RemoteConfigService.installedVersion,
      currentBuildNumber: RemoteConfigService.installedBuildNumber,
      minVersion: _minVerCtrl.text.trim(),
      minBuildNumber: int.tryParse(_minBuildCtrl.text.trim()) ?? 1,
      latestVersion: _latestVerCtrl.text.trim(),
      forceUpdateFlag: _forceUpdate,
      updateLink: _updateLinkCtrl.text.trim(),
      maintenanceTitle: _maintTitleCtrl.text.trim(),
      maintenanceReason: _maintReasonCtrl.text.trim(),
      maintenanceStartDate: _maintStartCtrl.text.trim(),
      maintenanceEndDate: _maintEndCtrl.text.trim(),
      maintenanceDurationMinutes:
          int.tryParse(_maintDurationCtrl.text.trim()) ?? 0,
      updateTitle: _updateTitleCtrl.text.trim(),
      updateMessage: _updateMsgCtrl.text.trim(),
      newFeatures: _newFeaturesCtrl.text
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(),
    );

    if (!previewGate.isBlocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Aktifkan Maintenance atau naikkan Min Version / Force Update untuk melihat pratinjau layar blokir.',
          ),
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Stack(
          children: [
            AppGateScreen(
              gate: previewGate,
              onCheckStatus: () async {},
            ),
            Positioned(
              top: 40,
              right: 16,
              child: SafeArea(
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: const Text('Tutup Pratinjau'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: NimexxColors.surfaceElevated,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AdminScaffold(
      currentRoute: '/admin/config',
      title: 'Kontrol App & Live Config',
      subtitle: 'Ubah Maintenance, Versi, API, Award, & Pengumuman real-time',
      actions: [
        IconButton(
          tooltip: 'Sinkronkan ulang',
          onPressed: _syncSnapshot,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      bottomBar: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: const BoxDecoration(
          color: NimexxColors.surface,
          border: Border(top: BorderSide(color: NimexxColors.borderSubtle)),
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              OutlinedButton.icon(
                onPressed: _saving ? null : _resetDefaults,
                icon: const Icon(Icons.restore_rounded, size: 18),
                label: const Text('Reset'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: NimexxColors.textSecondary,
                  side: const BorderSide(color: NimexxColors.borderMedium),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _saveConfig,
                  icon: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.cloud_done_rounded, size: 18),
                  label: Text(
                    _saving
                        ? 'Menyimpan...'
                        : 'Simpan & Terapkan Live',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: NimexxColors.accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            _buildSyncBanner(),
            const SizedBox(height: 16),
            _buildMaintenanceSection(),
            const SizedBox(height: 16),
            _buildVersionSection(),
            const SizedBox(height: 16),
            _buildApiServerSection(),
            const SizedBox(height: 16),
            _buildAwardAndAnnouncementSection(),
          ],
        ),
      ),
    );
  }

  Widget _buildSyncBanner() {
    final isLive = RemoteConfigService.hasLiveOverrides;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NimexxColors.surface,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        border: Border.all(
          color: isLive
              ? NimexxColors.success.withValues(alpha: 0.4)
              : NimexxColors.borderSubtle,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isLive ? Icons.sync_rounded : Icons.settings_suggest_outlined,
            color: isLive ? NimexxColors.success : NimexxColors.info,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isLive
                      ? 'Sumber Aktif: Live Control Admin (Firestore)'
                      : 'Sumber Aktif: Default & Firebase Remote Config',
                  style: NimexxTypography.subtitle().copyWith(fontSize: 13.5),
                ),
                const SizedBox(height: 2),
                Text(
                  _lastUpdatedMeta.isNotEmpty
                      ? _lastUpdatedMeta
                      : 'Perubahan yang disimpan di sini langsung dikirim ke semua pengguna tanpa membuka Firebase Console.',
                  style: NimexxTypography.caption(
                    color: NimexxColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMaintenanceSection() {
    return _SectionCard(
      title: 'Mode Maintenance',
      subtitle: 'Kunci sementara akses aplikasi user saat server diperbaiki',
      icon: Icons.construction_rounded,
      trailing: Switch(
        value: _maintenance,
        activeThumbColor: NimexxColors.warning,
        onChanged: (v) => setState(() => _maintenance = v),
      ),
      children: [
        if (_maintenance)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: NimexxColors.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: NimexxColors.warning.withValues(alpha: 0.35),
              ),
            ),
            child: Text(
              'Saat aktif, seluruh pengguna non-admin otomatis diarahkan ke layar Maintenance. Akun Admin tetap bisa mengakses panel.',
              style: NimexxTypography.caption(color: NimexxColors.warning),
            ),
          ),
        _inputField(
          controller: _maintTitleCtrl,
          label: 'Judul Maintenance',
          hint: 'Pemeliharaan Sistem',
        ),
        const SizedBox(height: 10),
        _inputField(
          controller: _maintReasonCtrl,
          label: 'Alasan / Pesan ke User',
          hint: 'Server sedang ditingkatkan agar streaming lebih lancar.',
          maxLines: 2,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _inputField(
                controller: _maintStartCtrl,
                label: 'Mulai (ISO / Opsional)',
                hint: '2026-12-03T23:00',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _inputField(
                controller: _maintDurationCtrl,
                label: 'Estimasi (Menit)',
                hint: '60',
                keyboardType: TextInputType.number,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _inputField(
          controller: _maintEndCtrl,
          label: 'Perkiraan Selesai (Opsional)',
          hint: '2026-12-04T00:00',
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _previewGateScreen,
            icon: const Icon(Icons.visibility_outlined, size: 17),
            label: const Text('Pratinjau Gate Screen'),
          ),
        ),
      ],
    );
  }

  Widget _buildVersionSection() {
    return _SectionCard(
      title: 'Versi & Pembaruan Wajib',
      subtitle:
          'Terpasang saat ini: v${RemoteConfigService.installedVersion}+${RemoteConfigService.installedBuildNumber}',
      icon: Icons.system_update_rounded,
      trailing: Switch(
        value: _forceUpdate,
        activeThumbColor: NimexxColors.accentBright,
        onChanged: (v) => setState(() => _forceUpdate = v),
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: _inputField(
                controller: _minVerCtrl,
                label: 'Min Version',
                hint: '1.0.0',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _inputField(
                controller: _minBuildCtrl,
                label: 'Min Build',
                hint: '1',
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _inputField(
                controller: _latestVerCtrl,
                label: 'Latest Version',
                hint: '1.0.0',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _inputField(
          controller: _updateTitleCtrl,
          label: 'Judul Update',
          hint: 'Pembaruan Wajib Tersedia',
        ),
        const SizedBox(height: 10),
        _inputField(
          controller: _updateMsgCtrl,
          label: 'Pesan Update',
          hint: 'Perbarui Nimexx ke versi terbaru untuk menikmati perbaikan.',
          maxLines: 2,
        ),
        const SizedBox(height: 10),
        _inputField(
          controller: _updateLinkCtrl,
          label: 'Link Download APK / Play Store (https://)',
          hint: RemoteConfigService.defaultUpdateLink,
        ),
        const SizedBox(height: 10),
        _inputField(
          controller: _newFeaturesCtrl,
          label: 'Daftar Fitur Baru (1 fitur per baris)',
          hint: 'Perbaikan player HD\nAnimasi Nimexx Award',
          maxLines: 3,
        ),
      ],
    );
  }

  Widget _buildApiServerSection() {
    return _SectionCard(
      title: 'Endpoint API Anime',
      subtitle: 'Ganti URL server scraper tanpa update aplikasi di HP user',
      icon: Icons.dns_rounded,
      children: [
        _inputField(
          controller: _apiUrlCtrl,
          label: 'Base URL API (/api/v1)',
          hint: 'https://ylnime-api.vercel.app/api/v1',
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: _testingApi ? null : _testApiConnection,
              icon: _testingApi
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.network_check_rounded, size: 17),
              label: const Text('Tes Koneksi API'),
            ),
            const SizedBox(width: 10),
            if (_apiCheckStatus != null)
              Expanded(
                child: Text(
                  _apiCheckStatus!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NimexxTypography.caption(
                    color: _apiCheckOk == true
                        ? NimexxColors.success
                        : (_apiCheckOk == false
                            ? NimexxColors.danger
                            : NimexxColors.textSecondary),
                  ).copyWith(fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildAwardAndAnnouncementSection() {
    return _SectionCard(
      title: 'Nimexx Award & Pengumuman',
      subtitle: 'Atur jadwal Award Beranda, link share, dan banner info',
      icon: Icons.campaign_rounded,
      children: [
        Text(
          'Mode Event Award di Beranda',
          style: NimexxTypography.caption(color: NimexxColors.textSecondary),
        ),
        const SizedBox(height: 8),
        NimexxSegmentedPills(
          labels: const ['Otomatis (Des)', 'Aktif Terus', 'Nonaktif'],
          selectedIndex:
              _awardEventMode == 'on' ? 1 : (_awardEventMode == 'off' ? 2 : 0),
          onChanged: (idx) {
            setState(() {
              _awardEventMode = idx == 1 ? 'on' : (idx == 2 ? 'off' : 'auto');
            });
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: _inputField(
                controller: _awardYearCtrl,
                label: 'Tahun Award (0 = Auto)',
                hint: '2026',
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 4,
              child: _inputField(
                controller: _shareAwardUrlCtrl,
                label: 'Link Share Award / APK',
                hint: RemoteConfigService.defaultShareAwardUrl,
              ),
            ),
          ],
        ),
        const Divider(height: 24, color: NimexxColors.borderSubtle),
        Row(
          children: [
            Expanded(
              child: Text(
                'Pengumuman Global di Beranda User',
                style: NimexxTypography.subtitle().copyWith(fontSize: 14),
              ),
            ),
            Switch(
              value: _announcementEnabled,
              activeThumbColor: NimexxColors.accentBright,
              onChanged: (v) => setState(() => _announcementEnabled = v),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _inputField(
          controller: _announceTitleCtrl,
          label: 'Judul Pengumuman',
          hint: 'Info Rilis & Pembaruan Server',
        ),
        const SizedBox(height: 10),
        _inputField(
          controller: _announceMsgCtrl,
          label: 'Isi Pengumuman',
          hint: 'Tulis info singkat yang tampil di halaman Beranda pengguna.',
          maxLines: 2,
        ),
      ],
    );
  }

  Widget _inputField({
    required TextEditingController controller,
    required String label,
    String? hint,
    int maxLines = 1,
    TextInputType? keyboardType,
  }) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      style: const TextStyle(color: NimexxColors.textPrimary, fontSize: 13.5),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: const TextStyle(
          color: NimexxColors.textSecondary,
          fontSize: 12.5,
        ),
        hintStyle: const TextStyle(
          color: NimexxColors.textMuted,
          fontSize: 12.5,
        ),
        filled: true,
        fillColor: NimexxColors.surfaceElevated,
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
          borderSide: const BorderSide(color: NimexxColors.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
          borderSide: const BorderSide(color: NimexxColors.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
          borderSide: const BorderSide(color: NimexxColors.accentBright),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Widget? trailing;
  final List<Widget> children;

  const _SectionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    this.trailing,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NimexxColors.surface,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
        border: Border.all(color: NimexxColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: NimexxColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 18, color: NimexxColors.accentBright),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: NimexxTypography.subtitle()),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: NimexxTypography.caption(
                        color: NimexxColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}
