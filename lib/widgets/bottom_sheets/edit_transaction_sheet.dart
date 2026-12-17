import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_strings.dart';
import '../../models/transaction_model.dart';
import '../../services/connectivity_service.dart';
import '../../services/firestore_service.dart';
import '../../utils/app_theme.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/tone_dictionary.dart';
import '../../utils/ui_helper.dart';

/// Opens a clean Neutral Zinc bottom sheet to edit a transaction's amount,
/// description/note, and date/time, automatically adjusting the wallet balance
/// in Firestore when the amount changes.
Future<void> showEditTransactionSheet(
  BuildContext context, {
  required TransactionModel transaction,
  required FirestoreService firestoreService,
}) {
  final initialAmountInt = transaction.amount.round();
  final amountController = TextEditingController(
    text: CurrencyFormatter.formatNumber(initialAmountInt),
  );
  final noteController = TextEditingController(text: transaction.note);
  DateTime selectedDate = transaction.date;
  bool isSaving = false;
  final bool isDebtLocked =
      transaction.debtId != null && transaction.debtId!.isNotEmpty;

  double parseAmount(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return 0;
    return double.tryParse(digits) ?? 0;
  }

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (modalCtx) => StatefulBuilder(
      builder: (sbCtx, setModalState) {
        final isDark = Theme.of(sbCtx).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF141416) : Colors.white;
        final surface =
            isDark ? const Color(0xFF1C1C1F) : const Color(0xFFF4F4F5);
        final borderColor =
            isDark ? AppColors.borderDark : AppColors.borderLight;
        final textPrimary =
            isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
        final textSecondary =
            isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
        final primaryAccent =
            isDark ? AppColors.pastelLime : AppColors.textPrimary;

        final typeColor = transaction.isTransfer
            ? (isDark ? AppColors.pastelSky : const Color(0xFF0284C7))
            : transaction.isIncome
                ? (isDark ? AppColors.income : const Color(0xFF059669))
                : (isDark ? AppColors.expense : const Color(0xFFDC2626));

        final parsedAmount = isDebtLocked
            ? transaction.amount
            : parseAmount(amountController.text);
        final delta = parsedAmount - transaction.amount;
        final double walletBalanceDiff = transaction.isTransfer
            ? -delta
            : (transaction.isIncome ? delta : -delta);

        final now = DateTime.now();
        bool isSameDay(DateTime a, DateTime b) =>
            a.year == b.year && a.month == b.month && a.day == b.day;

        void setQuickDate(int daysAgo) {
          HapticFeedback.selectionClick();
          final target = now.subtract(Duration(days: daysAgo));
          setModalState(() {
            selectedDate = DateTime(
              target.year,
              target.month,
              target.day,
              selectedDate.hour,
              selectedDate.minute,
              selectedDate.second,
            );
          });
        }

        Future<void> pickDate() async {
          final picked = await showDatePicker(
            context: sbCtx,
            initialDate: selectedDate,
            firstDate: DateTime(2018, 1, 1),
            lastDate: DateTime(now.year + 2, 12, 31),
            builder: (ctx, child) {
              return Theme(
                data: Theme.of(ctx).copyWith(
                  colorScheme: isDark
                      ? ColorScheme.dark(
                          primary: AppColors.pastelLime,
                          onPrimary: Colors.black,
                          surface: const Color(0xFF1C1C1F),
                          onSurface: Colors.white,
                        )
                      : ColorScheme.light(
                          primary: AppColors.textPrimary,
                          onPrimary: Colors.white,
                          surface: Colors.white,
                          onSurface: AppColors.textPrimary,
                        ),
                ),
                child: child!,
              );
            },
          );
          if (picked != null) {
            setModalState(() {
              selectedDate = DateTime(
                picked.year,
                picked.month,
                picked.day,
                selectedDate.hour,
                selectedDate.minute,
                selectedDate.second,
              );
            });
          }
        }

        Future<void> pickTime() async {
          final picked = await showTimePicker(
            context: sbCtx,
            initialTime: TimeOfDay.fromDateTime(selectedDate),
            builder: (ctx, child) {
              return Theme(
                data: Theme.of(ctx).copyWith(
                  colorScheme: isDark
                      ? ColorScheme.dark(
                          primary: AppColors.pastelLime,
                          onPrimary: Colors.black,
                          surface: const Color(0xFF1C1C1F),
                          onSurface: Colors.white,
                        )
                      : ColorScheme.light(
                          primary: AppColors.textPrimary,
                          onPrimary: Colors.white,
                          surface: Colors.white,
                          onSurface: AppColors.textPrimary,
                        ),
                ),
                child: child!,
              );
            },
          );
          if (picked != null) {
            setModalState(() {
              selectedDate = DateTime(
                selectedDate.year,
                selectedDate.month,
                selectedDate.day,
                picked.hour,
                picked.minute,
              );
            });
          }
        }

        Future<void> handleSave() async {
          if (isSaving) return;

          final newAmount = isDebtLocked
              ? transaction.amount
              : parseAmount(amountController.text);
          if (newAmount <= 0) {
            UIHelper.showErrorSnackBar(sbCtx, 'tx_edit_amount_invalid'.tr);
            return;
          }

          final newNote = noteController.text.trim();
          final changed = newAmount != transaction.amount ||
              newNote != transaction.note ||
              !selectedDate.isAtSameMomentAs(transaction.date);

          if (!changed) {
            Navigator.pop(sbCtx);
            return;
          }

          setModalState(() => isSaving = true);
          final isOnline = await ConnectivityService.isOnline();

          if (!isOnline) {
            firestoreService.updateTransaction(
              original: transaction,
              newAmount: newAmount,
              newNote: newNote,
              newDate: selectedDate,
            );
            if (!sbCtx.mounted) return;
            Navigator.pop(sbCtx);
            UIHelper.showInfoSnackBar(context, 'tx_edit_offline'.tr);
            return;
          }

          try {
            await firestoreService
                .updateTransaction(
                  original: transaction,
                  newAmount: newAmount,
                  newNote: newNote,
                  newDate: selectedDate,
                )
                .timeout(
                  const Duration(seconds: 10),
                  onTimeout: () => throw TimeoutException('Timeout'),
                );
            if (!sbCtx.mounted) return;
            Navigator.pop(sbCtx);
            UIHelper.showSuccessSnackBar(context, 'tx_edit_success'.tr);
          } catch (e) {
            if (!sbCtx.mounted) return;
            if (e is TimeoutException) {
              Navigator.pop(sbCtx);
              UIHelper.showInfoSnackBar(context, 'tx_edit_slow'.tr);
            } else {
              setModalState(() => isSaving = false);
              UIHelper.showErrorSnackBar(
                sbCtx,
                'tx_edit_failed'.trParams({'error': '$e'}),
              );
            }
          }
        }

        return Container(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(sbCtx).viewInsets.bottom +
                (MediaQuery.of(sbCtx).padding.bottom > 0
                    ? MediaQuery.of(sbCtx).padding.bottom + 12
                    : 24),
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: borderColor)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag Handle
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : Colors.black12,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // Action Bar
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: borderColor, width: 0.7),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: isSaving ? null : () => Navigator.pop(sbCtx),
                      child: Text(
                        'common_cancel'.tr,
                        style: TextStyle(
                          color: isDark ? Colors.white60 : Colors.black54,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Text(
                      'tx_edit_title'.tr,
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: textPrimary,
                      ),
                    ),
                    TextButton(
                      onPressed: isSaving ? null : handleSave,
                      child: isSaving
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: primaryAccent,
                              ),
                            )
                          : Text(
                              'common_save'.tr,
                              style: TextStyle(
                                color: primaryAccent,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ],
                ),
              ),

              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Category & Type Context Pill
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: typeColor.withOpacity(isDark ? 0.12 : 0.08),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              TransactionCategory.getIconForCategory(
                                  transaction.category),
                              size: 16,
                              color: typeColor,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              transaction.category.trCategory,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: typeColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),

                      // 1. Amount Section
                      Text(
                        'tx_edit_amount_label'.tr,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                          color: textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 4),
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderColor, width: 0.9),
                        ),
                        child: Row(
                          children: [
                            Text(
                              'Rp',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: textSecondary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: amountController,
                                enabled: !isDebtLocked,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  _IdrThousandsFormatter(),
                                ],
                                onChanged: (_) => setModalState(() {}),
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.3,
                                  color: isDebtLocked
                                      ? textSecondary
                                      : textPrimary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ],
                                ),
                                decoration: const InputDecoration(
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  disabledBorder: InputBorder.none,
                                  filled: false,
                                  contentPadding:
                                      EdgeInsets.symmetric(vertical: 12),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isDebtLocked)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            'tx_edit_amount_debt_locked'.tr,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: textSecondary,
                            ),
                          ),
                        )
                      else if (parsedAmount > 0 && walletBalanceDiff != 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            'tx_edit_balance_impact'.trParams({
                              'diff':
                                  '${walletBalanceDiff > 0 ? '+' : '-'}${CurrencyFormatter.formatCurrency(walletBalanceDiff.abs())}',
                            }),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: walletBalanceDiff > 0
                                  ? (isDark
                                      ? AppColors.income
                                      : const Color(0xFF059669))
                                  : (isDark
                                      ? AppColors.expense
                                      : const Color(0xFFDC2626)),
                            ),
                          ),
                        ),
                      const SizedBox(height: 18),

                      // 2. Description / Note Section
                      Text(
                        'tx_edit_note_label'.tr,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                          color: textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderColor, width: 0.9),
                        ),
                        child: TextField(
                          controller: noteController,
                          textCapitalization: TextCapitalization.sentences,
                          maxLines: 2,
                          minLines: 1,
                          style: TextStyle(
                            fontSize: 15,
                            color: textPrimary,
                          ),
                          decoration: InputDecoration(
                            hintText: 'tx_edit_note_hint'.tr,
                            hintStyle: TextStyle(
                              color: textSecondary.withOpacity(0.7),
                            ),
                            prefixIcon: Icon(
                              CupertinoIcons.text_alignleft,
                              size: 17,
                              color: textSecondary,
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 13),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),

                      // 3. Date & Time Section
                      Text(
                        'tx_edit_date_label'.tr,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                          color: textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: pickDate,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 13),
                                decoration: BoxDecoration(
                                  color: surface,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: borderColor, width: 0.9),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      CupertinoIcons.calendar,
                                      size: 17,
                                      color: textSecondary,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        DateFormat(
                                          'dd MMM yyyy',
                                          ToneManager.isEnglish
                                              ? 'en_US'
                                              : 'id_ID',
                                        ).format(selectedDate),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                          color: textPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: pickTime,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 13),
                                decoration: BoxDecoration(
                                  color: surface,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: borderColor, width: 0.9),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      CupertinoIcons.clock,
                                      size: 16,
                                      color: textSecondary,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      CurrencyFormatter.formatTime(
                                          selectedDate),
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
                                        color: textPrimary,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures()
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Quick Date Shortcuts
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _QuickDateChip(
                            label: 'tx_edit_today'.tr,
                            isSelected: isSameDay(selectedDate, now),
                            isDark: isDark,
                            onTap: () => setQuickDate(0),
                          ),
                          _QuickDateChip(
                            label: 'tx_edit_yesterday'.tr,
                            isSelected: isSameDay(
                              selectedDate,
                              now.subtract(const Duration(days: 1)),
                            ),
                            isDark: isDark,
                            onTap: () => setQuickDate(1),
                          ),
                          _QuickDateChip(
                            label: 'tx_edit_2days_ago'.tr,
                            isSelected: isSameDay(
                              selectedDate,
                              now.subtract(const Duration(days: 2)),
                            ),
                            isDark: isDark,
                            onTap: () => setQuickDate(2),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  ).whenComplete(() {
    Future.delayed(const Duration(milliseconds: 400), () {
      amountController.dispose();
      noteController.dispose();
    });
  });
}

class _QuickDateChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;

  const _QuickDateChip({
    required this.label,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isSelected
        ? (isDark ? Colors.white : AppColors.textPrimary)
        : (isDark ? const Color(0xFF1C1C1F) : const Color(0xFFF4F4F5));
    final fg = isSelected
        ? (isDark ? Colors.black : Colors.white)
        : (isDark ? AppColors.textSecondaryDark : AppColors.textSecondary);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(100),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: fg,
          ),
        ),
      ),
    );
  }
}

class _IdrThousandsFormatter extends TextInputFormatter {
  static final _formatter = NumberFormat.decimalPattern('id_ID');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }
    final numVal = int.tryParse(digits);
    if (numVal == null) return oldValue;
    final formatted = _formatter.format(numVal);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}
