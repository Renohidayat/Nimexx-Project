import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../service/chat_service.dart';
import '../service/user_moderation_service.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/chat/chat_message_bubble.dart';
import '../widgets/chat/chat_tag_sheet.dart';
import '../widgets/common/nimexx_components.dart';
import '../widgets/common/nimexx_state_view.dart';
import '../widgets/moderation/user_moderation_dialogs.dart';
import 'public_profile_page.dart';
import 'user_search_page.dart';

class GlobalChatPage extends StatefulWidget {
  const GlobalChatPage({super.key});

  @override
  State<GlobalChatPage> createState() => _GlobalChatPageState();
}

class _GlobalChatPageState extends State<GlobalChatPage> {
  final _chatService = ChatService();
  final _messageCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _currentUser = FirebaseAuth.instance.currentUser;
  final Map<String, GlobalKey> _messageKeys = {};

  String? _replyToId;
  String? _replyToName;
  String? _replyToText;
  Map<String, dynamic>? _selectedTag;
  String? _editingMessageId;

  int _messageLimit = 60;
  bool _isSearching = false;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    UserModerationService.instance.syncFromFirestore();
  }

  @override
  void dispose() {
    _messageCtrl.dispose();
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _sendMessage() {
    final text = _messageCtrl.text.trim();
    if (text.isEmpty && _selectedTag == null) return;

    if (_editingMessageId != null) {
      _chatService.editGlobalMessage(_editingMessageId!, text);
      setState(() => _editingMessageId = null);
    } else {
      Map<String, String>? replyPreview;
      if (_replyToId != null) {
        replyPreview = {
          'senderName': _replyToName ?? 'Anonim',
          'text': _replyToText ?? '',
        };
      }
      _chatService.sendGlobalMessage(
        text,
        replyToMessageId: _replyToId,
        replyPreview: replyPreview,
        tagData: _selectedTag,
      );
    }

    _messageCtrl.clear();
    _cancelReply();
    setState(() => _selectedTag = null);
  }

  void _setReply(String messageId, String senderName, String text) {
    setState(() {
      _replyToId = messageId;
      _replyToName = senderName;
      _replyToText = text;
      _editingMessageId = null;
    });
  }

  void _cancelReply() {
    setState(() {
      _replyToId = null;
      _replyToName = null;
      _replyToText = null;
    });
  }

  void _scrollToMessage(String messageId) {
    final ctx = _messageKeys[messageId]?.currentContext;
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
          content: Text('Muat pesan lebih lama untuk melompat ke pesan ini.'),
        ),
      );
    }
  }

  void _showAnimeTagPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChatTagSheet(
        onTagSelected: (tagData) => setState(() => _selectedTag = tagData),
      ),
    );
  }

  void _showMessageOptions(
    String messageId,
    String currentText,
    String senderName,
    String senderId,
    bool isMe,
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
                        _chatService.toggleGlobalReaction(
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
                    isMe ? 'Anda' : senderName,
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
                    _chatService.deleteGlobalMessage(messageId);
                  },
                ),
              ],
              if (!isMe && senderId.isNotEmpty) ...[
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
                      targetUid: senderId,
                      type: 'global_chat',
                      targetName: senderName,
                      contentId: messageId,
                      contentSnippet: currentText,
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.block_rounded, color: NimexxColors.danger),
                  title: Text(
                    UserModerationService.instance.isBlocked(senderId)
                        ? 'Buka Blokir $senderName'
                        : 'Blokir $senderName',
                    style: NimexxTypography.body(color: NimexxColors.danger),
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    UserModerationDialogs.confirmToggleBlock(
                      context,
                      targetUid: senderId,
                      targetName: senderName,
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
          subtitle: 'Masuk ke akun Nimexx untuk ikut ngobrol di Global Chat.',
        ),
      );
    }

    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      appBar: AppBar(
        backgroundColor: NimexxColors.surface,
        elevation: 0,
        iconTheme: const IconThemeData(color: NimexxColors.textPrimary),
        title: const NimexxSectionHeader(
          title: 'Global Chat',
          badgeText: 'Aktif',
          badgeColor: NimexxColors.success,
          fontSize: 18,
        ),
        actions: [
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
            icon: const Icon(
              Icons.person_search_rounded,
              color: NimexxColors.textSecondary,
            ),
            tooltip: 'Cari Pengguna',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const UserSearchPage()),
              );
            },
          ),
          const SizedBox(width: 4),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: NimexxColors.borderSubtle),
        ),
      ),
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
                  hintText: 'Cari pesan atau pengirim...',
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
                return StreamBuilder<QuerySnapshot>(
                  stream: _chatService.getGlobalChatStream(limit: _messageLimit),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting &&
                        !snapshot.hasData) {
                      return const Center(
                        child: CircularProgressIndicator(
                          color: NimexxColors.accentBright,
                        ),
                      );
                    }

                    final rawDocs = snapshot.data?.docs ?? const [];
                    final docs = rawDocs.where((doc) {
                      final d = doc.data() as Map<String, dynamic>;
                      final sid = (d['senderId'] ?? '').toString();
                      return sid == me.uid ||
                          !UserModerationService.instance.isBlocked(sid);
                    }).toList();

                    if (docs.isEmpty) {
                      return NimexxStateViews.emptyView(
                        icon: Icons.forum_outlined,
                        title: 'Belum Ada Pesan',
                        subtitle: 'Mulai obrolan santai bersama komunitas Nimexx.',
                      );
                    }

                    final messageById = <String, Map<String, dynamic>>{};
                    for (final d in docs) {
                      messageById[d.id] = d.data() as Map<String, dynamic>;
                    }

                    final canLoadMore = rawDocs.length >= _messageLimit;

                return ListView.builder(
                  controller: _scrollCtrl,
                  reverse: true,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  itemCount: docs.length + (canLoadMore ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (canLoadMore && index == docs.length) {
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

                    final msg = docs[index];
                    final data = msg.data() as Map<String, dynamic>;
                    final senderId = (data['senderId'] ?? '').toString();
                    final senderName = (data['senderName'] ?? 'Anonim').toString();
                    final text = (data['text'] ?? '').toString();
                    final tagData = data['tagData'] as Map<String, dynamic>?;
                    final isMe = senderId == me.uid;
                    final ts = (data['timestamp'] as Timestamp?)?.toDate();

                    final isHighlighted = _searchQuery.isNotEmpty &&
                        (text.toLowerCase().contains(_searchQuery) ||
                            senderName.toLowerCase().contains(_searchQuery));

                    bool showDateDivider = false;
                    if (ts != null) {
                      if (index == docs.length - 1) {
                        showDateDivider = true;
                      } else {
                        final olderData =
                            docs[index + 1].data() as Map<String, dynamic>;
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
                          replySender =
                              (target['senderName'] ?? 'Anonim').toString();
                          replyText = (target['text'] ?? '').toString();
                        }
                      }
                    }

                    final reactions = (data['reactions'] is Map)
                        ? Map<String, dynamic>.from(data['reactions'] as Map)
                        : const <String, dynamic>{};

                    final key = _messageKeys.putIfAbsent(
                      msg.id,
                      () => GlobalKey(),
                    );

                    return Column(
                      key: key,
                      children: [
                        if (showDateDivider && ts != null)
                          ChatDateDivider(date: ts),
                        ChatMessageBubble(
                          messageId: msg.id,
                          text: text,
                          timestamp: ts,
                          isMe: isMe,
                          isEdited: data['isEdited'] == true,
                          showSenderHeader: !isMe,
                          senderName: senderName,
                          senderPhotoUrl: (data['senderPhotoUrl'] ?? '').toString(),
                          onTapSenderAvatar: senderId.isNotEmpty
                              ? () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          PublicProfilePage(userId: senderId),
                                    ),
                                  )
                              : null,
                          replyToMessageId: replyId,
                          replySenderName: replySender,
                          replySnippet: replyText,
                          onTapReplyQuote: (replyId != null)
                              ? () => _scrollToMessage(replyId)
                              : null,
                          tagData: tagData,
                          reactions: reactions,
                          currentUserId: me.uid,
                          isHighlighted: isHighlighted,
                          onSwipeReply: () =>
                              _setReply(msg.id, senderName, text),
                          onLongPress: () => _showMessageOptions(
                            msg.id,
                            text,
                            senderName,
                            senderId,
                            isMe,
                            reactions,
                          ),
                          onReactEmoji: (emoji) =>
                              _chatService.toggleGlobalReaction(
                            msg.id,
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
            ),
          ),
          _buildInputContainer(),
        ],
      ),
    );
  }

  Widget _buildInputContainer() {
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
          if (_replyToId != null || _editingMessageId != null)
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
                              : 'Membalas $_replyToName',
                          style: NimexxTypography.caption(
                            color: NimexxColors.accentBright,
                          ),
                        ),
                        if (_replyToText != null && _replyToText!.isNotEmpty)
                          Text(
                            _replyToText!,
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
                    onPressed: () {
                      setState(() {
                        _editingMessageId = null;
                        _replyToId = null;
                        _replyToName = null;
                        _replyToText = null;
                      });
                    },
                  ),
                ],
              ),
            ),
          if (_selectedTag != null)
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
                      '${_selectedTag!['seriesTitle'] ?? 'Anime'}${_selectedTag!['episodeTitle'] != null ? ' • ${_selectedTag!['episodeTitle']}' : ''}',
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
                    onPressed: () => setState(() => _selectedTag = null),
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
                    hintText: 'Kirim pesan ke semua...',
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
  }
}
