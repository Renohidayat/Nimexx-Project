import 'package:flutter/material.dart';
import '../theme/nimexx_theme.dart';

class FooterWidget extends StatelessWidget {
  const FooterWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final isMobile = constraints.maxWidth < 600;

            return Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: NimexxColors.surface,
                border: Border(
                  top: BorderSide(color: NimexxColors.borderSubtle),
                ),
              ),
              padding: EdgeInsets.symmetric(
                horizontal: isMobile ? 16 : 24,
                vertical: isMobile ? 20 : 40,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: isMobile
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: _buildFooterContent(isMobile: true),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: _buildFooterContent(isMobile: false),
                        ),
                ),
              ),
            );
          },
        ),
        Container(
          color: NimexxColors.canvasDeep,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          width: double.infinity,
          child: Text(
            'Hak cipta dilindungi. Nimexx Anime Streaming.',
            style: NimexxTypography.caption(color: NimexxColors.textMuted),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  List<Widget> _buildFooterContent({required bool isMobile}) {
    final sections = [
      {
        'title': 'Tentang Nimexx',
        'content':
            'Streaming Anime Subtitle Indonesia hingga resolusi 1080p dengan pemutar bawaan yang ringan.',
      },
      {
        'title': 'Tips Menonton',
        'content':
            'Simpan anime favorit ke Koleksi agar mendapat pembaruan episode lebih cepat.',
      },
      {
        'title': 'Informasi',
        'content':
            'Gunakan fitur Obrolan atau Laporkan kendala jika menemukan stream bermasalah.',
      },
    ];

    if (isMobile) {
      return sections
          .map(
            (section) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: _footerSection(
                title: section['title']!,
                content: section['content']!,
              ),
            ),
          )
          .toList();
    }

    return sections.map((section) {
      return Flexible(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _footerSection(
            title: section['title']!,
            content: section['content']!,
          ),
        ),
      );
    }).toList();
  }

  Widget _footerSection({required String title, required String content}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: NimexxTypography.subtitle(),
        ),
        const SizedBox(height: 6),
        Container(
          height: 2,
          width: 44,
          decoration: BoxDecoration(
            color: NimexxColors.accentBright,
            borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          content,
          style: NimexxTypography.body(color: NimexxColors.textSecondary)
              .copyWith(fontSize: 13),
        ),
      ],
    );
  }
}
