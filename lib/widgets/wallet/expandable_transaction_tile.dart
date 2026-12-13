import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:intl/intl.dart';

import '../../models/transaction_model.dart';
import '../../models/wallet_model.dart';
import '../../utils/app_theme.dart';
import '../../l10n/app_strings.dart';
import '../../utils/currency_formatter.dart';

class ExpandableTransactionTile extends StatefulWidget {
  final TransactionModel t;
  final WalletModel wallet;
  final bool isFlat;

  const ExpandableTransactionTile({
    super.key,
    required this.t,
    required this.wallet,
    this.isFlat = false,
  });

  @override
  State<ExpandableTransactionTile> createState() =>
      _ExpandableTransactionTileState();
}

class _ExpandableTransactionTileState extends State<ExpandableTransactionTile> {
  static final DateFormat _dateFormat = DateFormat('dd MMM yyyy • HH:mm');
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final wallet = widget.wallet;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final incomeColor = isDark ? AppColors.income : const Color(0xFF059669);
    final expenseColor = isDark ? AppColors.expense : const Color(0xFFDC2626);
    final transferColor =
        isDark ? const Color(0xFF38BDF8) : AppColors.pastelBlue;

    final isTransfer = t.type == 'transfer';
    final amountColor = isTransfer
        ? (t.walletId == wallet.id ? transferColor : incomeColor)
        : (t.isIncome ? incomeColor : expenseColor);
    final amountPrefix = isTransfer
        ? (t.walletId == wallet.id ? '-' : '+')
        : (t.isIncome ? '+' : '-');

    final dateStr = _dateFormat.format(t.date);
    final dateSubtitle =
        wallet.isColab ? '$dateStr • ${t.createdByName}' : dateStr;
    final hasNote = t.note.trim().isNotEmpty;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return GestureDetector(
      onTap: hasNote
          ? () {
              setState(() {
                _isExpanded = !_isExpanded;
              });
            }
          : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        margin:
            widget.isFlat ? EdgeInsets.zero : const EdgeInsets.only(bottom: 8),
        padding: EdgeInsets.symmetric(
          horizontal: widget.isFlat ? 16 : 14,
          vertical: 12,
        ),
        decoration: widget.isFlat
            ? null
            : BoxDecoration(
                color: isDark ? AppColors.surfaceDark : AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _isExpanded
                      ? (isDark ? Colors.white24 : Colors.black26)
                      : (isDark ? AppColors.borderDark : AppColors.borderLight),
                  width: _isExpanded ? 1.2 : 0.8,
                ),
              ),
        child: Column(
          children: [
            Row(
              children: [
                Icon(
                  TransactionCategory.getIconForCategory(t.category),
                  color: amountColor,
                  size: 20,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        t.category.trCategory,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                          color: textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        dateSubtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$amountPrefix${CurrencyFormatter.formatCurrency(t.amount)}',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: amountColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (hasNote) ...[
                      const SizedBox(height: 2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _isExpanded ? 'Tutup' : 'Detail',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: textSecondary,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            _isExpanded
                                ? CupertinoIcons.chevron_up
                                : CupertinoIcons.chevron_down,
                            size: 10,
                            color: textSecondary,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ],
            ),
            if (hasNote && _isExpanded) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withOpacity(0.04)
                      : Colors.black.withOpacity(0.03),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  t.note.trim(),
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
