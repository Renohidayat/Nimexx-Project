import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../pages/global_chat_page.dart';
import '../theme/nimexx_theme.dart';
import 'common/nimexx_components.dart';
import 'user_avatar_widget.dart';

class GlobalChatPreview extends StatelessWidget {
  const GlobalChatPreview({super.key});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final horizontalPadding = width < 600 ? 16.0 : 100.0;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NimexxSectionHeader(
            title: 'Obrolan Global',
            badgeText: 'LIVE',
            badgeColor: NimexxColors.accentBright,
            actionLabel: 'Gabung',
            onActionTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const GlobalChatPage()),
              );
            },
          ),
          const SizedBox(height: 12),
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('global_chat')
                .orderBy('timestamp', descending: true)
                .limit(2)
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return _buildEmptyBox('Memuat obrolan...');
              }

              if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                return _buildEmptyBox('Belum ada obrolan saat ini.');
              }

              final messages = snapshot.data!.docs;

              return NimexxAnimatedPress(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const GlobalChatPage()),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: NimexxColors.surface,
                    borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
                    border: Border.all(color: NimexxColors.borderSubtle),
                  ),
                  child: Column(
                    children: messages.map((doc) {
                      final data = doc.data() as Map<String, dynamic>;
                      final name = (data['senderName'] ?? 'Anonim').toString();
                      final text = (data['text'] ?? '').toString();
                      final photoUrl = (data['senderPhotoUrl'] ?? '').toString();
                      final hasTag = data['tagData'] != null;

                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            UserAvatarWidget(
                              photoUrl: photoUrl,
                              displayName: name,
                              radius: 12,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              name,
                              style: NimexxTypography.caption(
                                color: _nameColor(name),
                              ).copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: hasTag && text.isEmpty
                                  ? Row(
                                      children: [
                                        const Icon(
                                          Icons.movie_creation_rounded,
                                          color: NimexxColors.accentBright,
                                          size: 13,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Melampirkan Anime',
                                          style: NimexxTypography.caption(
                                            color: NimexxColors.textMuted,
                                          ).copyWith(fontStyle: FontStyle.italic),
                                        ),
                                      ],
                                    )
                                  : Text(
                                      text,
                                      style: NimexxTypography.caption(
                                        color: NimexxColors.textSecondary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyBox(String msg) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      decoration: BoxDecoration(
        color: NimexxColors.surface,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        border: Border.all(color: NimexxColors.borderSubtle),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.forum_outlined,
            color: NimexxColors.textMuted,
            size: 20,
          ),
          const SizedBox(width: 12),
          Text(
            msg,
            style: NimexxTypography.caption(color: NimexxColors.textSecondary),
          ),
        ],
      ),
    );
  }

  static Color _nameColor(String name) {
    const colors = [
      Color(0xFF60A5FA),
      Color(0xFF34D399),
      Color(0xFFFBBF24),
      Color(0xFFF87171),
      Color(0xFFA78BFA),
      Color(0xFF38BDF8),
    ];
    final hash = name.codeUnits.fold(0, (prev, c) => prev + c);
    return colors[hash % colors.length];
  }
}
