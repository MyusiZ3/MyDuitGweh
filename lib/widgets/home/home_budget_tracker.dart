import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/app_theme.dart';
import '../../utils/tone_dictionary.dart';

import '../notched_section_card.dart';

class HomeBudgetTracker extends StatelessWidget {
  final double totalExpense;
  final double monthlyBudget;
  final bool isEmbedded;

  const HomeBudgetTracker({
    super.key,
    required this.totalExpense,
    required this.monthlyBudget,
    this.isEmbedded = false,
  });

  @override
  Widget build(BuildContext context) {
    if (monthlyBudget == 0.0) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = ToneManager.isEnglish;
    final percent = (totalExpense / monthlyBudget).clamp(0.0, 1.0);
    final currentMonth =
        DateFormat('MMMM', isEn ? 'en_US' : 'id_ID').format(DateTime.now());

    // Solid semantic Neo-Pastel (dark) / WCAG AA semantic (light), no glowing rainbow gradient
    final Color statusColor;
    if (percent <= 0.40) {
      statusColor = isDark ? AppColors.pastelMint : const Color(0xFF047857);
    } else if (percent <= 0.70) {
      statusColor = isDark ? AppColors.pastelAmber : const Color(0xFFB45309);
    } else {
      statusColor = isDark ? AppColors.pastelCoral : const Color(0xFFDC2626);
    }

    final remainingBudget = monthlyBudget - totalExpense;
    final now = DateTime.now();
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final remainingDays = (daysInMonth - now.day + 1).clamp(1, 31);
    final dailyLimit = remainingBudget > 0 ? remainingBudget / remainingDays : 0.0;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              isEn ? '$currentMonth Budget' : 'Budget $currentMonth',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14.5,
                letterSpacing: -0.2,
                color: textPrimary,
              ),
            ),
            Text(
              '${(percent * 100).toStringAsFixed(0)}%',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: statusColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Clean Solid Progress Bar
        LayoutBuilder(
          builder: (context, constraints) {
            final barWidth = constraints.maxWidth;
            final filledWidth = barWidth * percent;

            return Container(
              height: 7,
              width: barWidth,
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.surfaceVariantDark
                    : const Color(0xFFE4E4E7),
                borderRadius: BorderRadius.circular(100),
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  width: filledWidth,
                  height: 7,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(100),
                    color: statusColor,
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  remainingBudget < 0
                      ? '${isEn ? 'Over budget' : 'Melebihi'}: ${CurrencyFormatter.formatCurrency(remainingBudget.abs())}'
                      : '${isEn ? 'Left' : 'Sisa'}: ${CurrencyFormatter.formatCurrency(remainingBudget)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: remainingBudget < 0 ? statusColor : textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  '${isEn ? 'of' : 'dari'} ${CurrencyFormatter.formatCurrency(monthlyBudget)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
        if (dailyLimit > 0) ...[
          const SizedBox(height: 6),
          Text(
            isEn
                ? 'Daily limit: ${CurrencyFormatter.formatCurrency(dailyLimit)} / day ($remainingDays days left)'
                : 'Batas harian: ${CurrencyFormatter.formatCurrency(dailyLimit)} / hari ($remainingDays hari tersisa)',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: textSecondary,
            ),
          ),
        ],
      ],
    );

    if (isEmbedded) return content;

    return NotchedSectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      child: content,
    );
  }
}
