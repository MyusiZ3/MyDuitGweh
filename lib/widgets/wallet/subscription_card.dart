import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../models/subscription_model.dart';
import '../../utils/app_theme.dart';
import '../../utils/currency_formatter.dart';
import '../../l10n/app_strings.dart';

import '../notched_section_card.dart';

class SubscriptionCard extends StatelessWidget {
  final SubscriptionModel subscription;
  final VoidCallback onTap;
  final VoidCallback onPay;

  const SubscriptionCard({
    super.key,
    required this.subscription,
    required this.onTap,
    required this.onPay,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Check payment status for the current month
    final currentMonthStr = DateFormat('yyyy-MM').format(DateTime.now());
    final isPaid = subscription.isPaidForMonth(currentMonthStr);

    IconData getIcon() {
      switch (subscription.category) {
        case 'Hiburan':
          return CupertinoIcons.play_rectangle_fill;
        case 'Tagihan':
          return CupertinoIcons.doc_text_fill;
        default:
          return CupertinoIcons.arrow_right_arrow_left_square_fill;
      }
    }

    Color getCategoryAccent() {
      switch (subscription.category) {
        case 'Hiburan':
          return isDark ? AppColors.pastelLavender : const Color(0xFF5E54C8);
        case 'Tagihan':
          return isDark ? AppColors.pastelAmber : const Color(0xFFD97706);
        default:
          return isDark ? AppColors.pastelSky : const Color(0xFF0284C7);
      }
    }

    final catAccent = getCategoryAccent();
    final iconBg = catAccent.withOpacity(isDark ? 0.14 : 0.12);
    final mainTextColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final subTextColor =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final dividerColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    final paidColor = isDark ? AppColors.pastelMint : const Color(0xFF047857);
    final paidBg = paidColor.withOpacity(isDark ? 0.14 : 0.12);
    final unpaidColor =
        isDark ? AppColors.pastelCoral : const Color(0xFFDC2626);
    final unpaidBg = unpaidColor.withOpacity(isDark ? 0.14 : 0.12);

    return NotchedSectionCard(
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: iconBg,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        getIcon(),
                        color: catAccent,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            subscription.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                              color: mainTextColor,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'sub_due_day'
                                .trParams({'day': '${subscription.dueDay}'}),
                            style: TextStyle(
                              fontSize: 12,
                              color: subTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          CurrencyFormatter.formatCurrency(subscription.amount),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                            color: mainTextColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          'sub_per_month'.tr,
                          style: TextStyle(
                            fontSize: 11,
                            color: subTextColor,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(height: 1, thickness: 0.8, color: dividerColor),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Status Badge
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: isPaid ? paidBg : unpaidBg,
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isPaid
                                ? CupertinoIcons.checkmark_alt_circle_fill
                                : CupertinoIcons.exclamationmark_circle_fill,
                            size: 14,
                            color: isPaid ? paidColor : unpaidColor,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            isPaid ? 'sub_paid_month'.tr : 'sub_unpaid'.tr,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: isPaid ? paidColor : unpaidColor,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Quick Action button
                    if (!isPaid)
                      SizedBox(
                        height: 32,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            backgroundColor: isDark
                                ? AppColors.pastelLime
                                : AppColors.textPrimary,
                            foregroundColor: isDark
                                ? AppColors.textOnPastel
                                : Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(100),
                            ),
                          ),
                          onPressed: () {
                            HapticFeedback.mediumImpact();
                            onPay();
                          },
                          child: Text(
                            'common_pay'.tr,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
