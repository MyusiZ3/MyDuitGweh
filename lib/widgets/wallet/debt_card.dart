import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../models/debt_model.dart';
import '../../utils/app_theme.dart';
import '../../utils/currency_formatter.dart';
import '../../l10n/app_strings.dart';

import '../notched_section_card.dart';

class DebtCard extends StatelessWidget {
  final DebtModel debt;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onIncrease;
  final VoidCallback? onPay;

  const DebtCard({
    super.key,
    required this.debt,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
    required this.onIncrease,
    this.onPay,
  });

  void _showDebtOptions(BuildContext context) {
    showCupertinoModalPopup(
      context: context,
      builder: (sheetCtx) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(sheetCtx);
              onIncrease();
            },
            child: Text(debt.isUtang
                ? 'debt_add_payable'.tr
                : 'debt_add_receivable'.tr),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(sheetCtx);
              onEdit();
            },
            child: Text(debt.isUtang
                ? 'debt_edit_payable'.tr
                : 'debt_edit_receivable'.tr),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(sheetCtx);
              onDelete();
            },
            child: Text('debt_delete_record'.tr),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(sheetCtx),
          child: Text('common_cancel'.tr),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final remaining = debt.totalAmount - debt.paidAmount;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accentColor = debt.type == 'utang'
        ? (isDark ? AppColors.pastelCoral : const Color(0xFFDC2626))
        : (isDark ? AppColors.pastelMint : const Color(0xFF059669));
    final paidBadgeColor =
        isDark ? AppColors.pastelMint : const Color(0xFF047857);
    final unpaidBadgeColor =
        isDark ? AppColors.pastelAmber : const Color(0xFFB45309);
    final mainTextColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final subTextColor =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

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
                        color: accentColor.withOpacity(isDark ? 0.14 : 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        debt.type == 'utang'
                            ? CupertinoIcons.arrow_down_right_square_fill
                            : CupertinoIcons.arrow_up_right_square_fill,
                        color: accentColor,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            debt.title,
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
                            'debt_remaining'.trParams({
                              'amount':
                                  CurrencyFormatter.formatCurrency(remaining),
                            }),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: accentColor,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          CurrencyFormatter.formatCurrency(debt.totalAmount),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: mainTextColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: (remaining <= 0
                                    ? paidBadgeColor
                                    : unpaidBadgeColor)
                                .withOpacity(isDark ? 0.14 : 0.12),
                            borderRadius: BorderRadius.circular(100),
                          ),
                          child: Text(
                            remaining <= 0 ? 'debt_paid'.tr : 'debt_unpaid'.tr,
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              color: remaining <= 0
                                  ? paidBadgeColor
                                  : unpaidBadgeColor,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                        if (debt.dueDate != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              DateFormat('dd MMM').format(debt.dueDate!),
                              style: TextStyle(
                                fontSize: 11,
                                color: subTextColor,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: DebtActionButton(
                        icon: CupertinoIcons.info,
                        label: 'common_detail'.tr,
                        onTap: onTap,
                        color: subTextColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DebtActionButton(
                        icon: CupertinoIcons.add,
                        label: 'common_pay'.tr,
                        onTap: onPay ?? onIncrease,
                        color: accentColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DebtActionButton(
                        icon: CupertinoIcons.ellipsis,
                        label: 'common_options'.tr,
                        onTap: () => _showDebtOptions(context),
                        color: subTextColor,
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

class DebtActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  const DebtActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(isDark ? 0.1 : 0.05),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CustomIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;
  final bool isDark;

  const CustomIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        HapticFeedback.mediumImpact();
        onPressed();
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withOpacity(0.08)
              : Colors.black.withOpacity(0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark
                ? Colors.white.withOpacity(0.08)
                : Colors.black.withOpacity(0.06),
            width: 1,
          ),
        ),
        child: Icon(
          icon,
          size: 20,
          color: isDark ? Colors.white : const Color(0xFF18181B),
        ),
      ),
    );
  }
}
