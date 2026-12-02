import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../pages/anime_detail_page.dart';
import '../../pages/episode_page.dart';
import '../../service/watch_party_service.dart';
import '../../theme/nimexx_theme.dart';
import '../user_avatar_widget.dart';

const List<String> kChatQuickReactions = ['👍', '❤️', '😂', '😮', '🔥'];

String formatChatDateLabel(DateTime date) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final target = DateTime(date.year, date.month, date.day);
  final diff = today.difference(target).inDays;
  if (diff == 0) return 'Hari Ini';
  if (diff == 1) return 'Kemarin';
  return DateFormat('d MMM yyyy', 'id_ID').format(date);
}

bool isSameCalendarDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

class ChatDateDivider extends StatelessWidget {
  final DateTime date;
  const ChatDateDivider({super.key, required this.date});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: NimexxColors.surface,
            borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
            border: Border.all(color: NimexxColors.borderSubtle),
          ),
          child: Text(
            formatChatDateLabel(date),
            style: NimexxTypography.caption(color: NimexxColors.textSecondary),
          ),
        ),
      ),
    );
  }
}

/// Lightweight Obsidian Cinema chat bubble shared across Private & Global chat.
/// Avoids IntrinsicWidth overhead and performs O(1) reply resolution.
class ChatMessageBubble extends StatelessWidget {
  final String messageId;
  final String text;
  final DateTime? timestamp;
  final bool isMe;
  final bool isEdited;
  final bool showSenderHeader;
  final String senderName;
  final String? senderPhotoUrl;
  final VoidCallback? onTapSenderAvatar;
  final String? replyToMessageId;
  final String? replySenderName;
  final String? replySnippet;
  final VoidCallback? onTapReplyQuote;
  final Map<String, dynamic>? tagData;
  final Map<String, dynamic> reactions;
  final String? currentUserId;
  final bool? isReadByPeer;
  final bool isHighlighted;
  final VoidCallback onSwipeReply;
  final VoidCallback onLongPress;
  final ValueChanged<String> onReactEmoji;

  const ChatMessageBubble({
    super.key,
    required this.messageId,
    required this.text,
    required this.timestamp,
    required this.isMe,
    this.isEdited = false,
    this.showSenderHeader = false,
    this.senderName = '',
    this.senderPhotoUrl,
    this.onTapSenderAvatar,
    this.replyToMessageId,
    this.replySenderName,
    this.replySnippet,
    this.onTapReplyQuote,
    this.tagData,
    this.reactions = const {},
    this.currentUserId,
    this.isReadByPeer,
    this.isHighlighted = false,
    required this.onSwipeReply,
    required this.onLongPress,
    required this.onReactEmoji,
  });

  @override
  Widget build(BuildContext context) {
    final maxBubbleWidth = MediaQuery.of(context).size.width * 0.76;
    final formattedTime =
        timestamp != null ? DateFormat('HH:mm').format(timestamp!) : 'Mengirim';

    final reactionCounts = <String, int>{};
    reactions.forEach((_, emoji) {
      final key = emoji?.toString() ?? '';
      if (key.isNotEmpty) {
        reactionCounts[key] = (reactionCounts[key] ?? 0) + 1;
      }
    });

    final bubbleColor = isMe
        ? NimexxColors.accent
        : (isHighlighted
            ? const Color(0xFF252A3C)
            : NimexxColors.surfaceElevated);

    return Dismissible(
      key: ValueKey('swipe_$messageId'),
      direction: DismissDirection.startToEnd,
      confirmDismiss: (_) async {
        onSwipeReply();
        return false;
      },
      background: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 16),
        child: const Icon(
          Icons.reply_rounded,
          color: NimexxColors.accentBright,
          size: 20,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          mainAxisAlignment:
              isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (!isMe && showSenderHeader) ...[
              GestureDetector(
                onTap: onTapSenderAvatar,
                child: UserAvatarWidget(
                  photoUrl: senderPhotoUrl,
                  displayName: senderName.isNotEmpty ? senderName : 'Anonim',
                  radius: 16,
                ),
              ),
              const SizedBox(width: 8),
            ],
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxBubbleWidth),
              child: Column(
                crossAxisAlignment:
                    isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onLongPress: onLongPress,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: bubbleColor,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(14),
                          topRight: const Radius.circular(14),
                          bottomLeft: Radius.circular(isMe ? 14 : 4),
                          bottomRight: Radius.circular(isMe ? 4 : 14),
                        ),
                        border: isMe
                            ? null
                            : Border.all(
                                color: isHighlighted
                                    ? NimexxColors.accentBright
                                    : NimexxColors.borderSubtle,
                              ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!isMe &&
                              showSenderHeader &&
                              senderName.isNotEmpty) ...[
                            GestureDetector(
                              onTap: onTapSenderAvatar,
                              child: Text(
                                senderName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NimexxTypography.caption(
                                  color: NimexxColors.accentBright,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                          ],
                          if (replyToMessageId != null &&
                              replyToMessageId!.isNotEmpty)
                            _buildReplyPreview(context),
                          if (tagData != null) _buildAnimeTagCard(context),
                          if (text.isNotEmpty) ...[
                            if (tagData != null) const SizedBox(height: 6),
                            Text(
                              text,
                              style: NimexxTypography.body(
                                color: Colors.white,
                              ).copyWith(height: 1.38),
                            ),
                          ],
                          const SizedBox(height: 4),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (isEdited) ...[
                                Text(
                                  'Diedit · ',
                                  style: NimexxTypography.caption(
                                    color: isMe
                                        ? Colors.white70
                                        : NimexxColors.textMuted,
                                  ),
                                ),
                              ],
                              Text(
                                formattedTime,
                                style: NimexxTypography.caption(
                                  color: isMe
                                      ? Colors.white70
                                      : NimexxColors.textMuted,
                                ),
                              ),
                              if (isMe && isReadByPeer != null) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  isReadByPeer!
                                      ? Icons.done_all_rounded
                                      : Icons.done_rounded,
                                  size: 13,
                                  color: isReadByPeer!
                                      ? const Color(0xFF93C5FD)
                                      : Colors.white60,
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (reactionCounts.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: reactionCounts.entries.map((entry) {
                        final selectedByMe =
                            currentUserId != null &&
                            reactions[currentUserId] == entry.key;
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => onReactEmoji(entry.key),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: selectedByMe
                                  ? NimexxColors.accentSoft
                                  : NimexxColors.surface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: selectedByMe
                                    ? NimexxColors.accentBorder
                                    : NimexxColors.borderSubtle,
                              ),
                            ),
                            child: Text(
                              '${entry.key} ${entry.value}',
                              style: const TextStyle(
                                color: NimexxColors.textPrimary,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReplyPreview(BuildContext context) {
    final name = (replySenderName ?? '').isNotEmpty
        ? replySenderName!
        : 'Membalas pesan';
    final snippet =
        (replySnippet ?? '').isNotEmpty ? replySnippet! : 'Tag anime / pesan';

    return GestureDetector(
      onTap: onTapReplyQuote,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.24),
          borderRadius: BorderRadius.circular(8),
          border: Border(
            left: BorderSide(
              color: isMe ? Colors.white70 : NimexxColors.accentBright,
              width: 3,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NimexxTypography.caption(
                color: isMe ? Colors.white : NimexxColors.accentBright,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              snippet,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NimexxTypography.caption(
                color: isMe ? Colors.white70 : NimexxColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnimeTagCard(BuildContext context) {
    final data = tagData!;
    final type = (data['type'] ?? '').toString();
    final partyCode = (data['partyCode'] ?? '').toString().trim();
    final thumb = (data['seriesThumb'] ?? '').toString();
    final episodeTitle = (data['episodeTitle'] ?? '').toString();
    final seriesTitle = (data['seriesTitle'] ?? '').toString();
    final episodeEndpoint = data['episodeEndpoint']?.toString();
    final seriesEndpoint = data['seriesEndpoint']?.toString();

    if (type == 'watch_party' && partyCode.isNotEmpty) {
      return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: NimexxColors.surface,
          borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
          border: Border.all(color: NimexxColors.accentBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: NimexxColors.accentSoft,
                borderRadius: BorderRadius.circular(NimexxTokens.radiusSm),
              ),
              child: const Icon(
                Icons.live_tv_rounded,
                color: NimexxColors.accentBright,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Nobar · Kode $partyCode',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NimexxTypography.caption(
                      color: NimexxColors.accentBright,
                    ).copyWith(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    seriesTitle.isNotEmpty ? seriesTitle : 'Nonton Bareng',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NimexxTypography.subtitle().copyWith(fontSize: 13),
                  ),
                  if (episodeTitle.isNotEmpty)
                    Text(
                      episodeTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NimexxTypography.caption(
                        color: NimexxColors.textMuted,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () async {
                final joined = await WatchPartyService.instance.joinRoom(partyCode);
                if (!context.mounted) return;
                if (joined != null && joined.episodeId.isNotEmpty) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => EpisodePage(
                        endpoint: joined.episodeId,
                        episodeTitle: joined.episodeTitle,
                        animeTitle: joined.animeTitle,
                        thumbUrl: thumb,
                        animeEndpoint: joined.animeEndpoint,
                      ),
                    ),
                  );
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Room Nobar $partyCode sudah berakhir.'),
                    ),
                  );
                }
              },
              style: TextButton.styleFrom(
                backgroundColor: NimexxColors.accent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: const Size(54, 32),
              ),
              child: const Text('Gabung', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      );
    }

    return GestureDetector(
      onTap: () {
        if (episodeEndpoint != null && episodeEndpoint.isNotEmpty) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => EpisodePage(
                endpoint: episodeEndpoint,
                episodeTitle: episodeTitle,
                animeTitle: seriesTitle,
                thumbUrl: thumb,
                animeEndpoint: seriesEndpoint,
              ),
            ),
          );
        } else if (seriesEndpoint != null && seriesEndpoint.isNotEmpty) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => AnimeDetailPage(
                endpoint: seriesEndpoint,
                title: seriesTitle,
              ),
            ),
          );
        }
      },
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: NimexxColors.surface,
          borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
          border: Border.all(color: NimexxColors.borderSubtle),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(NimexxTokens.radiusXs),
              child: thumb.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: thumb,
                      width: 44,
                      height: 58,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => Container(
                        width: 44,
                        height: 58,
                        color: NimexxColors.surfaceElevated,
                      ),
                    )
                  : Container(
                      width: 44,
                      height: 58,
                      color: NimexxColors.surfaceElevated,
                    ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (episodeTitle.isNotEmpty)
                    Text(
                      episodeTitle.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NimexxTypography.caption(
                        color: NimexxColors.accentBright,
                      ),
                    ),
                  Text(
                    seriesTitle.isNotEmpty ? seriesTitle : 'Anime',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NimexxTypography.subtitle().copyWith(fontSize: 13),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Ketuk untuk buka',
                    style: NimexxTypography.caption(
                      color: NimexxColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
