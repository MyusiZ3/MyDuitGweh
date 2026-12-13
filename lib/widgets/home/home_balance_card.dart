import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/tone_dictionary.dart';
import '../bottom_sheets/create_wallet_sheet.dart';


import '../../utils/app_theme.dart';

class HomeBalanceCard extends StatelessWidget {
  final double totalBalance;
  final double netWorth;
  final double todayExpense;
  final bool isBalanceVisible;
  final VoidCallback onToggleVisibility;
  final VoidCallback? onAddWallet;

  const HomeBalanceCard({
    super.key,
    required this.totalBalance,
    required this.netWorth,
    required this.todayExpense,
    required this.isBalanceVisible,
    required this.onToggleVisibility,
    this.onAddWallet,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = ToneManager.isEnglish;

    // Neo-Pastel 2-layer Hero Card: Pastel Amber peek + Rich Soft Lavender front with crisp white ink
    const backingColor = AppColors.pastelAmber;
    const frontColor = Color(0xFF5E54C8);
    const backingInk = AppColors.textOnPastel; // 14.30:1 on #FED888
    const inkPrimary = Colors.white; // 5.87:1 on #5E54C8
    const inkSecondary = Color(0xFFEAE6FF); // 4.82:1 on #5E54C8

    return SizedBox(
      width: double.infinity,
      height: 235,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 1. Backing Stacked Card Peek (Pastel Amber) displaying real Net Worth
          Positioned(
            top: 0,
            left: 12,
            right: 12,
            height: 52,
            child: Container(
              decoration: const BoxDecoration(
                color: backingColor,
                borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              ),
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        CupertinoIcons.chart_bar_alt_fill,
                        size: 13,
                        color: backingInk,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        ToneManager.t('home_net_worth'),
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: backingInk,
                          letterSpacing: -0.1,
                        ),
                      ),
                    ],
                  ),
                  Flexible(
                    child: Text(
                      isBalanceVisible
                          ? CurrencyFormatter.formatCurrency(netWorth)
                          : 'Rp ••••••••',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: backingInk,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 2. Main Front Neo-Pastel Lavender Card with Signature Bottom-Right Notch
          Positioned(
            top: 28,
            left: 0,
            right: 0,
            bottom: 0,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: NotchedCardPainter(
                      color: frontColor,
                      shadowColor: frontColor.withOpacity(isDark ? 0.28 : 0.32),
                      radius: 28,
                      notchWidth: 140,
                      notchHeight: 52,
                      sCurveRadius: 26,
                    ),
                    child: ClipPath(
                      clipper: NotchedCardClipper(
                        radius: 28,
                        notchWidth: 140,
                        notchHeight: 52,
                        sCurveRadius: 26,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(22, 18, 14, 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Top Row: Balance Label + Eye Toggle
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      CupertinoIcons.creditcard_fill,
                                      color: inkPrimary,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      ToneManager.t('home_balance'),
                                      style: const TextStyle(
                                        color: inkSecondary,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                                Semantics(
                                  button: true,
                                  label: isBalanceVisible
                                      ? (isEn
                                          ? 'Hide balance'
                                          : 'Sembunyikan saldo')
                                      : (isEn
                                          ? 'Show balance'
                                          : 'Tampilkan saldo'),
                                  child: InkWell(
                                    onTap: onToggleVisibility,
                                    borderRadius: BorderRadius.circular(22),
                                    child: SizedBox(
                                      width: 44,
                                      height: 36,
                                      child: Center(
                                        child: Icon(
                                          isBalanceVisible
                                              ? CupertinoIcons.eye_fill
                                              : CupertinoIcons.eye_slash_fill,
                                          color: inkPrimary,
                                          size: 19,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),

                            // Large Balance Display (Focal Point)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  isBalanceVisible
                                      ? CurrencyFormatter.formatCurrency(
                                          totalBalance)
                                      : 'Rp ••••••••',
                                  style: const TextStyle(
                                    color: inkPrimary,
                                    fontSize: 34,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -1.1,
                                  ),
                                ),
                              ),
                            ),
                            const Spacer(),

                            // Bottom Info: Today's Expense
                            Padding(
                              padding: const EdgeInsets.only(right: 136),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isEn
                                        ? 'Spent today'
                                        : 'Pengeluaran hari ini',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: inkSecondary,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      todayExpense > 0
                                          ? '- ${CurrencyFormatter.formatCurrency(todayExpense)}'
                                          : CurrencyFormatter.formatCurrency(0),
                                      style: const TextStyle(
                                        color: inkPrimary,
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.3,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // 3. Action Pill Button inside Notched Corner (+ Add Wallet)
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: Material(
                    color: AppColors.surfaceDark,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(100),
                      side: BorderSide(
                        color: isDark
                            ? AppColors.borderDark
                            : Colors.transparent,
                        width: 0.9,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        if (onAddWallet != null) {
                          onAddWallet!();
                        } else {
                          showCreateWalletSheet(context);
                        }
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(7, 6, 16, 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 30,
                                height: 30,
                                decoration: const BoxDecoration(
                                  color: AppColors.pastelLime,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  CupertinoIcons.add,
                                  color: AppColors.textOnPastel,
                                  size: 16,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                ToneManager.t('add_wallet'),
                                style: const TextStyle(
                                  color: AppColors.textPrimaryDark,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Custom Painter for Credit Card with Notched Corner Shadow and Fill
class NotchedCardPainter extends CustomPainter {
  final Color color;
  final Color? borderColor;
  final Color shadowColor;
  final double radius;
  final double notchWidth;
  final double notchHeight;
  final double sCurveRadius;

  NotchedCardPainter({
    required this.color,
    this.borderColor,
    required this.shadowColor,
    this.radius = 26,
    this.notchWidth = 156,
    this.notchHeight = 54,
    this.sCurveRadius = 24,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final path = _getSteppedCardPath(
      size,
      radius: radius,
      notchWidth: notchWidth,
      notchHeight: notchHeight,
      sCurveRadius: sCurveRadius,
    );

    canvas.drawShadow(path, shadowColor, 8, false);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, paint);

    if (borderColor != null) {
      final stroke = Paint()
        ..color = borderColor!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9;
      canvas.drawPath(path, stroke);
    }
  }

  @override
  bool shouldRepaint(covariant NotchedCardPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.shadowColor != shadowColor;
}

/// Custom Clipper for Credit Card with Inverted Notch Cutout at Bottom-Right
class NotchedCardClipper extends CustomClipper<Path> {
  final double radius;
  final double notchWidth;
  final double notchHeight;
  final double sCurveRadius;

  NotchedCardClipper({
    this.radius = 28,
    this.notchWidth = 154,
    this.notchHeight = 52,
    this.sCurveRadius = 26,
  });

  @override
  Path getClip(Size size) {
    return _getSteppedCardPath(
      size,
      radius: radius,
      notchWidth: notchWidth,
      notchHeight: notchHeight,
      sCurveRadius: sCurveRadius,
    );
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

/// Helper function to build the stepped card path with straight right edge and single S-curve bottom transition
Path _getSteppedCardPath(
  Size size, {
  double radius = 28,
  double notchWidth = 154,
  double notchHeight = 52,
  double sCurveRadius = 26,
}) {
  final w = size.width;
  final h = size.height;
  final path = Path();

  final r = radius.clamp(0.0, h / 2);
  final rS = sCurveRadius.clamp(0.0, notchHeight / 2);

  // 1. Start top-left
  path.moveTo(r, 0);

  // 2. Top edge
  path.lineTo(w - r, 0);

  // 3. Top-right corner (convex)
  path.arcToPoint(
    Offset(w, r),
    radius: Radius.circular(r),
    clockwise: true,
  );

  // 4. Right edge going straight down to the shorter bottom-right corner
  path.lineTo(w, h - notchHeight - r);

  // 5. Shorter Bottom-Right corner (convex) turning left above + Add Wallet
  path.arcToPoint(
    Offset(w - r, h - notchHeight),
    radius: Radius.circular(r),
    clockwise: true,
  );

  // 6. Horizontal line going left across the top of + Add Wallet
  final sCurveX = w - notchWidth;
  path.lineTo(sCurveX + rS, h - notchHeight);

  // 7. S-Curve top transition: concave curve turning down
  path.arcToPoint(
    Offset(sCurveX, h - notchHeight + rS),
    radius: Radius.circular(rS),
    clockwise: false,
  );

  // 8. Continuous S-Curve bottom transition: convex curve turning left to bottom edge
  path.arcToPoint(
    Offset(sCurveX - rS, h),
    radius: Radius.circular(rS),
    clockwise: true,
  );

  // 9. Bottom edge going left to bottom-left corner
  path.lineTo(r, h);

  // 10. Bottom-left corner (convex)
  path.arcToPoint(
    Offset(0, h - r),
    radius: Radius.circular(r),
    clockwise: true,
  );

  // 11. Left edge going up
  path.lineTo(0, r);

  // 12. Top-left corner (convex)
  path.arcToPoint(
    Offset(r, 0),
    radius: Radius.circular(r),
    clockwise: true,
  );

  path.close();
  return path;
}
