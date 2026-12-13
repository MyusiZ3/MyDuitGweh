import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import '../../models/wallet_model.dart';
import '../../utils/app_theme.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/tone_dictionary.dart';
import '../../screens/main_nav.dart';

class HomeWalletList extends StatelessWidget {
  final List<WalletModel> wallets;
  final bool isBalanceVisible;

  const HomeWalletList({
    super.key,
    required this.wallets,
    this.isBalanceVisible = true,
  });

  @override
  Widget build(BuildContext context) {
    if (wallets.isEmpty) return const SizedBox.shrink();

    return ShaderMask(
      shaderCallback: (Rect bounds) {
        return const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: [0.0, 0.05, 0.95, 1.0],
        ).createShader(bounds);
      },
      blendMode: BlendMode.dstIn,
      child: SizedBox(
        height: 136,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          itemCount: wallets.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return _buildAddWalletButton(context);
            }

            final w = wallets[index - 1];
            return _buildWalletCard(context, w);
          },
        ),
      ),
    );
  }

  Widget _buildWalletCard(BuildContext context, WalletModel w) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final cardBg = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final iconBg =
        isDark ? AppColors.surfaceVariantDark : const Color(0xFFF4F4F5);
    final iconColor = _getWalletIconColor(w, isDark);
    final badgeBg =
        isDark ? AppColors.surfaceVariantDark : const Color(0xFFF4F4F5);
    final badgeTextColor =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    final subTextColor =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final mainTextColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;

    final String typeLabel = _getWalletTypeLabel(w);

    return _AnimatedActionCard(
      onTap: () => MainNav.of(context)?.setTab(1),
      child: Container(
        width: 160,
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: borderColor,
            width: 0.8,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: iconBg,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: _buildIconWidget(w.type, iconColor),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Text(
                      typeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: badgeTextColor,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  w.walletName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: subTextColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    isBalanceVisible
                        ? CurrencyFormatter.formatCurrency(w.balance)
                        : '••••••••',
                    style: TextStyle(
                      color: mainTextColor,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: isBalanceVisible ? -0.5 : 2,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Color _getWalletIconColor(WalletModel w, bool isDark) {
    if (!isDark) return AppColors.textSecondary;
    if (w.isColab) return AppColors.pastelSky;
    if (w.isDebt) return AppColors.pastelCoral;
    switch (w.type) {
      case 'bank':
        return AppColors.pastelLavender;
      case 'cash':
        return AppColors.pastelMint;
      case 'e-wallet':
        return AppColors.pastelAmber;
      default:
        return AppColors.pastelLime;
    }
  }

  Widget _buildAddWalletButton(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final iconBg =
        isDark ? AppColors.surfaceVariantDark : const Color(0xFFF4F4F5);
    final iconColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;

    return _AnimatedActionCard(
      onTap: () => MainNav.of(context)?.setTab(1),
      child: Container(
        width: 96,
        margin: const EdgeInsets.only(right: 12),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: borderColor,
            width: 0.8,
          ),
        ),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: iconBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  CupertinoIcons.add,
                  color: iconColor,
                  size: 19,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                ToneManager.isEnglish ? 'New' : 'Baru',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isDark
                      ? AppColors.textSecondaryDark
                      : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _getWalletTypeLabel(WalletModel w) {
    final isEn = ToneManager.isEnglish;
    if (w.isColab) return isEn ? 'Shared' : 'Bersama';
    if (w.isDebt) return isEn ? 'Debt' : 'Hutang';
    switch (w.type) {
      case 'bank':
        return 'Bank';
      case 'cash':
        return isEn ? 'Cash' : 'Tunai';
      case 'e-wallet':
        return 'E-Wallet';
      default:
        return isEn ? 'Main' : 'Utama';
    }
  }

  Widget _buildIconWidget(String type, Color iconColor) {
    switch (type) {
      case 'colab':
        return Icon(
          CupertinoIcons.person_2_fill,
          size: 18,
          color: iconColor,
        );
      case 'cash':
        return Icon(
          CupertinoIcons.money_dollar_circle_fill,
          size: 18,
          color: iconColor,
        );
      case 'e-wallet':
        return Icon(
          CupertinoIcons.device_phone_portrait,
          size: 18,
          color: iconColor,
        );
      case 'debt':
        return Icon(
          CupertinoIcons.doc_text_fill,
          size: 18,
          color: iconColor,
        );
      default:
        return Icon(
          Icons.wallet_rounded,
          size: 19,
          color: iconColor,
        );
    }
  }
}

class CardSlotIcon extends StatelessWidget {
  final double size;
  final Color color;
  final double strokeWidth;

  const CardSlotIcon({
    super.key,
    this.size = 20,
    required this.color,
    this.strokeWidth = 1.8,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _CardSlotIconPainter(
        color: color,
        strokeWidth: strokeWidth,
      ),
    );
  }
}

class _CardSlotIconPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;

  _CardSlotIconPainter({
    required this.color,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final w = size.width;
    final h = size.height;

    // 1. Bottom slot line
    final slotY = h * 0.84;
    canvas.drawLine(
      Offset(w * 0.16, slotY),
      Offset(w * 0.84, slotY),
      paint,
    );

    // 2. Tilted card entering slot
    canvas.save();
    canvas.translate(w * 0.5, h * 0.44);
    canvas.rotate(-38 * 3.141592653589793 / 180);

    final cardW = w * 0.58;
    final cardH = h * 0.42;
    final cardRRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: cardW, height: cardH),
      Radius.circular(w * 0.09),
    );

    canvas.drawRRect(cardRRect, paint);

    // Magnetic strip line inside card
    final stripY = -cardH * 0.18;
    canvas.drawLine(
      Offset(-cardW * 0.36, stripY),
      Offset(cardW * 0.36, stripY),
      paint,
    );

    // Chip detail line inside card
    final detailY = cardH * 0.18;
    final detailPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth * 0.85
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(cardW * 0.04, detailY),
      Offset(cardW * 0.28, detailY),
      detailPaint,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CardSlotIconPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
  }
}

class _AnimatedActionCard extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _AnimatedActionCard({
    required this.child,
    required this.onTap,
  });

  @override
  State<_AnimatedActionCard> createState() => _AnimatedActionCardState();
}

class _AnimatedActionCardState extends State<_AnimatedActionCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 100));
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.96).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _controller.forward(),
      onTapUp: (_) => _controller.reverse(),
      onTapCancel: () => _controller.reverse(),
      onTap: () {
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      child: ScaleTransition(
        scale: _scaleAnimation,
        child: widget.child,
      ),
    );
  }
}

