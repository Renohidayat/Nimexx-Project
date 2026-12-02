import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../pages/episode_page.dart';
import '../../service/watch_party_service.dart';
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
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _chatController = TextEditingController();
  bool _busy = false;
  String? _statusMsg;

  @override
  void dispose() {
    _codeController.dispose();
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
            : 'Room $code dibuat! Bagikan kode ke teman.';
      });
    }
  }

  Future<void> _joinRoom() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) return;
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    final state = await WatchPartyService.instance.joinRoom(code);
    if (mounted) {
      setState(() {
        _busy = false;
        _statusMsg = state == null
            ? 'Room tidak ditemukan atau kamu belum login.'
            : 'Tersambung ke room ${state.roomId}!';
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
                    'Buat room baru untuk ${widget.animeTitle} (${widget.episodeTitle}) atau masukkan kode room teman.',
                    style: TextStyle(color: Colors.grey[400], fontSize: 12.5),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _busy ? null : _createRoom,
                      icon: const Icon(Icons.add_circle_outline_rounded),
                      label: const Text('Buat Room Baru & Sinkronkan'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: NimexxColors.accentBright,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _codeController,
                          textCapitalization: TextCapitalization.characters,
                          style: const TextStyle(color: Colors.white),
                          decoration: InputDecoration(
                            hintText: 'Kode Room (misal: NIME7K)',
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
                      ElevatedButton(
                        onPressed: _busy ? null : _joinRoom,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: NimexxColors.surfaceElevated,
                          foregroundColor: Colors.white,
                        ),
                        child: const Text('Gabung'),
                      ),
                    ],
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
