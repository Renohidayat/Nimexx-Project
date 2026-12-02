import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../service/watch_party_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/common/nimexx_state_view.dart';
import 'episode_page.dart';

/// Dedicated Watch Party (Nonton Bareng) hub reachable from Chat and Explore.
/// Lets users browse live open rooms with 1-tap Join or enter an invite code
/// before navigating to any episode.
class WatchPartyPage extends StatefulWidget {
  const WatchPartyPage({super.key});

  @override
  State<WatchPartyPage> createState() => _WatchPartyPageState();
}

class _WatchPartyPageState extends State<WatchPartyPage> {
  final TextEditingController _codeController = TextEditingController();
  bool _joining = false;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _joinByCode(String rawCode) async {
    final code = rawCode.trim().toUpperCase();
    if (code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Masukkan kode room terlebih dahulu.')),
      );
      return;
    }

    setState(() => _joining = true);
    try {
      final state = await WatchPartyService.instance.joinRoom(code);
      if (!mounted) return;
      if (state == null || state.episodeId.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Room "$code" tidak ditemukan atau sudah berakhir.'),
            backgroundColor: NimexxColors.danger,
          ),
        );
        return;
      }
      _openRoomPlayer(state);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  void _openRoomPlayer(WatchPartyRoomState room) {
    Navigator.push(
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
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return Scaffold(
        backgroundColor: NimexxColors.canvas,
        appBar: AppBar(
          backgroundColor: NimexxColors.surface,
          title: Text('Nonton Bareng', style: NimexxTypography.title()),
        ),
        body: NimexxStateViews.emptyView(
          icon: Icons.login_rounded,
          title: 'Perlu Masuk Akun',
          subtitle: 'Masuk terlebih dahulu untuk ikut Nonton Bareng bersama teman.',
        ),
      );
    }

    final cutoffMs =
        DateTime.now().subtract(const Duration(hours: 6)).millisecondsSinceEpoch;

    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      appBar: AppBar(
        backgroundColor: NimexxColors.surface,
        elevation: 0,
        iconTheme: const IconThemeData(color: NimexxColors.textPrimary),
        title: const NimexxSectionHeader(title: 'Nonton Bareng', fontSize: 18),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: NimexxColors.borderSubtle),
        ),
      ),
      body: Column(
        children: [
          // Active session banner if currently inside a room
          ListenableBuilder(
            listenable: WatchPartyService.instance,
            builder: (_, __) {
              final active = WatchPartyService.instance.room;
              if (active == null) return const SizedBox.shrink();
              return Container(
                margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: NimexxColors.surface,
                  borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                  border: Border.all(color: NimexxColors.accentBorder),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.live_tv_rounded,
                      color: NimexxColors.accentBright,
                      size: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Room Aktif Kamu (${active.roomId})',
                            style: NimexxTypography.subtitle().copyWith(fontSize: 13.5),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${active.animeTitle} • ${active.episodeTitle}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NimexxTypography.caption(
                              color: NimexxColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: () => _openRoomPlayer(active),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: NimexxColors.accent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                      ),
                      child: const Text('Buka', style: TextStyle(fontSize: 12.5)),
                    ),
                    IconButton(
                      tooltip: 'Keluar Room',
                      icon: const Icon(
                        Icons.logout_rounded,
                        size: 20,
                        color: NimexxColors.danger,
                      ),
                      onPressed: () =>
                          unawaited(WatchPartyService.instance.leaveRoom()),
                    ),
                  ],
                ),
              );
            },
          ),

          // Join via Invite Code Card
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Container(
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
                    'Gabung Pakai Kode Undangan',
                    style: NimexxTypography.subtitle().copyWith(fontSize: 14),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Langsung masuk ke anime & episode host tanpa perlu mencarinya manual.',
                    style: NimexxTypography.caption(
                      color: NimexxColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _codeController,
                          textCapitalization: TextCapitalization.characters,
                          style: NimexxTypography.body(),
                          onSubmitted: _joining ? null : _joinByCode,
                          decoration: InputDecoration(
                            hintText: 'Kode Room (misal: NIME7K)',
                            hintStyle: NimexxTypography.caption(
                              color: NimexxColors.textMuted,
                            ),
                            filled: true,
                            fillColor: NimexxColors.surfaceElevated,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                NimexxTokens.radiusSm,
                              ),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed:
                            _joining ? null : () => _joinByCode(_codeController.text),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: NimexxColors.accent,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(86, 42),
                        ),
                        child: _joining
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Gabung'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Row(
              children: [
                const Expanded(
                  child: NimexxSectionHeader(
                    title: 'Room Aktif Saat Ini',
                    fontSize: 17,
                  ),
                ),
                TextButton.icon(
                  onPressed: () => Navigator.pushNamed(context, '/ongoing'),
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('Mulai dari Anime', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
          ),

          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('watch_parties')
                  .orderBy('updatedAtMs', descending: true)
                  .limit(20)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: 4,
                    itemBuilder: (_, __) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: NimexxStateViews.shimmerBox(height: 82, radius: 12),
                    ),
                  );
                }

                final docs = (snapshot.data?.docs ?? const [])
                    .map(WatchPartyRoomState.fromDoc)
                    .where((r) =>
                        r.episodeId.isNotEmpty && r.updatedAtMs >= cutoffMs)
                    .toList();

                if (docs.isEmpty) {
                  return NimexxStateViews.emptyView(
                    icon: Icons.groups_outlined,
                    title: 'Belum Ada Room Aktif',
                    subtitle:
                        'Buka salah satu episode anime lalu ketuk "Nobar", kemudian bagikan ke teman.',
                    actionLabel: 'Pilih Anime',
                    onAction: () => Navigator.pushNamed(context, '/ongoing'),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) {
                    final room = docs[idx];
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: NimexxColors.surface,
                        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                        border: Border.all(color: NimexxColors.borderSubtle),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: NimexxColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              room.isPlaying
                                  ? Icons.play_arrow_rounded
                                  : Icons.pause_rounded,
                              color: NimexxColors.accentBright,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  room.animeTitle.isNotEmpty
                                      ? room.animeTitle
                                      : 'Nonton Bareng',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NimexxTypography.subtitle()
                                      .copyWith(fontSize: 14),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${room.episodeTitle} • Host ${room.hostName}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NimexxTypography.caption(
                                    color: NimexxColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Kode ${room.roomId} · ${room.participants.length} penonton',
                                  style: NimexxTypography.caption(
                                    color: NimexxColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: _joining ? null : () => _joinByCode(room.roomId),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: NimexxColors.accent,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                            ),
                            child: const Text(
                              'Gabung',
                              style: TextStyle(fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
