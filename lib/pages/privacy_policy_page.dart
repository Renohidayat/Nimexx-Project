import 'package:flutter/material.dart';
import '../theme/nimexx_theme.dart';
import '../widgets/common/nimexx_components.dart';

class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NimexxColors.canvas,
      appBar: AppBar(
        backgroundColor: NimexxColors.surface,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.all(6),
          child: NimexxIconButton(
            icon: Icons.arrow_back_rounded,
            tooltip: 'Kembali',
            backgroundColor: NimexxColors.surfaceElevated,
            onTap: () => Navigator.pop(context),
          ),
        ),
        title: Text(
          'Kebijakan Privasi',
          style: NimexxTypography.title().copyWith(fontSize: 18),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: NimexxColors.borderSubtle),
        ),
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.all(NimexxTokens.spaceBase),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(NimexxTokens.spaceLg),
                  decoration: BoxDecoration(
                    color: NimexxColors.surface,
                    borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
                    border: Border.all(color: NimexxColors.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: NimexxColors.accentSoft,
                          borderRadius:
                              BorderRadius.circular(NimexxTokens.radiusXs),
                        ),
                        child: Text(
                          'DOKUMEN RESMI NIMEXX',
                          style: NimexxTypography.caption(
                            color: NimexxColors.accentBright,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Perlindungan Privasi Pengguna',
                        style: NimexxTypography.headline(),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Nimexx berkomitmen melindungi privasi Anda. Dokumen ini menjelaskan bagaimana informasi pribadi dikumpulkan, digunakan, dan dijaga keamanannya di aplikasi mobile dan web.',
                        style: NimexxTypography.body(
                          color: NimexxColors.textSecondary,
                        ).copyWith(height: 1.6),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: NimexxTokens.spaceLg),
                _buildPolicySection(
                  '1. Ruang Lingkup',
                  [
                    'Aplikasi Flutter Nimexx (Android/iOS).',
                    'Situs web Nimexx dan subdomain terkait.',
                    'Seluruh fitur termasuk streaming anime, komentar, notifikasi, komunitas, dan panel admin.',
                  ],
                ),
                _buildPolicySection(
                  '2. Data yang Kami Kumpulkan',
                  [
                    'Data Akun: Email, nama pengguna, dan foto profil opsional.',
                    'Data Aktivitas: Riwayat tonton, daftar favorit anime, komentar, dan pencarian.',
                    'Data Teknis: Alamat IP, tipe perangkat, dan versi aplikasi.',
                  ],
                ),
                _buildPolicySection(
                  '3. Keamanan Data',
                  [
                    'Enkripsi data saat transit menggunakan SSL/TLS.',
                    'Aturan akses Firebase Firestore yang terverifikasi.',
                    'Autentikasi aman berbasis OAuth 2.0 Google.',
                  ],
                ),
                _buildPolicySection(
                  '4. Panel Admin & Moderasi',
                  [
                    'Moderasi komentar dan balasan untuk menjaga kenyamanan komunitas.',
                    'Manajemen akses akun (pemblokiran atau pemulihan akun).',
                    'Ringkasan statistik agregat dan laporan konten.',
                  ],
                  note: 'Admin tidak pernah memiliki akses untuk melihat kata sandi akun Anda.',
                ),
                _buildPolicySection(
                  '5. Persetujuan Pengguna',
                  [
                    'Penyimpanan riwayat tonton hingga 1 tahun untuk sinkronisasi perangkat.',
                    'Pemrosesan komentar dan notifikasi pembaruan episode.',
                    'Penyimpanan preferensi pemutar video dan cache lokal.',
                  ],
                ),
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: NimexxTokens.spaceBase),
                  padding: const EdgeInsets.all(NimexxTokens.spaceBase),
                  decoration: BoxDecoration(
                    color: NimexxColors.accentSoft,
                    borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
                    border: Border.all(color: NimexxColors.accentBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.verified_user_outlined,
                            color: NimexxColors.accentBright,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text('Hak Pengguna', style: NimexxTypography.subtitle()),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _bulletLine('Meminta penghapusan akun beserta data terkait.'),
                      _bulletLine('Meminta salinan data profil pribadi.'),
                      _bulletLine('Menonaktifkan atau menghapus riwayat tonton.'),
                      const SizedBox(height: 10),
                      RichText(
                        text: TextSpan(
                          text: 'Permohonan resmi dapat dikirim ke ',
                          style: NimexxTypography.body(
                            color: NimexxColors.textSecondary,
                          ),
                          children: [
                            TextSpan(
                              text: 'nimexx45@gmail.com',
                              style: NimexxTypography.label(
                                color: NimexxColors.accentBright,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                _buildPolicySection(
                  '6. Layanan Teknologi',
                  [
                    'Layanan API Katalog: Untuk daftar anime dan metadata episode.',
                    'Firebase: Untuk autentikasi pengguna dan penyimpanan sinkronisasi.',
                    'Cloud Functions: Untuk pengiriman notifikasi episode dan interaksi.',
                  ],
                ),
                _buildPolicySection(
                  '7. Perubahan Kebijakan',
                  [
                    'Pemberitahuan langsung melalui notifikasi di dalam aplikasi.',
                    'Pembaruan tanggal berlaku di halaman ini.',
                    'Pemberitahuan melalui email untuk perubahan kebijakan besar.',
                  ],
                ),
                const Divider(color: NimexxColors.borderSubtle, height: 24),
                Text(
                  'Versi 1.0 - Berlaku efektif sejak 1 Juli 2025',
                  style: NimexxTypography.caption(color: NimexxColors.textMuted),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPolicySection(String title, List<String> bullets, {String? note}) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: NimexxTokens.spaceBase),
      padding: const EdgeInsets.all(NimexxTokens.spaceBase),
      decoration: BoxDecoration(
        color: NimexxColors.surface,
        borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
        border: Border.all(color: NimexxColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: NimexxTypography.subtitle()),
          const SizedBox(height: 10),
          ...bullets.map(_bulletLine),
          if (note != null) ...[
            const SizedBox(height: 6),
            Text(
              note,
              style: NimexxTypography.caption(
                color: NimexxColors.textMuted,
              ).copyWith(fontStyle: FontStyle.italic),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bulletLine(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 5,
            height: 5,
            margin: const EdgeInsets.only(top: 7, right: 10),
            decoration: const BoxDecoration(
              color: NimexxColors.accentBright,
              shape: BoxShape.circle,
            ),
          ),
          Expanded(
            child: Text(
              text,
              style: NimexxTypography.body(color: NimexxColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
