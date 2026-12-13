import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/transaction_model.dart';
import '../utils/app_theme.dart';
import '../l10n/app_strings.dart';
import '../utils/currency_formatter.dart';

class TransactionCard extends StatelessWidget {
  static final DateFormat _dateFormat = DateFormat('dd MMM yyyy');
  final TransactionModel transaction;
  final String walletId;
  final bool isFlat;

  const TransactionCard({
    super.key,
    required this.transaction,
    required this.walletId,
    this.isFlat = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final incomeColor = isDark ? AppColors.income : const Color(0xFF059669);
    final expenseColor = isDark ? AppColors.expense : const Color(0xFFDC2626);
    final transferColor =
        isDark ? const Color(0xFF38BDF8) : AppColors.pastelBlue;

    bool isTxIncome = transaction.isIncome;
    Color displayColor = isTxIncome ? incomeColor : expenseColor;
    String sign = isTxIncome ? '+' : '-';

    if (transaction.isTransfer) {
      if (transaction.walletId == walletId) {
        isTxIncome = false;
        displayColor = transferColor;
        sign = '-';
      } else if (transaction.targetWalletId == walletId) {
        isTxIncome = true;
        displayColor = incomeColor;
        sign = '+';
      } else {
        isTxIncome = false;
        displayColor = transferColor;
        sign = '';
      }
    }

    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final cardBg = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    return Container(
      constraints: const BoxConstraints(minHeight: 62),
      padding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: isFlat ? 12 : 10,
      ),
      decoration: isFlat
          ? null
          : BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: borderColor, width: 0.8),
            ),
      child: Row(
        children: [
          Icon(
            TransactionCategory.getIconForCategory(transaction.category),
            color: displayColor,
            size: 20,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  transaction.category.trCategory,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14.5,
                    letterSpacing: -0.2,
                    color: textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  transaction.note.isEmpty
                      ? _dateFormat.format(transaction.date)
                      : transaction.note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.35,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$sign${CurrencyFormatter.formatCurrency(transaction.amount)}',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: displayColor,
                  fontSize: 14.5,
                  letterSpacing: -0.2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
