import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../utils/app_theme.dart';
import '../services/update_service.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final skyAccent = isDark ? AppColors.pastelSky : const Color(0xFF0284C7);
    final lavenderAccent =
        isDark ? AppColors.pastelLavender : const Color(0xFF5E54C8);
    final amberAccent =
        isDark ? AppColors.pastelAmber : const Color(0xFFD97706);
    final mintAccent = isDark ? AppColors.pastelMint : const Color(0xFF059669);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          'Tentang Aplikasi',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 17,
            letterSpacing: -0.4,
            color: textPrimary,
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(CupertinoIcons.back, color: textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 14.0),
        child: Column(
          children: [
            // TOP ROW: Brand Card & Version Card
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 5,
                    child: _buildBentoCard(
                      context,
                      color: const Color(0xFF5E54C8),
                      showBorder: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: const BoxDecoration(
                              color: AppColors.pastelLime,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              CupertinoIcons.creditcard_fill,
                              color: AppColors.textOnPastel,
                              size: 22,
                            ),
                          ),
                          const SizedBox(height: 18),
                          const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'MyDuitGweh',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                letterSpacing: -0.5,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Smart Tracker',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withOpacity(0.84),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 4,
                    child: _buildBentoCard(
                      context,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: skyAccent.withOpacity(isDark ? 0.14 : 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              CupertinoIcons.rocket_fill,
                              color: skyAccent,
                              size: 21,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Versi',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          FutureBuilder<PackageInfo>(
                            future: PackageInfo.fromPlatform(),
                            builder: (context, snapshot) {
                              final version = snapshot.data?.version ?? '1.0.0';
                              return Column(
                                children: [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      'v$version',
                                      style: TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w800,
                                        color: textPrimary,
                                        letterSpacing: -0.4,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures()
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  InkWell(
                                    onTap: () =>
                                        UpdateService.checkUpdateManual(context),
                                    borderRadius: BorderRadius.circular(100),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 11, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? AppColors.pastelLime
                                            : AppColors.textPrimary,
                                        borderRadius:
                                            BorderRadius.circular(100),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            CupertinoIcons.refresh,
                                            size: 12,
                                            color: isDark
                                                ? AppColors.textOnPastel
                                                : Colors.white,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Cek Update',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: isDark
                                                  ? AppColors.textOnPastel
                                                  : Colors.white,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Mission Card
            _buildBentoCard(
              context,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(CupertinoIcons.compass_fill,
                          color: lavenderAccent, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        'Misi Kami',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                          color: textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Membantu mengelola keuangan secara bijak, memantau cashflow harian dengan cermat, serta mencapai tujuan finansial lewat pengalaman aplikasi yang bersih dan cepat.',
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.5,
                      color: textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // What's New Card
            _buildBentoCard(
              context,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(CupertinoIcons.sparkles,
                          color: amberAccent, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        'Fitur & Pembaharuan Terbaru',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                          color: textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _buildChangelogItem(
                    context,
                    dotColor: lavenderAccent,
                    title: 'Archen AI Financial Assistant',
                    desc:
                        'Analisis transaksi otomatis dan saran penghematan pintar.',
                  ),
                  const SizedBox(height: 10),
                  _buildChangelogItem(
                    context,
                    dotColor: skyAccent,
                    title: 'Scan Struk OCR Instan',
                    desc:
                        'Foto nota belanja dan catat pengeluaran tanpa mengetik manual.',
                  ),
                  const SizedBox(height: 10),
                  _buildChangelogItem(
                    context,
                    dotColor: mintAccent,
                    title: 'Desain Neutral Zinc & Neo-Pastel',
                    desc:
                        'Tampilan bersih dengan dukungan Dark & Light Mode serta optimasi performa.',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // BOTTOM ROW: Developer & Tech Stack
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _buildBentoCard(
                      context,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color:
                                  skyAccent.withOpacity(isDark ? 0.14 : 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(CupertinoIcons.person_fill,
                                color: skyAccent, size: 18),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Pengembang',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Muhamad Sidik\n(Arch)',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: textPrimary,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildBentoCard(
                      context,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color:
                                  mintAccent.withOpacity(isDark ? 0.14 : 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(CupertinoIcons.layers_alt_fill,
                                color: mintAccent, size: 18),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Teknologi',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Flutter, Firebase\n& Google AI',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: textPrimary,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.copyright_rounded,
                        size: 13, color: textSecondary),
                    const SizedBox(width: 4),
                    Text(
                      '2026 MyDuitGweh | Arch Studio',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Hak Cipta Dilindungi Undang-Undang',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: textSecondary.withOpacity(0.75),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Widget _buildBentoCard(
    BuildContext context, {
    required Widget child,
    Color? color,
    bool showBorder = true,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: color ?? (isDark ? AppColors.surfaceDark : AppColors.surface),
        borderRadius: BorderRadius.circular(20),
        border:
            showBorder ? Border.all(color: borderColor, width: 0.8) : null,
      ),
      child: child,
    );
  }

  Widget _buildChangelogItem(
    BuildContext context, {
    required Color dotColor,
    required String title,
    required String desc,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 6),
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: dotColor,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                desc,
                style: TextStyle(
                  fontSize: 12.5,
                  color: textSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
