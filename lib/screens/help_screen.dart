import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:url_launcher/url_launcher.dart';
import '../utils/app_theme.dart';

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  Future<void> _sendSupportEmail(BuildContext context) async {
    final Uri emailUri = Uri(
      scheme: 'mailto',
      path: 'support.myduitgweh@gmail.com',
      queryParameters: {
        'subject': 'Bantuan & Dukungan MyDuitGweh',
      },
    );

    try {
      final launched =
          await launchUrl(emailUri, mode: LaunchMode.externalApplication);
      if (!launched) {
        await launchUrl(emailUri);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal membuka aplikasi email: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final surface = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    final guides = [
      (
        title: 'Cara Menambahkan Transaksi',
        desc:
            'Ketuk tombol Tambah atau scan struk. Pilih jenis transaksi (Pengeluaran, Pemasukan, atau Transfer), masukkan nominal dan kategori, lalu simpan.',
        icon: CupertinoIcons.plus_circle_fill,
        color: isDark ? AppColors.pastelLime : const Color(0xFF4F46E5),
      ),
      (
        title: 'Scan Struk Otomatis (AI)',
        desc:
            'Gunakan tombol Scan untuk memfoto struk belanja. Teknologi OCR AI otomatis mendeteksi nominal total dan kategori transaksi.',
        icon: CupertinoIcons.viewfinder,
        color: isDark ? AppColors.pastelLavender : const Color(0xFF5E54C8),
      ),
      (
        title: 'Dompet Bersama & Kolaborasi',
        desc:
            'Buat atau gabung dompet kolaborasi untuk mencatat transaksi secara transparan bersama pasangan, keluarga, atau tim.',
        icon: CupertinoIcons.person_2_fill,
        color: isDark ? AppColors.pastelSky : const Color(0xFF0284C7),
      ),
      (
        title: 'Kode Undangan 6-Digit',
        desc:
            'Buka kartu dompet bersama di tab Collab, salin kode unik 6-digit, lalu bagikan kepada anggota yang ingin diundang.',
        icon: CupertinoIcons.ticket_fill,
        color: isDark ? AppColors.pastelAmber : const Color(0xFFD97706),
      ),
      (
        title: 'Kunci Sidik Jari / Wajah',
        desc:
            'Aktifkan opsi Biometrik di menu Profil untuk mengamankan akses aplikasi MyDuitGweh.',
        icon: CupertinoIcons.lock_shield_fill,
        color: isDark ? AppColors.pastelMint : const Color(0xFF059669),
      ),
    ];

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        centerTitle: true,
        title: Text(
          'Bantuan & Dukungan',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 17,
            letterSpacing: -0.4,
            color: textPrimary,
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(CupertinoIcons.back, color: textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Hero Banner (Rich Soft Lavender matching Home & Report AI)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFF5E54C8),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: const BoxDecoration(
                      color: AppColors.pastelLime,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      CupertinoIcons.question_circle_fill,
                      color: AppColors.textOnPastel,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Pusat Bantuan',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Panduan ringkas penggunaan fitur MyDuitGweh.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Colors.white.withOpacity(0.88),
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),

            // Section Title
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 10),
              child: Text(
                'PANDUAN FITUR',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                  color: textSecondary,
                ),
              ),
            ),

            // Grouped Guide List (plain icons, no icon boxes)
            Container(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: borderColor, width: 0.8),
              ),
              child: Column(
                children: List.generate(guides.length, (i) {
                  final item = guides[i];
                  return Column(
                    children: [
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: 0.8,
                          indent: 48,
                          endIndent: 16,
                          color: borderColor,
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Icon(
                                item.icon,
                                color: item.color,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14.5,
                                      letterSpacing: -0.2,
                                      color: textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    item.desc,
                                    style: TextStyle(
                                      color: textSecondary,
                                      fontSize: 12.5,
                                      height: 1.45,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                }),
              ),
            ),

            const SizedBox(height: 20),

            // Support Contact Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: borderColor, width: 0.8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        CupertinoIcons.mail_solid,
                        color: isDark
                            ? AppColors.pastelSky
                            : const Color(0xFF0284C7),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Butuh Bantuan Lebih Lanjut?',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Tim dukungan kami siap membantu kendala teknis atau pertanyaan terkait akunmu.',
                    style: TextStyle(
                      fontSize: 13,
                      color: textSecondary,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: () => _sendSupportEmail(context),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isDark
                            ? AppColors.pastelLime
                            : AppColors.textPrimary,
                        foregroundColor:
                            isDark ? AppColors.textOnPastel : Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'Kirim Email ke Support',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}
