import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../utils/app_theme.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/tone_dictionary.dart';

import '../notched_section_card.dart';

class HomeObserverCard extends StatelessWidget {
  final double netWorth;
  final double monthlyIncome;
  final double monthlyExpense;
  final bool isEmbedded;

  const HomeObserverCard({
    super.key,
    required this.netWorth,
    required this.monthlyIncome,
    this.monthlyExpense = 0.0,
    this.isEmbedded = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = ToneManager.isEnglish;

    final incomeColor =
        isDark ? AppColors.pastelMint : const Color(0xFF047857);
    final expenseColor =
        isDark ? AppColors.pastelCoral : const Color(0xFFDC2626);
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final dividerColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    final netCashflow = monthlyIncome - monthlyExpense;
    final isSurplus = netCashflow > 0;
    final isDeficit = netCashflow < 0;
    final netColor = isSurplus
        ? incomeColor
        : (isDeficit ? expenseColor : textSecondary);
    final netLabel = isSurplus
        ? '+${CurrencyFormatter.formatCompact(netCashflow)}'
        : (isDeficit
            ? '-${CurrencyFormatter.formatCompact(netCashflow.abs())}'
            : (isEn ? 'Balanced' : 'Seimbang'));

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                isEn ? 'Monthly Cashflow' : 'Arus Kas Bulan Ini',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              netLabel,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: netColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildCashflowMetric(
                icon: CupertinoIcons.arrow_down_left,
                iconColor: incomeColor,
                title: ToneManager.t('home_income'),
                amount: monthlyIncome,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
              ),
            ),
            Container(
              width: 0.8,
              height: 40,
              margin: const EdgeInsets.symmetric(horizontal: 16),
              color: dividerColor,
            ),
            Expanded(
              child: _buildCashflowMetric(
                icon: CupertinoIcons.arrow_up_right,
                iconColor: expenseColor,
                title: ToneManager.t('home_expense'),
                amount: monthlyExpense,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
              ),
            ),
          ],
        ),
      ],
    );

    if (isEmbedded) return content;

    return NotchedSectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      child: content,
    );
  }

  Widget _buildCashflowMetric({
    required IconData icon,
    required Color iconColor,
    required String title,
    required double amount,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 13, color: iconColor),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                title,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: textSecondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            CurrencyFormatter.formatCurrency(amount),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

