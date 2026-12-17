import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import '../../models/wallet_model.dart';
import '../../utils/app_theme.dart';
import '../../utils/currency_formatter.dart';
import '../../screens/main_nav.dart';
import '../wallet/wallet_icon_avatar.dart';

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
    final bgColor = Theme.of(context).scaffoldBackgroundColor;

    return SizedBox(
      height: 76,
      child: Stack(
        children: [
          ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            cacheExtent: 300,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: wallets.length,
            itemBuilder: (context, index) {
              final w = wallets[index];
              return RepaintBoundary(
                child: _buildWalletCard(context, w),
              );
            },
          ),
          // Lightweight edge fades (replaces GPU-heavy ShaderMask saveLayer)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 16,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [bgColor, bgColor.withOpacity(0.0)],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: 16,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerRight,
                    end: Alignment.centerLeft,
                    colors: [bgColor, bgColor.withOpacity(0.0)],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWalletCard(BuildContext context, WalletModel w) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final cardBg = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final accentColor = _getWalletAccentColor(w, isDark);
    final iconBg = accentColor.withOpacity(isDark ? 0.14 : 0.12);

    final subTextColor =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final mainTextColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;

    return _AnimatedActionCard(
      onTap: () => MainNav.of(context)?.setTab(1),
      child: Container(
        constraints: const BoxConstraints(minWidth: 164, maxWidth: 220),
        margin: const EdgeInsets.only(right: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: borderColor,
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (w.iconKey != null && w.iconKey!.isNotEmpty)
              WalletIconAvatar.fromWallet(w, size: 40)
            else
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: iconBg,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: _buildIconWidget(w.type, accentColor),
                ),
              ),
            const SizedBox(width: 11),
            Flexible(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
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
                      letterSpacing: -0.1,
                    ),
                  ),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      isBalanceVisible
                          ? CurrencyFormatter.formatCurrency(w.balance)
                          : '••••••••',
                      style: TextStyle(
                        color: mainTextColor,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: isBalanceVisible ? -0.4 : 1.6,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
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

  Color _getWalletAccentColor(WalletModel w, bool isDark) {
    if (w.isColab) {
      return isDark ? AppColors.pastelSky : const Color(0xFF0284C7);
    }
    if (w.isDebt) {
      return isDark ? AppColors.pastelCoral : const Color(0xFFDC2626);
    }
    switch (w.type) {
      case 'bank':
        return isDark ? AppColors.pastelLavender : const Color(0xFF5E54C8);
      case 'cash':
        return isDark ? AppColors.pastelMint : const Color(0xFF059669);
      case 'e-wallet':
        return isDark ? AppColors.pastelAmber : const Color(0xFFD97706);
      default:
        return isDark ? AppColors.pastelLime : const Color(0xFF4F46E5);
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
