import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../service/watch_party_service.dart';
import '../../service/watch_party_voice_service.dart';
import '../../theme/nimexx_theme.dart';

/// Docked translucent Watch Party panel displayed inside Fullscreen playback so
/// viewers can read/send live chat and join/mute/leave Open Voice without
/// leaving fullscreen.
class WatchPartyFullscreenDrawer extends StatefulWidget {
  final String animeTitle;
  final String animeEndpoint;
  final String episodeId;
  final String episodeTitle;
  final VoidCallback onClose;
  @visibleForTesting
  final WatchPartyRoomState? testRoomOverride;

  const WatchPartyFullscreenDrawer({
    super.key,
    required this.animeTitle,
    required this.animeEndpoint,
    required this.episodeId,
    required this.episodeTitle,
    required this.onClose,
    this.testRoomOverride,
  });

  @override
  State<WatchPartyFullscreenDrawer> createState() =>
      _WatchPartyFullscreenDrawerState();
}

class _WatchPartyFullscreenDrawerState extends State<WatchPartyFullscreenDrawer> {
  final TextEditingController _chatCtrl = TextEditingController();
  final TextEditingController _codeCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  int _lastMsgCount = 0;
  bool _busy = false;
  String? _statusMsg;

  @override
  void dispose() {
    _chatCtrl.dispose();
    _codeCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage() async {
    final txt = _chatCtrl.text.trim();
    if (txt.isEmpty) return;
    _chatCtrl.clear();
    await WatchPartyService.instance.sendMessage(txt);
    _scrollToBottom();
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
    if (!mounted) return;
    setState(() {
      _busy = false;
      _statusMsg = code == null
          ? 'Masuk akun dulu untuk membuat room Nobar.'
          : 'Room $code aktif! Undang teman atau aktifkan Open Voice.';
    });
  }

  Future<void> _joinRoom() async {
    final code = _codeCtrl.text.trim().toUpperCase();
    if (code.isEmpty) return;
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    final state = await WatchPartyService.instance.joinRoom(code);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _statusMsg = state == null
          ? 'Room "$code" tidak ditemukan.'
          : 'Bergabung ke room ${state.roomId}.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final panelWidth = math.min(340.0, math.max(255.0, mq.size.width * 0.42));

    return GestureDetector(
      // Swallow drags & taps inside the drawer so they never adjust video volume
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: (_) {},
      onVerticalDragUpdate: (_) {},
      onTap: () {},
      child: Container(
        width: panelWidth,
        height: double.infinity,
        decoration: BoxDecoration(
          color: const Color(0xEB0E111A),
          border: Border(
            left: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
          ),
        ),
        child: SafeArea(
          left: false,
          child: AnimatedPadding(
            duration: const Duration(milliseconds: 160),
            padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
            child: ListenableBuilder(
              listenable: Listenable.merge([
                WatchPartyService.instance,
                WatchPartyVoiceService.instance,
              ]),
              builder: (context, _) {
                final room = widget.testRoomOverride ?? WatchPartyService.instance.room;
                final messages = WatchPartyService.instance.messages;
                if (messages.length != _lastMsgCount) {
                  _lastMsgCount = messages.length;
                  _scrollToBottom();
                }

                return LayoutBuilder(
                  builder: (_, constraints) {
                    final maxH = constraints.maxHeight;
                    final bool keyboardOpen = mq.viewInsets.bottom > 60;
                    final bool compactMode = keyboardOpen || maxH < 220;

                    if (maxH < 120) {
                      return SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildHeader(room, compact: true),
                            if (room != null) _buildChatInput(compact: true),
                          ],
                        ),
                      );
                    }

                    return Column(
                      children: [
                        _buildHeader(room, compact: compactMode),
                        const Divider(height: 1, color: Colors.white12),
                        if (room == null)
                          Expanded(child: _buildNoRoomBody())
                        else ...[
                          if (!compactMode) _buildVoiceControlCard(room),
                          Expanded(child: _buildMessageList(messages)),
                          _buildChatInput(compact: compactMode),
                        ],
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(WatchPartyRoomState? room, {bool compact = false}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(12, compact ? 3 : 8, 6, compact ? 3 : 8),
      child: Row(
        children: [
          const Icon(
            Icons.groups_rounded,
            color: NimexxColors.accentBright,
            size: 18,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  room != null ? 'Nobar • ${room.roomId}' : 'Nonton Bareng',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: compact ? 12 : 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (room != null && !compact)
                  Text(
                    '${room.participants.length} penonton • ${WatchPartyService.instance.isHost ? 'Host' : 'Host: ${room.hostName}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white60, fontSize: 10.5),
                  ),
              ],
            ),
          ),
          if (room != null) ...[
            IconButton(
              tooltip: 'Salin Kode Room',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                Clipboard.setData(ClipboardData(text: room.roomId));
                setState(() => _statusMsg = 'Kode ${room.roomId} disalin!');
              },
              icon: const Icon(Icons.copy_rounded, color: Colors.white70, size: 16),
            ),
            IconButton(
              tooltip: 'Bagikan Room',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                SharePlus.instance.share(
                  ShareParams(
                    text:
                        'Yuk nonton bareng ${room.animeTitle} (${room.episodeTitle}) di Nimexx!\nLink: nimexx://party/${room.roomId}\nKode Room: ${room.roomId}',
                  ),
                );
              },
              icon: const Icon(
                Icons.share_rounded,
                color: NimexxColors.accentBright,
                size: 16,
              ),
            ),
          ],
          IconButton(
            tooltip: 'Sembunyikan Chat Nobar',
            visualDensity: VisualDensity.compact,
            onPressed: widget.onClose,
            icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _buildNoRoomBody() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (_statusMsg != null) ...[
          Text(
            _statusMsg!,
            style: const TextStyle(
              color: NimexxColors.accentBright,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 8),
        ],
        const Text(
          'Belum terhubung ke room Nobar. Buat room baru atau masukkan kode teman langsung dari layar penuh:',
          style: TextStyle(color: Colors.white70, fontSize: 11.5, height: 1.35),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _busy ? null : _createRoom,
            icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
            label: const Text('Buat Room Nobar', style: TextStyle(fontSize: 12)),
            style: ElevatedButton.styleFrom(
              backgroundColor: NimexxColors.accentBright,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 9),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _codeCtrl,
                textCapitalization: TextCapitalization.characters,
                style: const TextStyle(color: Colors.white, fontSize: 12),
                onSubmitted: (_) => _joinRoom(),
                decoration: InputDecoration(
                  hintText: 'Kode room...',
                  hintStyle: const TextStyle(color: Colors.white38, fontSize: 11.5),
                  filled: true,
                  fillColor: NimexxColors.surfaceElevated,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            ElevatedButton(
              onPressed: _busy ? null : _joinRoom,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white12,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                minimumSize: Size.zero,
              ),
              child: const Text('Gabung', style: TextStyle(fontSize: 11.5)),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildVoiceControlCard(WatchPartyRoomState room) {
    final voice = WatchPartyVoiceService.instance;
    final peers = voice.peers;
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
      margin: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      padding: const EdgeInsets.all(8),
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
        mainAxisSize: MainAxisSize.min,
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
                size: 16,
                color: accentColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  voice.statusLabel(compact: true),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (!voice.isVoiceJoined)
                ElevatedButton.icon(
                  onPressed: voice.isJoining
                      ? null
                      : () => unawaited(voice.joinVoice(roomId: room.roomId)),
                  icon: const Icon(Icons.call_rounded, size: 13),
                  label: Text(
                    voice.isJoining ? 'Menyambung...' : 'Open Mic',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade600,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                )
              else ...[
                _compactVoiceAction(
                  tooltip: voice.isMicMuted ? 'Nyalakan Mic' : 'Bisu Mic',
                  icon: voice.isMicMuted
                      ? Icons.mic_off_rounded
                      : Icons.mic_rounded,
                  color: voice.isMicMuted ? Colors.amber : Colors.greenAccent,
                  onTap: () => unawaited(voice.toggleMicMute()),
                ),
                const SizedBox(width: 4),
                _compactVoiceAction(
                  tooltip: voice.isSpeakerOn ? 'Speaker Aktif' : 'Earpiece',
                  icon: voice.isSpeakerOn
                      ? Icons.volume_up_rounded
                      : Icons.phone_in_talk_rounded,
                  color: Colors.white70,
                  onTap: () => unawaited(voice.toggleSpeaker()),
                ),
                const SizedBox(width: 4),
                _compactVoiceAction(
                  tooltip: 'Keluar Voice',
                  icon: Icons.call_end_rounded,
                  color: Colors.redAccent,
                  onTap: () => unawaited(voice.leaveVoice()),
                ),
              ],
            ],
          ),
          if (peers.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 5,
              runSpacing: 4,
              children: [
                for (final p in peers)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black38,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: p.muted
                            ? Colors.white12
                            : Colors.greenAccent.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          p.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                          size: 11,
                          color: p.muted ? Colors.white54 : Colors.greenAccent,
                        ),
                        const SizedBox(width: 3),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 85),
                          child: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          if (voice.lastError != null && voice.lastError!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              voice.lastError!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 10.5),
            ),
          ],
          if (_statusMsg != null) ...[
            const SizedBox(height: 4),
            Text(
              _statusMsg!,
              style: const TextStyle(
                color: NimexxColors.accentBright,
                fontSize: 10.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _compactVoiceAction({
    required String tooltip,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 15, color: color),
        ),
      ),
    );
  }

  Widget _buildMessageList(List<WatchPartyMessage> messages) {
    if (messages.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(14),
          child: Text(
            'Belum ada chat Nobar.\nKetik pesan untuk ngobrol!',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white38, fontSize: 11.5),
          ),
        ),
      );
    }

    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      itemCount: messages.length,
      itemBuilder: (_, idx) {
        final msg = messages[idx];
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(8),
            ),
            child: RichText(
              text: TextSpan(
                children: [
                  TextSpan(
                    text: '${msg.senderName}: ',
                    style: const TextStyle(
                      color: NimexxColors.accentBright,
                      fontWeight: FontWeight.bold,
                      fontSize: 11.5,
                    ),
                  ),
                  TextSpan(
                    text: msg.text,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildChatInput({bool compact = false}) {
    return Container(
      padding: EdgeInsets.fromLTRB(8, compact ? 4 : 6, 8, compact ? 4 : 8),
      decoration: BoxDecoration(
        color: const Color(0xFF131620),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _chatCtrl,
              style: const TextStyle(color: Colors.white, fontSize: 12),
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => unawaited(_sendMessage()),
              decoration: InputDecoration(
                hintText: 'Kirim pesan nobar...',
                hintStyle: const TextStyle(color: Colors.white38, fontSize: 11.5),
                filled: true,
                fillColor: NimexxColors.surfaceElevated,
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: compact ? 6 : 8,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(9),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            onTap: () => unawaited(_sendMessage()),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: EdgeInsets.all(compact ? 6 : 8),
              decoration: BoxDecoration(
                color: NimexxColors.accentBright,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.send_rounded,
                color: Colors.white,
                size: 16,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
