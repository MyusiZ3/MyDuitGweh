import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../models/wallet_model.dart';
import '../../utils/app_theme.dart';
import '../../utils/wallet_icon_catalog.dart';

/// Unified wallet icon renderer used across Home, Wallet, Colab, Profile, and Sheets.
/// When [iconKey] is null/empty or not found in [WalletIconCatalog], it renders
/// the exact default wallet icon based on [walletType] / [debtType].
class WalletIconAvatar extends StatelessWidget {
  final String? iconKey;
  final String walletType;
  final String? debtType;
  final double size;
  final double? borderRadius;

  const WalletIconAvatar({
    super.key,
    required this.iconKey,
    this.walletType = 'personal',
    this.debtType,
    this.size = 40,
    this.borderRadius,
  });

  factory WalletIconAvatar.fromWallet(
    WalletModel wallet, {
    Key? key,
    double size = 40,
    double? borderRadius,
  }) {
    return WalletIconAvatar(
      key: key,
      iconKey: wallet.iconKey,
      walletType: wallet.type,
      debtType: wallet.debtType,
      size: size,
      borderRadius: borderRadius,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final option = WalletIconCatalog.findById(iconKey);
    final radius = borderRadius ?? (size / 2);

    if (option != null) {
      if (option.isImage) {
        final cachePx = (size * 2.5).round();
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: isDark
                  ? Colors.white.withOpacity(0.10)
                  : Colors.black.withOpacity(0.08),
              width: 0.7,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: Image.asset(
              option.assetPath!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: cachePx,
              cacheHeight: cachePx,
              errorBuilder: (_, __, ___) => _buildDefault(isDark, radius),
            ),
          ),
        );
      }

      if (option.iconData != null) {
        final accent = option.accentColor ??
            (isDark ? AppColors.textPrimaryDark : AppColors.textPrimary);
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: accent.withOpacity(isDark ? 0.16 : 0.12),
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Center(
            child: Icon(
              option.iconData,
              color: accent,
              size: size * 0.46,
            ),
          ),
        );
      }
    }

    return _buildDefault(isDark, radius);
  }

  Widget _buildDefault(bool isDark, double radius) {
    final monoBg =
        isDark ? AppColors.surfaceVariantDark : const Color(0xFFF4F4F5);
    final monoColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;

    Color iconBg = monoBg;
    Color iconColor = monoColor;
    IconData iconData;
    double iconScale = 0.44;

    if (walletType == 'debt') {
      iconData = CupertinoIcons.doc_text_fill;
      iconColor = debtType == 'payable'
          ? (isDark ? AppColors.expense : const Color(0xFFDC2626))
          : (isDark ? AppColors.income : const Color(0xFF059669));
      iconBg = iconColor.withOpacity(isDark ? 0.14 : 0.12);
    } else if (walletType == 'colab') {
      iconData = CupertinoIcons.person_2_fill;
      iconColor = isDark ? AppColors.pastelSky : const Color(0xFF0284C7);
      iconBg = iconColor.withOpacity(isDark ? 0.14 : 0.12);
    } else {
      iconData = Icons.account_balance_wallet_rounded;
      iconScale = 0.48;
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: iconBg,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Center(
        child: Icon(
          iconData,
          color: iconColor,
          size: size * iconScale,
        ),
      ),
    );
  }
}
