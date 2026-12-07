import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../service/chat_service.dart';
import '../service/messaging_service.dart';
import '../service/user_moderation_service.dart';
import '../service/watch_party_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/chat/chat_message_bubble.dart';
import '../widgets/chat/chat_tag_sheet.dart';
import '../widgets/common/nimexx_state_view.dart';
import '../widgets/moderation/user_moderation_dialogs.dart';
import '../widgets/user_avatar_widget.dart';
import 'public_profile_page.dart';

class PrivateChatPage extends StatefulWidget {
  final String peerId;
  final String peerName;
  final String peerAvatar;
  final Map<String, dynamic>? initialTagData;

  const PrivateChatPage({
    super.key,
    required this.peerId,
    required this.peerName,
    required this.peerAvatar,
    this.initialTagData,
  });

  @override
  State<PrivateChatPage> createState() => _PrivateChatPageState();
}

class _PrivateChatPageState extends State<PrivateChatPage> {
  final _chatService = ChatService();
  final _messageCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _currentUser = FirebaseAuth.instance.currentUser;
  final Map<String, GlobalKey> _messageKeys = {};

  Map<String, dynamic>? _currentTagData;
  String? _replyingToMessageId;
  String? _replyingToName;
  String? _replyingToText;
  String? _editingMessageId;

  int _messageLimit = 60;
  bool _isSearching = false;
  String _searchQuery = '';
  bool _wasTyping = false;
  Timer? _typingIdleTimer;

  @override
  void initState() {
    super.initState();
    _currentTagData = widget.initialTagData;
    final roomId = _chatService.getRoomId(widget.peerId);
    if (roomId.isNotEmpty) {
      MessagingService.activePrivateChatRoomId = roomId;
    }
    unawaited(_chatService.markRoomAsRead(widget.peerId));
    unawaited(_chatService.touchMyPresence());
    unawaited(UserModerationService.instance.syncFromFirestore());
    _messageCtrl.addListener(_onComposerChanged);
  }

  @override
  void dispose() {
    final roomId = _chatService.getRoomId(widget.peerId);
    if (MessagingService.activePrivateChatRoomId == roomId) {
      MessagingService.activePrivateChatRoomId = null;
    }
    _typingIdleTimer?.cancel();
    if (_wasTyping) {
      unawaited(_chatService.setTyping(widget.peerId, false));
    }
    _messageCtrl.removeListener(_onComposerChanged);
    _messageCtrl.dispose();
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onComposerChanged() {
    final hasText = _messageCtrl.text.trim().isNotEmpty;
    if (hasText && !_wasTyping) {
      _wasTyping = true;
      unawaited(_chatService.setTyping(widget.peerId, true));
    }
    _typingIdleTimer?.cancel();
    if (hasText) {
      _typingIdleTimer = Timer(const Duration(seconds: 3), () {
        if (_wasTyping) {
          _wasTyping = false;
          unawaited(_chatService.setTyping(widget.peerId, false));
        }
      });
    } else if (_wasTyping) {
      _wasTyping = false;
      unawaited(_chatService.setTyping(widget.peerId, false));
    }
  }

  void _sendMessage() {
    if (UserModerationService.instance.isBlocked(widget.peerId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Buka blokir pengguna terlebih dahulu untuk mengirim pesan.'),
        ),
      );
      return;
    }
    final text = _messageCtrl.text.trim();
    if (text.isEmpty && _currentTagData == null) return;

    _typingIdleTimer?.cancel();
    _wasTyping = false;

    if (_editingMessageId != null) {
      _chatService.editPrivateMessage(widget.peerId, _editingMessageId!, text);
      setState(() => _editingMessageId = null);
    } else {
      Map<String, String>? replyPreview;
      if (_replyingToMessageId != null) {
        replyPreview = {
          'senderName': _replyingToName ?? 'Pesan',
          'text': _replyingToText ?? '',
        };
      }
      _chatService.sendPrivateMessage(
        widget.peerId,
        text,
        replyToMessageId: _replyingToMessageId,
        replyPreview: replyPreview,
        tagData: _currentTagData,
      );
      setState(() {
        _currentTagData = null;
      });
    }

    _messageCtrl.clear();
    _cancelReply();
  }

  void _setReply(String messageId, String name, String text) {
    setState(() {
      _replyingToMessageId = messageId;
      _replyingToName = name;
      _replyingToText = text;
      _editingMessageId = null;
    });
  }

  void _cancelReply() {
    setState(() {
      _replyingToMessageId = null;
      _replyingToName = null;
      _replyingToText = null;
    });
  }

  void _cancelEdit() {
    setState(() {
      _editingMessageId = null;
      _messageCtrl.clear();
    });
  }

  void _showAnimeTagPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChatTagSheet(
        onTagSelected: (tagData) {
          setState(() => _currentTagData = tagData);
        },
      ),
    );
  }

  Future<void> _handleWatchPartyAction() async {
    final room = WatchPartyService.instance.room;
    if (room == null) {
      Navigator.pushNamed(context, '/watch_party');
      return;
    }

    final sendNow = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NimexxColors.surface,
        title: Text('Undang Nonton Bareng', style: NimexxTypography.subtitle()),
        content: Text(
          'Kirim undangan Room ${room.roomId} (${room.animeTitle}) ke ${widget.peerName}?',
          style: NimexxTypography.body(color: NimexxColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx, false);
              Navigator.pushNamed(context, '/watch_party');
            },
            child: const Text('Buka Daftar Room'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: NimexxColors.accent,
              foregroundColor: Colors.white,
            ),
            child: const Text('Kirim Undangan'),
          ),
        ],
      ),
    );

    if (sendNow == true && mounted) {
      await _chatService.sendPrivateMessage(
        widget.peerId,
        'Yuk nonton bareng ${room.animeTitle}!',
        tagData: {
          'type': 'watch_party',
          'partyCode': room.roomId,
          'seriesTitle': room.animeTitle,
          'seriesEndpoint': room.animeEndpoint,
          'episodeTitle': room.episodeTitle,
          'episodeEndpoint': room.episodeId,
        },
      );
    }
  }

  void _scrollToMessage(String messageId) {
    final key = _messageKeys[messageId];
    final ctx = key?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        alignment: 0.5,
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Muat pesan lebih lama untuk melihat pesan asli.'),
        ),
      );
    }
  }

  void _showMessageOptions(
    BuildContext context,
    String messageId,
    bool isMe,
    String currentText,
    Map<String, dynamic> reactions,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: NimexxColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: kChatQuickReactions.map((emoji) {
                    final uid = _currentUser?.uid;
                    final active = uid != null && reactions[uid] == emoji;
                    return InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        _chatService.togglePrivateReaction(
                          widget.peerId,
                          messageId,
                          emoji,
                          reactions,
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: active
                              ? NimexxColors.accentSoft
                              : NimexxColors.surfaceElevated,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: active
                                ? NimexxColors.accentBorder
                                : NimexxColors.borderSubtle,
                          ),
                        ),
                        child: Text(emoji, style: const TextStyle(fontSize: 20)),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const Divider(color: NimexxColors.borderSubtle),
              ListTile(
                leading: const Icon(Icons.reply_rounded, color: NimexxColors.textPrimary),
                title: Text('Balas Pesan', style: NimexxTypography.body()),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _setReply(
                    messageId,
                    isMe ? 'Anda' : widget.peerName,
                    currentText,
                  );
                },
              ),
              if (currentText.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.copy_rounded, color: NimexxColors.textSecondary),
                  title: Text('Salin Teks', style: NimexxTypography.body()),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    Clipboard.setData(ClipboardData(text: currentText));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Teks pesan disalin')),
                    );
                  },
                ),
              if (isMe) ...[
                if (currentText.isNotEmpty)
                  ListTile(
                    leading: const Icon(Icons.edit_rounded, color: NimexxColors.info),
                    title: Text(
                      'Edit Pesan',
                      style: NimexxTypography.body(color: NimexxColors.info),
                    ),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      setState(() {
                        _editingMessageId = messageId;
                        _messageCtrl.text = currentText;
                      });
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.delete_rounded, color: NimexxColors.danger),
                  title: Text(
                    'Hapus Pesan',
                    style: NimexxTypography.body(color: NimexxColors.danger),
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    _chatService.deletePrivateMessage(widget.peerId, messageId);
                  },
                ),
              ],
              if (!isMe && widget.peerId.isNotEmpty) ...[
                ListTile(
                  leading: const Icon(Icons.flag_outlined, color: NimexxColors.warning),
                  title: Text(
                    'Laporkan Pesan',
                    style: NimexxTypography.body(color: NimexxColors.warning),
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    UserModerationDialogs.showReportDialog(
                      context,
                      targetUid: widget.peerId,
                      type: 'private_chat',
                      targetName: widget.peerName,
                      contentId: messageId,
                      contentSnippet: currentText,
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.block_rounded, color: NimexxColors.danger),
                  title: Text(
                    UserModerationService.instance.isBlocked(widget.peerId)
                        ? 'Buka Blokir ${widget.peerName}'
                        : 'Blokir ${widget.peerName}',
                    style: NimexxTypography.body(color: NimexxColors.danger),
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    UserModerationDialogs.confirmToggleBlock(
                      context,
                      targetUid: widget.peerId,
                      targetName: widget.peerName,
                    );
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = _currentUser;
    if (me == null) {
      return Scaffold(
        backgroundColor: NimexxColors.canvas,
        body: NimexxStateViews.emptyView(
          icon: Icons.login_rounded,
          title: 'Perlu Masuk Akun',
          subtitle: 'Masuk terlebih dahulu untuk mengirim pesan ke teman.',
        ),
      );
    }

    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      appBar: _buildAppBar(),
      body: Column(
        children: [
          if (_isSearching)
            Container(
              color: NimexxColors.surface,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: TextField(
                controller: _searchCtrl,
                autofocus: true,
                style: NimexxTypography.body(),
                decoration: InputDecoration(
                  hintText: 'Cari pesan dalam obrolan ini...',
                  hintStyle: NimexxTypography.caption(color: NimexxColors.textMuted),
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  isDense: true,
                  filled: true,
                  fillColor: NimexxColors.surfaceElevated,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                    borderSide: const BorderSide(color: NimexxColors.borderSubtle),
                  ),
                ),
                onChanged: (v) =>
                    setState(() => _searchQuery = v.trim().toLowerCase()),
              ),
            ),
          Expanded(
            child: ListenableBuilder(
              listenable: UserModerationService.instance,
              builder: (context, _) {
                if (UserModerationService.instance.isBlocked(widget.peerId)) {
                  return NimexxStateViews.emptyView(
                    icon: Icons.block_rounded,
                    title: 'Pengguna Diblokir',
                    subtitle:
                        'Pesan dari ${widget.peerName} disembunyikan selama Anda memblokirnya.',
                  );
                }
                return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: _chatService.getPrivateChatRoomStream(widget.peerId),
              builder: (context, roomSnap) {
                final roomData = roomSnap.data?.data() ?? const {};
                final lastReadMap = roomData['lastReadAt'];
                final peerReadTs = (lastReadMap is Map &&
                        lastReadMap[widget.peerId] is Timestamp)
                    ? (lastReadMap[widget.peerId] as Timestamp).toDate()
                    : null;

                return StreamBuilder<QuerySnapshot>(
                  stream: _chatService.getPrivateChatStream(
                    widget.peerId,
                    limit: _messageLimit,
                  ),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting &&
                        !snapshot.hasData) {
                      return const Center(
                        child: CircularProgressIndicator(
                          color: NimexxColors.accentBright,
                        ),
                      );
                    }

                    final allDocs = snapshot.data?.docs ?? const [];
                    if (allDocs.isEmpty) {
                      return NimexxStateViews.emptyView(
                        icon: Icons.waving_hand_rounded,
                        title: 'Mulai Percakapan',
                        subtitle: 'Sapa ${widget.peerName} atau bagikan tag anime favoritmu.',
                      );
                    }

                    // Mark room read whenever peer sends while chat is visible
                    final newestData = allDocs.first.data() as Map<String, dynamic>;
                    if (newestData['senderId'] != me.uid) {
                      unawaited(_chatService.markRoomAsRead(widget.peerId));
                    }

                    // Build O(1) lookup map once per snapshot
                    final messageById = <String, Map<String, dynamic>>{};
                    for (final d in allDocs) {
                      messageById[d.id] = d.data() as Map<String, dynamic>;
                    }

                    final canLoadMore = allDocs.length >= _messageLimit;

                    return ListView.builder(
                      controller: _scrollCtrl,
                      reverse: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      itemCount: allDocs.length + (canLoadMore ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (canLoadMore && index == allDocs.length) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Center(
                              child: TextButton(
                                onPressed: () =>
                                    setState(() => _messageLimit += 50),
                                child: Text(
                                  'Muat pesan lebih lama',
                                  style: NimexxTypography.caption(
                                    color: NimexxColors.accentBright,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }

                        final doc = allDocs[index];
                        final data = doc.data() as Map<String, dynamic>;
                        final text = (data['text'] ?? '').toString();
                        final tagData = data['tagData'] as Map<String, dynamic>?;
                        final isHighlighted = _searchQuery.isNotEmpty &&
                            (text.toLowerCase().contains(_searchQuery) ||
                                (tagData?['seriesTitle'] ?? '')
                                    .toString()
                                    .toLowerCase()
                                    .contains(_searchQuery));

                        final isMe = data['senderId'] == me.uid;
                        final ts = (data['timestamp'] as Timestamp?)?.toDate();

                        // Reverse list: show date header above earliest message of that day
                        bool showDateDivider = false;
                        if (ts != null) {
                          if (index == allDocs.length - 1) {
                            showDateDivider = true;
                          } else {
                            final olderData =
                                allDocs[index + 1].data() as Map<String, dynamic>;
                            final olderTs =
                                (olderData['timestamp'] as Timestamp?)?.toDate();
                            if (olderTs == null || !isSameCalendarDay(ts, olderTs)) {
                              showDateDivider = true;
                            }
                          }
                        }

                        String? replySender;
                        String? replyText;
                        final replyId = data['replyToMessageId']?.toString();
                        if (replyId != null && replyId.isNotEmpty) {
                          final inlinePreview = data['replyPreview'];
                          if (inlinePreview is Map) {
                            replySender = inlinePreview['senderName']?.toString();
                            replyText = inlinePreview['text']?.toString();
                          } else {
                            final target = messageById[replyId];
                            if (target != null) {
                              replySender = target['senderId'] == me.uid
                                  ? 'Anda'
                                  : widget.peerName;
                              replyText = (target['text'] ?? '').toString();
                            }
                          }
                        }

                        final reactions = (data['reactions'] is Map)
                            ? Map<String, dynamic>.from(data['reactions'] as Map)
                            : const <String, dynamic>{};

                        final bool? isReadByPeer = isMe
                            ? (peerReadTs != null &&
                                ts != null &&
                                !peerReadTs.isBefore(ts))
                            : null;

                        final key = _messageKeys.putIfAbsent(
                          doc.id,
                          () => GlobalKey(),
                        );

                        return Column(
                          key: key,
                          children: [
                            if (showDateDivider && ts != null)
                              ChatDateDivider(date: ts),
                            ChatMessageBubble(
                              messageId: doc.id,
                              text: text,
                              timestamp: ts,
                              isMe: isMe,
                              isEdited: data['isEdited'] == true,
                              replyToMessageId: replyId,
                              replySenderName: replySender,
                              replySnippet: replyText,
                              onTapReplyQuote: (replyId != null)
                                  ? () => _scrollToMessage(replyId)
                                  : null,
                              tagData: tagData,
                              reactions: reactions,
                              currentUserId: me.uid,
                              isReadByPeer: isReadByPeer,
                              isHighlighted: isHighlighted,
                              onSwipeReply: () => _setReply(
                                doc.id,
                                isMe ? 'Anda' : widget.peerName,
                                text,
                              ),
                              onLongPress: () => _showMessageOptions(
                                context,
                                doc.id,
                                isMe,
                                text,
                                reactions,
                              ),
                              onReactEmoji: (emoji) => _chatService.togglePrivateReaction(
                                widget.peerId,
                                doc.id,
                                emoji,
                                reactions,
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  },
                );
              },
                );
              },
            ),
          ),
          _buildInputBar(),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: NimexxColors.surface,
      elevation: 0,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded, color: NimexxColors.textPrimary),
        onPressed: () => Navigator.pop(context),
      ),
      title: StreamBuilder<ChatUserProfile?>(
        stream: _chatService.getPeerProfileStream(widget.peerId),
        builder: (context, profileSnap) {
          final profile = profileSnap.data;
          final peerName = profile?.displayName ?? widget.peerName;
          final peerAvatar =
              (profile?.photoUrl.isNotEmpty == true) ? profile!.photoUrl : widget.peerAvatar;

          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: _chatService.getPrivateChatRoomStream(widget.peerId),
            builder: (context, roomSnap) {
              final roomData = roomSnap.data?.data() ?? const {};
              final typingMap = roomData['typing'];
              final isTyping =
                  typingMap is Map && typingMap[widget.peerId] == true;

              String statusText;
              Color statusColor = NimexxColors.textMuted;
              if (isTyping) {
                statusText = 'Sedang mengetik...';
                statusColor = NimexxColors.success;
              } else if (profile?.isOnline == true) {
                statusText = 'Online';
                statusColor = NimexxColors.success;
              } else if (profile?.lastSeen != null) {
                statusText =
                    'Aktif ${timeago.format(profile!.lastSeen!, locale: 'id')}';
              } else {
                statusText = 'Ketuk untuk lihat profil';
              }

              return Row(
                children: [
                  UserAvatarWidget(
                    photoUrl: peerAvatar,
                    displayName: peerName,
                    radius: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        if (widget.peerId.isNotEmpty) {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  PublicProfilePage(userId: widget.peerId),
                            ),
                          );
                        }
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            peerName,
                            style: NimexxTypography.subtitle().copyWith(fontSize: 15),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            statusText,
                            style: NimexxTypography.caption(color: statusColor),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
      actions: [
        IconButton(
          tooltip: 'Nonton Bareng / Undang Room',
          icon: const Icon(
            Icons.live_tv_rounded,
            color: NimexxColors.accentBright,
          ),
          onPressed: _handleWatchPartyAction,
        ),
        IconButton(
          tooltip: _isSearching ? 'Tutup pencarian' : 'Cari pesan',
          icon: Icon(
            _isSearching ? Icons.close_rounded : Icons.search_rounded,
            color: NimexxColors.textSecondary,
          ),
          onPressed: () {
            setState(() {
              _isSearching = !_isSearching;
              if (!_isSearching) {
                _searchCtrl.clear();
                _searchQuery = '';
              }
            });
          },
        ),
        IconButton(
          tooltip: 'Profil teman',
          icon: const Icon(
            Icons.person_outline_rounded,
            color: NimexxColors.textSecondary,
          ),
          onPressed: () {
            if (widget.peerId.isNotEmpty) {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PublicProfilePage(userId: widget.peerId),
                ),
              );
            }
          },
        ),
        if (widget.peerId.isNotEmpty)
          ListenableBuilder(
            listenable: UserModerationService.instance,
            builder: (context, _) {
              final blocked =
                  UserModerationService.instance.isBlocked(widget.peerId);
              return PopupMenuButton<String>(
                icon: const Icon(
                  Icons.more_vert_rounded,
                  color: NimexxColors.textSecondary,
                ),
                color: NimexxColors.surface,
                onSelected: (value) {
                  if (value == 'report') {
                    UserModerationDialogs.showReportDialog(
                      context,
                      targetUid: widget.peerId,
                      type: 'private_chat',
                      targetName: widget.peerName,
                    );
                  } else if (value == 'block') {
                    UserModerationDialogs.confirmToggleBlock(
                      context,
                      targetUid: widget.peerId,
                      targetName: widget.peerName,
                    );
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'report',
                    child: Text('Laporkan Pengguna'),
                  ),
                  PopupMenuItem(
                    value: 'block',
                    child: Text(
                      blocked ? 'Buka Blokir Pengguna' : 'Blokir Pengguna',
                      style: const TextStyle(color: NimexxColors.danger),
                    ),
                  ),
                ],
              );
            },
          ),
      ],
      bottom: const PreferredSize(
        preferredSize: Size.fromHeight(1),
        child: Divider(height: 1, color: NimexxColors.borderSubtle),
      ),
    );
  }

  Widget _buildInputBar() {
    return ListenableBuilder(
      listenable: UserModerationService.instance,
      builder: (context, _) {
        if (UserModerationService.instance.isBlocked(widget.peerId)) {
          return Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              color: NimexxColors.surface,
              border: Border(top: BorderSide(color: NimexxColors.borderSubtle)),
            ),
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              MediaQuery.of(context).padding.bottom + 12,
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.block_rounded,
                  color: NimexxColors.danger,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Anda telah memblokir ${widget.peerName}.',
                    style: NimexxTypography.caption(
                      color: NimexxColors.textSecondary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => UserModerationDialogs.confirmToggleBlock(
                    context,
                    targetUid: widget.peerId,
                    targetName: widget.peerName,
                  ),
                  child: const Text('Buka Blokir'),
                ),
              ],
            ),
          );
        }

        return Container(
      decoration: const BoxDecoration(
        color: NimexxColors.surface,
        border: Border(top: BorderSide(color: NimexxColors.borderSubtle)),
      ),
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        12,
        MediaQuery.of(context).padding.bottom + 10,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_replyingToMessageId != null || _editingMessageId != null)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: NimexxColors.surfaceElevated,
                borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                border: const Border(
                  left: BorderSide(color: NimexxColors.accentBright, width: 3),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _editingMessageId != null
                              ? 'Mengedit Pesan'
                              : 'Membalas $_replyingToName',
                          style: NimexxTypography.caption(
                            color: NimexxColors.accentBright,
                          ),
                        ),
                        if (_replyingToText != null &&
                            _replyingToText!.isNotEmpty)
                          Text(
                            _replyingToText!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NimexxTypography.caption(),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: NimexxColors.textSecondary,
                    ),
                    onPressed:
                        _editingMessageId != null ? _cancelEdit : _cancelReply,
                  ),
                ],
              ),
            ),
          if (_currentTagData != null)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: NimexxColors.surfaceElevated,
                borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                border: Border.all(color: NimexxColors.accentBorder),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.movie_filter_rounded,
                    color: NimexxColors.accentBright,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${_currentTagData!['seriesTitle'] ?? 'Anime'}${_currentTagData!['episodeTitle'] != null ? ' • ${_currentTagData!['episodeTitle']}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NimexxTypography.caption(
                        color: NimexxColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: NimexxColors.textSecondary,
                    ),
                    onPressed: () => setState(() => _currentTagData = null),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              IconButton(
                tooltip: 'Tag Anime / Episode',
                icon: const Icon(
                  Icons.movie_filter_rounded,
                  color: NimexxColors.accentBright,
                ),
                onPressed: _showAnimeTagPicker,
              ),
              Expanded(
                child: TextField(
                  controller: _messageCtrl,
                  style: NimexxTypography.body(),
                  maxLines: 4,
                  minLines: 1,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendMessage(),
                  decoration: InputDecoration(
                    hintText: 'Tulis pesan...',
                    hintStyle: NimexxTypography.body(color: NimexxColors.textMuted),
                    filled: true,
                    fillColor: NimexxColors.surfaceElevated,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                onPressed: _sendMessage,
                style: IconButton.styleFrom(
                  backgroundColor: NimexxColors.accent,
                  foregroundColor: Colors.white,
                ),
                icon: Icon(
                  _editingMessageId != null
                      ? Icons.check_rounded
                      : Icons.send_rounded,
                  size: 20,
                ),
              ),
            ],
          ),
        ],
      ),
    );
      },
    );
  }
}
