import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../pages/episode_page.dart';
import '../../service/watch_party_service.dart';
import '../../service/watch_party_voice_service.dart';
import '../../theme/nimexx_theme.dart';

/// Opens a Watch Party (Nonton Bareng) modal sheet for creating, joining,
/// and chatting inside a synchronized playback room.
Future<void> showWatchPartySheet(
  BuildContext context, {
  required String animeTitle,
  required String animeEndpoint,
  required String episodeId,
  required String episodeTitle,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: NimexxColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: _WatchPartySheet(
        animeTitle: animeTitle,
        animeEndpoint: animeEndpoint,
        episodeId: episodeId,
        episodeTitle: episodeTitle,
      ),
    ),
  );
}

class _WatchPartySheet extends StatefulWidget {
  final String animeTitle;
  final String animeEndpoint;
  final String episodeId;
  final String episodeTitle;

  const _WatchPartySheet({
    required this.animeTitle,
    required this.animeEndpoint,
    required this.episodeId,
    required this.episodeTitle,
  });

  @override
  State<_WatchPartySheet> createState() => _WatchPartySheetState();
}

class _WatchPartySheetState extends State<_WatchPartySheet> {
  final TextEditingController _chatController = TextEditingController();
  bool _busy = false;
  String? _statusMsg;

  @override
  void dispose() {
    _chatController.dispose();
    super.dispose();
  }

  Future<void> _createRoom() async {
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    final code = await WatchPartyService.instance.createRoom(
      animeTitle: widget.animeTitle,
      animeEndpoint: widget.animeEndpoint,
      episodeId: widget.episodeId,
      episodeTitle: widget.episodeTitle,
    );
    if (mounted) {
      setState(() {
        _busy = false;
        _statusMsg = code == null
            ? 'Login terlebih dahulu untuk membuat room Nonton Bareng.'
            : 'Room $code dibuat! Undang teman dari Obrolan atau bagikan kode.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListenableBuilder(
        listenable: WatchPartyService.instance,
        builder: (context, _) {
          final room = WatchPartyService.instance.room;
          final messages = WatchPartyService.instance.messages;

          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.groups_rounded,
                        color: NimexxColors.accentBright),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Nonton Bareng (Watch Party)',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (room != null)
                      TextButton.icon(
                        onPressed: () => WatchPartyService.instance.leaveRoom(),
                        icon: const Icon(Icons.logout_rounded,
                            size: 16, color: Colors.redAccent),
                        label: const Text(
                          'Keluar',
                          style: TextStyle(color: Colors.redAccent, fontSize: 12),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_statusMsg != null) ...[
                  Text(
                    _statusMsg!,
                    style: const TextStyle(
                      color: NimexxColors.accentBright,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (room == null) ...[
                  Text(
                    'Mulai room untuk menonton ${widget.animeTitle} (${widget.episodeTitle}) secara bersamaan dan kirim undangannya lewat obrolan.',
                    style: TextStyle(color: Colors.grey[400], fontSize: 12.5),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _busy ? null : _createRoom,
                      icon: const Icon(Icons.add_circle_outline_rounded),
                      label: const Text('Mulai Room Nobar Sekarang'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: NimexxColors.accentBright,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        Navigator.pushNamed(context, '/watch_party');
                      },
                      icon: const Icon(Icons.live_tv_rounded, size: 18),
                      label: const Text('Lihat Room Aktif / Gabung Pakai Kode'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                    ),
                  ),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: NimexxColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: NimexxColors.accentBright.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Kode Room: ${room.roomId}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                '${room.participants.length} penonton • Host: ${room.hostName}',
                                style: TextStyle(
                                  color: Colors.grey[400],
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Salin Kode',
                          icon: const Icon(Icons.copy_rounded,
                              color: Colors.white70, size: 18),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: room.roomId));
                            setState(() => _statusMsg = 'Kode ${room.roomId} disalin!');
                          },
                        ),
                        IconButton(
                          tooltip: 'Undang via Obrolan Teman',
                          icon: const Icon(Icons.send_to_mobile_rounded,
                              color: Colors.white70, size: 18),
                          onPressed: () {
                            Navigator.pop(context);
                            Navigator.pushNamed(context, '/chat_history');
                          },
                        ),
                        IconButton(
                          tooltip: 'Bagikan Undangan',
                          icon: const Icon(Icons.share_rounded,
                              color: NimexxColors.accentBright, size: 18),
                          onPressed: () {
                            SharePlus.instance.share(
                              ShareParams(
                                text:
                                    'Yuk nonton bareng ${room.animeTitle} (${room.episodeTitle}) di Nimexx!\nLink: nimexx://party/${room.roomId}\nKode Room: ${room.roomId}',
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  if (room.episodeId.isNotEmpty &&
                      room.episodeId != widget.episodeId) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EpisodePage(
                                endpoint: room.episodeId,
                                episodeTitle: room.episodeTitle,
                                animeTitle: room.animeTitle,
                                thumbUrl: '',
                                animeEndpoint: room.animeEndpoint,
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.play_arrow_rounded,
                            color: NimexxColors.accentBright),
                        label: Text(
                          'Buka Episode Room (${room.episodeTitle})',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  ListenableBuilder(
                    listenable: WatchPartyVoiceService.instance,
                    builder: (_, __) {
                      final voice = WatchPartyVoiceService.instance;
                      final accentColor = !voice.isVoiceJoined
                          ? NimexxColors.accentBright
                          : voice.hasFailedPeer
                              ? Colors.redAccent
                              : (voice.isConnectingPeers || voice.isMicMuted)
                                  ? Colors.amber
                                  : Colors.greenAccent;
                      final bgColor = !voice.isVoiceJoined
                          ? NimexxColors.surfaceElevated
                          : voice.hasFailedPeer
                              ? const Color(0xFF2A1517)
                              : voice.isConnectingPeers
                                  ? const Color(0xFF282012)
                                  : const Color(0xFF13261F);
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: bgColor,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: voice.isVoiceJoined
                                ? accentColor.withValues(alpha: 0.45)
                                : Colors.white.withValues(alpha: 0.1),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  voice.isVoiceJoined
                                      ? (voice.hasFailedPeer
                                          ? Icons.error_outline_rounded
                                          : voice.isMicMuted
                                              ? Icons.mic_off_rounded
                                              : Icons.mic_rounded)
                                      : Icons.headset_mic_rounded,
                                  size: 18,
                                  color: accentColor,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    voice.statusLabel(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (!voice.isVoiceJoined)
                                  ElevatedButton.icon(
                                    onPressed: voice.isJoining
                                        ? null
                                        : () => voice.joinVoice(roomId: room.roomId),
                                    icon: const Icon(Icons.call_rounded, size: 14),
                                    label: Text(
                                      voice.isJoining ? 'Menyambung...' : 'Gabung Voice',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: NimexxColors.accentBright,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                  )
                                else ...[
                                  IconButton(
                                    tooltip: voice.isMicMuted
                                        ? 'Nyalakan Mic'
                                        : 'Matikan Mic',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => voice.toggleMicMute(),
                                    icon: Icon(
                                      voice.isMicMuted
                                          ? Icons.mic_off_rounded
                                          : Icons.mic_rounded,
                                      size: 19,
                                      color: voice.isMicMuted
                                          ? Colors.amber
                                          : Colors.greenAccent,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Keluar Open Voice',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => voice.leaveVoice(),
                                    icon: const Icon(
                                      Icons.call_end_rounded,
                                      size: 19,
                                      color: Colors.redAccent,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            if (voice.lastError != null &&
                                voice.lastError!.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                voice.lastError!,
                                style: const TextStyle(
                                  color: Colors.redAccent,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 170,
                    child: messages.isEmpty
                        ? Center(
                            child: Text(
                              'Belum ada chat di room ini. Mulai menyapa!',
                              style: TextStyle(color: Colors.grey[500], fontSize: 12),
                            ),
                          )
                        : ListView.builder(
                            itemCount: messages.length,
                            itemBuilder: (_, idx) {
                              final msg = messages[idx];
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 3),
                                child: RichText(
                                  text: TextSpan(
                                    children: [
                                      TextSpan(
                                        text: '${msg.senderName}: ',
                                        style: const TextStyle(
                                          color: NimexxColors.accentBright,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                      TextSpan(
                                        text: msg.text,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _chatController,
                          style: const TextStyle(color: Colors.white, fontSize: 13),
                          decoration: InputDecoration(
                            hintText: 'Kirim pesan live chat...',
                            hintStyle:
                                TextStyle(color: Colors.grey[500], fontSize: 12),
                            filled: true,
                            fillColor: NimexxColors.surfaceElevated,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide.none,
                            ),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.send_rounded,
                            color: NimexxColors.accentBright),
                        onPressed: () {
                          final txt = _chatController.text;
                          _chatController.clear();
                          WatchPartyService.instance.sendMessage(txt);
                        },
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
