import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../../service/active_player_service.dart';
import '../../service/cast_relay_service.dart';
import '../../service/device_cast_bridge.dart';
import '../../theme/nimexx_theme.dart';
import 'modern_snackbar_helper.dart';

/// Opens the cross-device casting & wireless sharing modal bottom sheet
/// supporting TV/PC/Laptop LAN Web Player (with QR & remote sync), native
/// Chromecast / DLNA / AirPlay devices, and Android OS Wireless Display.
Future<void> showCastControlSheet(
  BuildContext context, {
  required CastMediaPayload media,
  bool autoDiscover = true,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: NimexxColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => _CastControlSheet(
      media: media,
      autoDiscover: autoDiscover,
    ),
  );
}

class _CastControlSheet extends StatefulWidget {
  final CastMediaPayload media;
  final bool autoDiscover;

  const _CastControlSheet({
    required this.media,
    this.autoDiscover = true,
  });

  @override
  State<_CastControlSheet> createState() => _CastControlSheetState();
}

class _CastControlSheetState extends State<_CastControlSheet> {
  final CastRelayService _cast = CastRelayService.instance;
  bool _pausePhoneOnConnect = true;
  int _lastViewerCount = 0;

  @override
  void initState() {
    super.initState();
    _lastViewerCount = _cast.state.viewerCount;
    _cast.addListener(_onCastChanged);
    unawaited(_initSheet());
  }

  Future<void> _initSheet() async {
    if (!widget.autoDiscover) return;
    if (_cast.isSupported && !_cast.state.isWebShareActive) {
      await _cast.startWebShare(widget.media);
    } else if (_cast.state.isWebShareActive) {
      await _cast.updateMediaIfActive(widget.media);
    }
    if (_cast.isSupported) {
      await _cast.startDiscovery(timeout: const Duration(seconds: 8));
    }
  }

  @override
  void dispose() {
    _cast.stopDiscovery();
    _cast.removeListener(_onCastChanged);
    super.dispose();
  }

  void _onCastChanged() {
    final currentViewers = _cast.state.viewerCount;
    if (_lastViewerCount == 0 && currentViewers > 0) {
      unawaited(_pauseLocalIfWanted());
    }
    _lastViewerCount = currentViewers;
    if (mounted) setState(() {});
  }

  Future<void> _pauseLocalIfWanted() async {
    if (!_pausePhoneOnConnect) return;
    final vc = ActivePlayerService.instance.controller;
    if (vc != null && vc.value.isInitialized && vc.value.isPlaying) {
      await vc.pause();
    }
  }

  String _formatSeconds(int sec) {
    final s = sec < 0 ? 0 : sec;
    final dur = Duration(seconds: s);
    final mm = dur.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = dur.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (dur.inHours > 0) return '${dur.inHours}:$mm:$ss';
    return '$mm:$ss';
  }

  IconData _iconForProtocol(CastTargetProtocol p) {
    switch (p) {
      case CastTargetProtocol.browserLan:
        return Icons.laptop_mac_rounded;
      case CastTargetProtocol.chromecast:
        return Icons.cast_rounded;
      case CastTargetProtocol.dlna:
        return Icons.tv_rounded;
      case CastTargetProtocol.airplay:
        return Icons.airplay_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = _cast.state;
    final maxHeight = MediaQuery.of(context).size.height * 0.88;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: NimexxColors.accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: NimexxColors.accentBright.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Icon(
                      st.isAnyCastActive
                          ? Icons.cast_connected_rounded
                          : Icons.cast_rounded,
                      color: NimexxColors.accentBright,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Sambung ke TV, PC & Device Lain',
                          style: TextStyle(
                            color: NimexxColors.textPrimary,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.media.animeTitle} • ${widget.media.episodeTitle}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: NimexxColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (st.isAnyCastActive)
                    TextButton(
                      onPressed: () => unawaited(_cast.disconnectAll()),
                      child: const Text(
                        'Putus',
                        style: TextStyle(
                          color: NimexxColors.accentBright,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              if (st.errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: NimexxColors.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: NimexxColors.accentBright.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    st.errorMessage!,
                    style: const TextStyle(
                      color: NimexxColors.textPrimary,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),

              // 1. Universal Browser Cast (Smart TV, Laptop/PC, Tablet, Other Phone)
              _buildBrowserShareCard(st),
              const SizedBox(height: 14),

              // 2. Remote Controller (visible once TV/PC browser or Cast TV connected)
              if (st.viewerCount > 0 || st.connectedNativeDevice != null) ...[
                _buildRemoteControlCard(st),
                const SizedBox(height: 14),
              ],

              // 3. Auto-discovered Chromecast / DLNA / AirPlay devices
              _buildNativeDiscoveryCard(st),
              const SizedBox(height: 12),

              // 4. System Wireless Display (Android Miracast / iOS AirPlay hint)
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)
                _buildIosAirPlayInfoCard()
              else
                _buildSystemMirrorCard(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBrowserShareCard(CastRelayState st) {
    final bool active = st.isWebShareActive && st.shareUrl != null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NimexxColors.surfaceElevated,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        border: Border.all(
          color: active
              ? NimexxColors.accentBright.withValues(alpha: 0.35)
              : Colors.white10,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.qr_code_2_rounded,
                color: NimexxColors.accentBright,
                size: 20,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Tonton di Browser TV / Laptop / PC',
                  style: TextStyle(
                    color: NimexxColors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: st.viewerCount > 0
                      ? Colors.green.withValues(alpha: 0.18)
                      : Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  st.viewerCount > 0
                      ? '${st.viewerCount} terhubung'
                      : (active ? 'Siap Disambung' : 'Nonaktif'),
                  style: TextStyle(
                    color: st.viewerCount > 0
                        ? Colors.greenAccent
                        : NimexxColors.textSecondary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Scan QR atau buka link di browser Smart TV, Laptop/PC, atau HP lain (pastikan berada di Wi-Fi atau Hotspot yang sama).',
            style: TextStyle(
              color: NimexxColors.textSecondary,
              fontSize: 11.5,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          if (active) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: QrImageView(
                    data: st.shareUrl!,
                    version: QrVersions.auto,
                    size: 112,
                    gapless: true,
                    backgroundColor: Colors.white,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: NimexxColors.canvas,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.white10),
                        ),
                        child: SelectableText(
                          st.shareUrl!,
                          style: const TextStyle(
                            color: NimexxColors.textPrimary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (st.viewerLabel != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Terbuka di: ${st.viewerLabel}',
                          style: const TextStyle(
                            color: Colors.greenAccent,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: st.shareUrl!),
                              );
                              if (mounted) {
                                ModernSnackBarHelper.showSnackBar(
                                  context,
                                  'Link berbagi layar disalin!',
                                );
                              }
                            },
                            icon: const Icon(Icons.copy_rounded, size: 14),
                            label: const Text('Salin', style: TextStyle(fontSize: 11.5)),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white24),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: Size.zero,
                            ),
                          ),
                          ElevatedButton.icon(
                            onPressed: () => SharePlus.instance.share(
                              ShareParams(
                                text:
                                    'Tonton ${widget.media.animeTitle} (${widget.media.episodeTitle}) di layar besar lewat Wi-Fi:\n${st.shareUrl!}',
                              ),
                            ),
                            icon: const Icon(Icons.share_rounded, size: 14),
                            label: const Text('Kirim Link', style: TextStyle(fontSize: 11.5)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: NimexxColors.accent,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: Size.zero,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ] else ...[
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => unawaited(_cast.startWebShare(widget.media)),
                icon: const Icon(Icons.wifi_tethering_rounded, size: 18),
                label: const Text('Aktifkan Link & QR Wi-Fi'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: NimexxColors.accent,
                  foregroundColor: Colors.white,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRemoteControlCard(CastRelayState st) {
    final pos = st.remotePositionSec;
    final dur = st.remoteDurationSec > pos ? st.remoteDurationSec : (pos > 0 ? pos : 1);
    final label = st.connectedNativeDevice != null
        ? 'Remote TV: ${st.connectedNativeDevice!.name}'
        : 'Remote Browser (${st.viewerLabel ?? '${st.viewerCount} device'})';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NimexxColors.surfaceElevated,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        border: Border.all(
          color: NimexxColors.accentBright.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.settings_remote_rounded,
                color: NimexxColors.accentBright,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: NimexxColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${_formatSeconds(pos)} / ${_formatSeconds(st.remoteDurationSec)}',
                style: const TextStyle(
                  color: NimexxColors.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          Slider(
            value: pos.toDouble().clamp(0, dur.toDouble()),
            min: 0,
            max: dur.toDouble(),
            activeColor: NimexxColors.accentBright,
            inactiveColor: Colors.white12,
            onChanged: (val) => unawaited(_cast.remoteSeekTo(val.round())),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Mundur 10 detik',
                onPressed: () => unawaited(_cast.remoteSeekTo(pos - 10)),
                icon: const Icon(Icons.replay_10_rounded, color: Colors.white),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: () {
                  if (st.isPlayingRemote) {
                    unawaited(_cast.remotePause());
                  } else {
                    unawaited(_cast.remotePlay());
                  }
                },
                icon: Icon(
                  st.isPlayingRemote
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
                label: Text(st.isPlayingRemote ? 'Jeda' : 'Putar'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: NimexxColors.accent,
                  foregroundColor: Colors.white,
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Maju 10 detik',
                onPressed: () => unawaited(_cast.remoteSeekTo(pos + 10)),
                icon: const Icon(Icons.forward_10_rounded, color: Colors.white),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNativeDiscoveryCard(CastRelayState st) {
    return Material(
      color: NimexxColors.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        side: const BorderSide(color: Colors.white10),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          Row(
            children: [
              const Icon(Icons.tv_rounded, color: Colors.white70, size: 19),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Perangkat TV Wi-Fi (Chromecast / DLNA)',
                  style: TextStyle(
                    color: NimexxColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: st.isDiscovering
                    ? _cast.stopDiscovery
                    : () => unawaited(_cast.startDiscovery()),
                icon: Icon(
                  st.isDiscovering ? Icons.stop_rounded : Icons.refresh_rounded,
                  size: 16,
                ),
                label: Text(
                  st.isDiscovering ? 'Berhenti' : 'Scan Ulang',
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            ],
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            dense: true,
            activeTrackColor: NimexxColors.accent,
            value: _pausePhoneOnConnect,
            onChanged: (v) => setState(() => _pausePhoneOnConnect = v),
            title: const Text(
              'Otomatis jeda video di HP saat tersambung ke TV',
              style: TextStyle(color: NimexxColors.textSecondary, fontSize: 11.5),
            ),
          ),
          if (st.isDiscovering && st.discoveredDevices.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: NimexxColors.accentBright,
                    ),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Mencari Google TV, Chromecast, atau Smart TV di Wi-Fi...',
                      style: TextStyle(
                        color: NimexxColors.textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (st.discoveredDevices.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Text(
                'Belum ada perangkat Cast/DLNA terdeteksi. Pastikan TV & HP ada di Wi-Fi yang sama, atau pakai fitur QR & Link Browser di atas (berfungsi di hampir semua TV & PC).',
                style: TextStyle(
                  color: NimexxColors.textSecondary,
                  fontSize: 11.5,
                  height: 1.35,
                ),
              ),
            )
          else
            Column(
              children: st.discoveredDevices.map((dev) {
                final bool isConnected =
                    st.connectedNativeDevice?.id == dev.id;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(
                    _iconForProtocol(dev.protocol),
                    color: isConnected
                        ? NimexxColors.accentBright
                        : Colors.white70,
                  ),
                  title: Text(
                    dev.name,
                    style: const TextStyle(
                      color: NimexxColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    '${dev.protocolLabel} • ${dev.host}',
                    style: const TextStyle(
                      color: NimexxColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                  trailing: isConnected
                      ? const Chip(
                          label: Text(
                            'Terhubung',
                            style: TextStyle(fontSize: 10.5),
                          ),
                          visualDensity: VisualDensity.compact,
                        )
                      : ElevatedButton(
                          onPressed: st.isConnecting
                              ? null
                              : () async {
                                  await _pauseLocalIfWanted();
                                  await _cast.connectNativeDevice(
                                    dev,
                                    widget.media,
                                  );
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: NimexxColors.accent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: Text(
                            st.isConnecting ? '...' : 'Putar',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIosAirPlayInfoCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: NimexxColors.surfaceElevated.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        border: Border.all(color: Colors.white10),
      ),
      child: const Row(
        children: [
          Icon(Icons.airplay_rounded, color: Colors.white70, size: 20),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AirPlay & Transmisi Layar iOS',
                  style: TextStyle(
                    color: NimexxColors.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Gunakan Browser Cast di atas atau Control Center iOS → Screen Mirroring untuk Apple TV / AirPlay.',
                  style: TextStyle(
                    color: NimexxColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSystemMirrorCard() {
    return InkWell(
      onTap: () => unawaited(DeviceCastBridge.instance.openSystemCastSettings()),
      borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: NimexxColors.surfaceElevated.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
          border: Border.all(color: Colors.white10),
        ),
        child: const Row(
          children: [
            Icon(Icons.screen_share_rounded, color: Colors.white70, size: 20),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Mirror Layar OS Android (Miracast / Smart View)',
                    style: TextStyle(
                      color: NimexxColors.textPrimary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Buka menu transmisi layar bawaan HP untuk TV non-browser.',
                    style: TextStyle(
                      color: NimexxColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: Colors.white54),
          ],
        ),
      ),
    );
  }
}
