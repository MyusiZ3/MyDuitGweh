import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/performance_service.dart';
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

  static const List<double> _gradientStops = [0.0, 0.28, 0.55, 0.80, 1.0];

  List<Color> _budgetGradientColors(bool isDark) => isDark
      ? const [
          Color(0xFF10B981), // Rich Emerald (fully opaque)
          Color(0xFF34D399), // Bright Emerald
          Color(0xFFFCD34D), // Warm Soft Gold
          Color(0xFFFB923C), // Soft Orange
          Color(0xFFF87171), // Vibrant Crimson
        ]
      : const [
          Color(0xFF059669), // Rich Emerald (fully opaque)
          Color(0xFF10B981), // Emerald
          Color(0xFFFBBF24), // Warm Gold
          Color(0xFFF97316), // Soft Orange
          Color(0xFFEF4444), // Vibrant Red
        ];

  Color _sampleBudgetGradientColor(double t, bool isDark) {
    final colors = _budgetGradientColors(isDark);
    final clamped = t.clamp(0.0, 1.0);
    for (int i = 0; i < _gradientStops.length - 1; i++) {
      final start = _gradientStops[i];
      final end = _gradientStops[i + 1];
      if (clamped <= end) {
        final localT = ((clamped - start) / (end - start)).clamp(0.0, 1.0);
        return Color.lerp(colors[i], colors[i + 1], localT)!;
      }
    }
    return colors.last;
  }

  @override
  Widget build(BuildContext context) {
    if (monthlyBudget == 0.0) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = ToneManager.isEnglish;
    final percent = (totalExpense / monthlyBudget).clamp(0.0, 1.0);
    final currentMonth =
        DateFormat('MMMM', isEn ? 'en_US' : 'id_ID').format(DateTime.now());

    // Exact interpolated color at the leading tip of the green -> amber -> red bar
    final Color tipColor = _sampleBudgetGradientColor(percent, isDark);
    final Color statusColor;
    if (percent <= 0.40) {
      statusColor = isDark ? AppColors.income : const Color(0xFF059669);
    } else if (percent <= 0.70) {
      statusColor = isDark ? AppColors.warning : const Color(0xFFD97706);
    } else {
      statusColor = isDark ? AppColors.expense : const Color(0xFFDC2626);
    }

    final remainingBudget = monthlyBudget - totalExpense;
    final now = DateTime.now();
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final remainingDays = (daysInMonth - now.day + 1).clamp(1, 31);
    final dailyLimit =
        remainingBudget > 0 ? remainingBudget / remainingDays : 0.0;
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
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Green -> Amber -> Red Gradient Progress Bar with Localized Tip Glow (Full Quality)
        ValueListenableBuilder<bool>(
          valueListenable: PerformanceService.isBlurEnabledNotifier,
          builder: (context, isQualityEnabled, _) {
            return LayoutBuilder(
              builder: (context, constraints) {
                final barWidth = constraints.maxWidth;
                final filledWidth = barWidth * percent;
                final tipGlowWidth = filledWidth.clamp(0.0, 28.0);
                final tipLeft = (filledWidth - tipGlowWidth)
                    .clamp(0.0, (barWidth - tipGlowWidth).clamp(0.0, barWidth));

                return SizedBox(
                  height: 8,
                  width: barWidth,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // Track background
                      Container(
                        height: 8,
                        width: barWidth,
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.surfaceVariantDark
                              : const Color(0xFFE4E4E7),
                          borderRadius: BorderRadius.circular(100),
                        ),
                      ),
                      // Localized tip-only glow in Full Quality mode
                      if (isQualityEnabled && filledWidth > 4)
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 360),
                          curve: Curves.easeOutCubic,
                          left: tipLeft,
                          top: 0,
                          width: tipGlowWidth,
                          height: 8,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(100),
                              boxShadow: [
                                BoxShadow(
                                  color: tipColor
                                      .withOpacity(isDark ? 0.72 : 0.45),
                                  blurRadius: 12,
                                  spreadRadius: 1.0,
                                ),
                              ],
                            ),
                          ),
                        ),
                      // Clean uniform pill bar with left-fading smooth gradient
                      Align(
                        alignment: Alignment.centerLeft,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 360),
                          curve: Curves.easeOutCubic,
                          width: filledWidth,
                          height: 8,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(100),
                            child: OverflowBox(
                              alignment: Alignment.centerLeft,
                              minWidth: barWidth,
                              maxWidth: barWidth,
                              child: Container(
                                width: barWidth,
                                height: 8,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.centerLeft,
                                    end: Alignment.centerRight,
                                    colors: _budgetGradientColors(isDark),
                                    stops: _gradientStops,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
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
