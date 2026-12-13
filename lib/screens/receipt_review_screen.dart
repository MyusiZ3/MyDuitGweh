import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../l10n/app_strings.dart';
import '../models/transaction_model.dart';
import '../models/wallet_model.dart';
import '../services/connectivity_service.dart';
import '../services/firestore_service.dart';
import '../services/receipt_ocr_service.dart';
import '../utils/app_theme.dart';
import '../utils/currency_formatter.dart';
import '../utils/ui_helper.dart';

class _EditableReceiptItem {
  final TextEditingController nameController;
  final TextEditingController priceController;
  String category;
  bool selected = true;
  String? merchant;

  _EditableReceiptItem({
    required String name,
    required double price,
    required this.category,
    this.merchant,
  })  : nameController = TextEditingController(text: name),
        priceController = TextEditingController(
          text: price > 0 ? price.round().toString() : '',
        );

  double get parsedPrice =>
      double.tryParse(priceController.text.replaceAll(RegExp(r'[^0-9]'), '')) ??
      0;

  void dispose() {
    nameController.dispose();
    priceController.dispose();
  }
}

class ReceiptReviewScreen extends StatefulWidget {
  final List<ReceiptData> receipts;

  const ReceiptReviewScreen({
    super.key,
    required this.receipts,
  });

  @override
  State<ReceiptReviewScreen> createState() => _ReceiptReviewScreenState();
}

class _ReceiptReviewScreenState extends State<ReceiptReviewScreen> {
  static const List<String> _expenseCategories = [
    'Makanan',
    'Belanja',
    'Transportasi',
    'Kesehatan',
    'Hiburan',
    'Tagihan',
    'Pendidikan',
    'Hobi',
    'Lainnya',
  ];

  final FirestoreService _firestoreService = FirestoreService();
  final String _uid = FirebaseAuth.instance.currentUser!.uid;
  late final Stream<List<WalletModel>> _walletsStream;

  final TextEditingController _merchantController = TextEditingController();
  final List<_EditableReceiptItem> _items = [];

  String? _selectedWalletId;
  bool _splitPerItem = true;
  bool _isSaving = false;
  double _receiptGrandTotal = 0;
  DateTime _receiptDate = DateTime.now();

  @override
  void initState() {
    super.initState();
    _walletsStream = _firestoreService.getWalletsStream(_uid);

    final merchants = <String>{};
    for (final r in widget.receipts) {
      if (r.merchant != null && r.merchant!.trim().isNotEmpty) {
        merchants.add(r.merchant!.trim());
      }
      if (r.amount != null && r.amount! > 0) {
        _receiptGrandTotal += r.amount!;
      }
      if (r.date != null) {
        _receiptDate = r.date!;
      }

      if (r.items.isNotEmpty) {
        for (final item in r.items) {
          _items.add(_EditableReceiptItem(
            name: item.qty > 1 ? '${item.name} (${item.qty}x)' : item.name,
            price: item.price,
            category: _normalizeCategory(item.category),
            merchant: item.merchant ?? r.merchant,
          ));
        }
      } else if (r.amount != null && r.amount! > 0) {
        _items.add(_EditableReceiptItem(
          name: r.merchant?.isNotEmpty == true ? r.merchant! : 'Belanja',
          price: r.amount!,
          category: _normalizeCategory(r.category ?? 'Belanja'),
          merchant: r.merchant,
        ));
      }
    }

    _merchantController.text = merchants.join(', ');
    if (_items.isEmpty) {
      _addEmptyItem();
    }
  }

  String _normalizeCategory(String raw) {
    for (final c in _expenseCategories) {
      if (c.toLowerCase() == raw.trim().toLowerCase()) return c;
    }
    return 'Belanja';
  }

  @override
  void dispose() {
    _merchantController.dispose();
    for (final item in _items) {
      item.dispose();
    }
    super.dispose();
  }

  double get _selectedTotal {
    double sum = 0;
    for (final item in _items) {
      if (item.selected) sum += item.parsedPrice;
    }
    return sum;
  }

  int get _selectedValidCount =>
      _items.where((i) => i.selected && i.parsedPrice > 0).length;

  void _addEmptyItem() {
    HapticFeedback.selectionClick();
    setState(() {
      _items.add(_EditableReceiptItem(
        name: '',
        price: 0,
        category: 'Belanja',
        merchant: _merchantController.text.trim().isNotEmpty
            ? _merchantController.text.trim()
            : null,
      ));
    });
  }

  void _removeItem(int index) {
    HapticFeedback.selectionClick();
    setState(() {
      final removed = _items.removeAt(index);
      Future.delayed(const Duration(milliseconds: 300), removed.dispose);
    });
  }

  /// Proportionally adjust selected items so their sum matches `_receiptGrandTotal`
  /// (handles global receipt discounts or tax/service charges cleanly).
  void _prorateDifference() {
    final valid = _items.where((i) => i.selected && i.parsedPrice > 0).toList();
    if (valid.isEmpty || _receiptGrandTotal <= 0) return;

    final currentSum = valid.fold<double>(0, (s, i) => s + i.parsedPrice);
    if (currentSum <= 0) return;

    HapticFeedback.mediumImpact();
    double allocated = 0;
    setState(() {
      for (int i = 0; i < valid.length; i++) {
        final item = valid[i];
        double adjusted;
        if (i == valid.length - 1) {
          adjusted = (_receiptGrandTotal - allocated).roundToDouble();
        } else {
          adjusted = ((item.parsedPrice / currentSum) * _receiptGrandTotal)
              .roundToDouble();
          allocated += adjusted;
        }
        if (adjusted < 0) adjusted = 0;
        item.priceController.text = adjusted.toInt().toString();
      }
    });
  }

  void _showCategoryPicker(_EditableReceiptItem item) {
    HapticFeedback.selectionClick();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final sheetBg = isDark ? const Color(0xFF141416) : Colors.white;
        final borderColor =
            isDark ? AppColors.borderDark : AppColors.borderLight;
        final textPrimary =
            isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;

        return Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: borderColor)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
                  const SizedBox(height: 14),
                  Text(
                    'review_pick_category'.tr,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _expenseCategories.map((cat) {
                      final isSelected = item.category == cat;
                      return GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => item.category = cat);
                          Navigator.pop(ctx);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? (isDark
                                    ? AppColors.pastelLime
                                    : AppColors.textPrimary)
                                : (isDark
                                    ? AppColors.surfaceDark
                                    : const Color(0xFFF4F4F5)),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color:
                                  isSelected ? Colors.transparent : borderColor,
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                TransactionCategory.getIconForCategory(cat),
                                size: 15,
                                color: isSelected
                                    ? (isDark
                                        ? AppColors.textOnPastel
                                        : Colors.white)
                                    : textPrimary.withOpacity(0.75),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                cat.trCategory,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: isSelected
                                      ? (isDark
                                          ? AppColors.textOnPastel
                                          : Colors.white)
                                      : textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _saveTransactions() async {
    if (_isSaving) return;
    if (_selectedWalletId == null) {
      UIHelper.showErrorSnackBar(context, 'review_no_wallet'.tr);
      return;
    }

    final validItems =
        _items.where((i) => i.selected && i.parsedPrice > 0).toList();
    if (validItems.isEmpty) {
      UIHelper.showErrorSnackBar(context, 'review_no_items'.tr);
      return;
    }

    setState(() => _isSaving = true);
    HapticFeedback.mediumImpact();

    try {
      final isOnline = await ConnectivityService.isOnline();
      final userName =
          FirebaseAuth.instance.currentUser?.displayName ?? 'chat_anonymous'.tr;
      final merchantText = _merchantController.text.trim();
      final txDate = DateTime(
        _receiptDate.year,
        _receiptDate.month,
        _receiptDate.day,
        DateTime.now().hour,
        DateTime.now().minute,
      );

      final List<TransactionModel> toSave = [];

      if (_splitPerItem) {
        for (final item in validItems) {
          final itemName = item.nameController.text.trim().isNotEmpty
              ? item.nameController.text.trim()
              : item.category.trCategory;
          final merchantTag = (item.merchant?.trim().isNotEmpty == true)
              ? item.merchant!.trim()
              : merchantText;
          final note = merchantTag.isNotEmpty &&
                  !itemName.toLowerCase().contains(merchantTag.toLowerCase())
              ? '$itemName ($merchantTag)'
              : itemName;

          toSave.add(TransactionModel(
            id: '',
            walletId: _selectedWalletId!,
            amount: item.parsedPrice,
            type: 'expense',
            category: item.category,
            note: note,
            createdBy: _uid,
            createdByName: userName,
            date: txDate,
          ));
        }
      } else {
        final totalAmt =
            validItems.fold<double>(0, (s, i) => s + i.parsedPrice);
        final itemNames = validItems
            .map((i) => i.nameController.text.trim())
            .where((n) => n.isNotEmpty)
            .take(5)
            .join(', ');
        final note = merchantText.isNotEmpty
            ? (itemNames.isNotEmpty
                ? '$merchantText: $itemNames'
                : merchantText)
            : itemNames;

        toSave.add(TransactionModel(
          id: '',
          walletId: _selectedWalletId!,
          amount: totalAmt,
          type: 'expense',
          category: validItems.first.category,
          note: note,
          createdBy: _uid,
          createdByName: userName,
          date: txDate,
        ));
      }

      if (!isOnline) {
        for (final tx in toSave) {
          _firestoreService.addTransaction(tx);
        }
        if (mounted) {
          Navigator.pop(context, true);
          UIHelper.showInfoSnackBar(context, 'toast_tx_saved_offline'.tr);
        }
        return;
      }

      await Future.wait(
        toSave.map((tx) => _firestoreService.addTransaction(tx)),
      ).timeout(const Duration(seconds: 15));

      if (mounted) {
        Navigator.pop(context, true);
        UIHelper.showSuccessSnackBar(
          context,
          'review_saved_multi'.trParams({'count': '${toSave.length}'}),
        );
      }
    } catch (e) {
      if (mounted) {
        if (e is TimeoutException) {
          Navigator.pop(context, true);
          UIHelper.showInfoSnackBar(context, 'toast_tx_slow_sync'.tr);
        } else {
          UIHelper.showErrorSnackBar(
            context,
            'toast_tx_save_failed'.trParams({'error': '$e'}),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final surface = isDark ? AppColors.surfaceDark : AppColors.surface;
    final border = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final accentBg = isDark ? AppColors.pastelLime : AppColors.textPrimary;
    final accentFg = isDark ? AppColors.textOnPastel : Colors.white;

    final selectedTotal = _selectedTotal;
    final diff = (_receiptGrandTotal > 0)
        ? (_receiptGrandTotal - selectedTotal).round()
        : 0;
    final hasDiff = _receiptGrandTotal > 0 && diff.abs() >= 100;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(
          'review_title'.tr,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            color: textPrimary,
          ),
        ),
        leading: IconButton(
          icon: Icon(CupertinoIcons.xmark, size: 20, color: textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                // Merchant + Wallet Card
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: border, width: 0.8),
                  ),
                  child: Column(
                    children: [
                      // Merchant Input
                      Row(
                        children: [
                          Icon(CupertinoIcons.bag,
                              size: 18, color: textSecondary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _merchantController,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: textPrimary,
                              ),
                              decoration: InputDecoration(
                                hintText: 'review_merchant_hint'.tr,
                                hintStyle: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: textSecondary,
                                ),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                                isDense: true,
                                contentPadding:
                                    const EdgeInsets.symmetric(vertical: 6),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Divider(height: 18, color: border),
                      // Wallet Selector
                      StreamBuilder<List<WalletModel>>(
                        stream: _walletsStream,
                        builder: (context, snapshot) {
                          final wallets = (snapshot.data ?? [])
                              .where((w) => !w.isDebt)
                              .toList();
                          if (wallets.isEmpty) {
                            return Row(
                              children: [
                                Icon(CupertinoIcons.creditcard,
                                    size: 18, color: textSecondary),
                                const SizedBox(width: 10),
                                Text(
                                  'sub_no_wallet'.tr,
                                  style: TextStyle(
                                      fontSize: 13.5, color: textSecondary),
                                ),
                              ],
                            );
                          }
                          _selectedWalletId ??= wallets.first.id;
                          final activeWallet = wallets.firstWhere(
                            (w) => w.id == _selectedWalletId,
                            orElse: () => wallets.first,
                          );

                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _showWalletPicker(wallets),
                            child: Row(
                              children: [
                                Icon(CupertinoIcons.creditcard,
                                    size: 18, color: textSecondary),
                                const SizedBox(width: 10),
                                Text(
                                  'review_wallet_label'.tr,
                                  style: TextStyle(
                                      fontSize: 13, color: textSecondary),
                                ),
                                const Spacer(),
                                Text(
                                  activeWallet.walletName,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Icon(CupertinoIcons.chevron_down,
                                    size: 14, color: textSecondary),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // Math Sanity Check Banner (only if differs from receipt total)
                if (hasDiff)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.pastelAmber
                          .withOpacity(isDark ? 0.12 : 0.18),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.pastelAmber.withOpacity(0.35),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          CupertinoIcons.exclamationmark_circle,
                          size: 17,
                          color: isDark
                              ? AppColors.pastelAmber
                              : const Color(0xFFB45309),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'review_diff_warning'.trParams({
                              'diff': CurrencyFormatter.formatCurrency(
                                  diff.abs().toDouble()),
                            }),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? AppColors.pastelAmber
                                  : const Color(0xFF92400E),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: _prorateDifference,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.pastelAmber
                                  : const Color(0xFF92400E),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'review_diff_adjust'.tr,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? AppColors.textOnPastel
                                    : Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Save Mode Toggle (Per Item vs Combine)
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: border, width: 0.8),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _splitPerItem = true);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            decoration: BoxDecoration(
                              color: _splitPerItem
                                  ? (isDark
                                      ? Colors.white
                                      : AppColors.textPrimary)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'review_mode_split'
                                  .trParams({'count': '$_selectedValidCount'}),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: _splitPerItem
                                    ? (isDark
                                        ? AppColors.textOnPastel
                                        : Colors.white)
                                    : textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _splitPerItem = false);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            decoration: BoxDecoration(
                              color: !_splitPerItem
                                  ? (isDark
                                      ? Colors.white
                                      : AppColors.textPrimary)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'review_mode_combine'.tr,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: !_splitPerItem
                                    ? (isDark
                                        ? AppColors.textOnPastel
                                        : Colors.white)
                                    : textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 18),

                // Section Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        'review_items_section'.tr,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: textSecondary,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: _addEmptyItem,
                      child: Row(
                        children: [
                          Icon(
                            CupertinoIcons.plus,
                            size: 14,
                            color: isDark
                                ? AppColors.pastelLime
                                : AppColors.textPrimary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'review_add_item'.tr,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? AppColors.pastelLime
                                  : AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Editable Item Rows
                ...List.generate(_items.length, (idx) {
                  final item = _items[idx];
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: item.selected ? border : border.withOpacity(0.4),
                        width: 0.8,
                      ),
                    ),
                    child: Opacity(
                      opacity: item.selected ? 1.0 : 0.48,
                      child: Column(
                        children: [
                          Row(
                            children: [
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(
                                      () => item.selected = !item.selected);
                                },
                                child: Container(
                                  width: 22,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    color: item.selected
                                        ? accentBg
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(
                                      color: item.selected
                                          ? Colors.transparent
                                          : textSecondary,
                                      width: 1.4,
                                    ),
                                  ),
                                  child: item.selected
                                      ? Icon(
                                          CupertinoIcons.checkmark_alt,
                                          size: 14,
                                          color: accentFg,
                                        )
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: item.nameController,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: 'review_item_name_hint'.tr,
                                    hintStyle: TextStyle(
                                      fontSize: 13.5,
                                      color: textSecondary,
                                    ),
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    filled: false,
                                    isDense: true,
                                    contentPadding:
                                        const EdgeInsets.symmetric(vertical: 4),
                                  ),
                                ),
                              ),
                              if (_items.length > 1)
                                GestureDetector(
                                  onTap: () => _removeItem(idx),
                                  child: Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: Icon(
                                      CupertinoIcons.xmark,
                                      size: 15,
                                      color: textSecondary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              const SizedBox(width: 32),
                              // Category Pill
                              GestureDetector(
                                onTap: () => _showCategoryPicker(item),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? Colors.white.withOpacity(0.06)
                                        : Colors.black.withOpacity(0.05),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        TransactionCategory.getIconForCategory(
                                            item.category),
                                        size: 13,
                                        color: textPrimary.withOpacity(0.8),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        item.category.trCategory,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: textPrimary,
                                        ),
                                      ),
                                      const SizedBox(width: 3),
                                      Icon(
                                        CupertinoIcons.chevron_down,
                                        size: 11,
                                        color: textSecondary,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const Spacer(),
                              // Editable Price Input
                              Container(
                                width: 122,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF141416)
                                      : const Color(0xFFF4F4F5),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: border, width: 0.7),
                                ),
                                child: Row(
                                  children: [
                                    Text(
                                      'Rp',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: textSecondary,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: TextField(
                                        controller: item.priceController,
                                        keyboardType: TextInputType.number,
                                        textAlign: TextAlign.end,
                                        inputFormatters: [
                                          FilteringTextInputFormatter
                                              .digitsOnly,
                                        ],
                                        onChanged: (_) => setState(() {}),
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                          color: textPrimary,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures()
                                          ],
                                        ),
                                        decoration: InputDecoration(
                                          hintText: '0',
                                          hintStyle: TextStyle(
                                            color: textSecondary,
                                            fontSize: 13,
                                          ),
                                          border: InputBorder.none,
                                          enabledBorder: InputBorder.none,
                                          focusedBorder: InputBorder.none,
                                          filled: false,
                                          isDense: true,
                                          contentPadding: EdgeInsets.zero,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),

          // Sticky Bottom Summary + Save Button
          Container(
            padding: EdgeInsets.fromLTRB(
              20,
              14,
              20,
              MediaQuery.of(context).padding.bottom > 0
                  ? MediaQuery.of(context).padding.bottom + 12
                  : 20,
            ),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF121214) : Colors.white,
              border: Border(top: BorderSide(color: border, width: 0.8)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'review_total_selected'.tr,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: textSecondary,
                      ),
                    ),
                    Text(
                      CurrencyFormatter.formatCurrency(selectedTotal),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        color: textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: (_isSaving || _selectedValidCount == 0)
                        ? null
                        : _saveTransactions,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accentBg,
                      foregroundColor: accentFg,
                      disabledBackgroundColor:
                          isDark ? Colors.white12 : Colors.black12,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: _isSaving
                        ? CupertinoActivityIndicator(color: accentFg)
                        : Text(
                            _splitPerItem
                                ? 'review_save_split'
                                    .trParams({'count': '$_selectedValidCount'})
                                : 'review_save_combine'.tr,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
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

  void _showWalletPicker(List<WalletModel> wallets) {
    HapticFeedback.selectionClick();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final sheetBg = isDark ? const Color(0xFF141416) : Colors.white;
        final border = isDark ? AppColors.borderDark : AppColors.borderLight;
        final textPrimary =
            isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
        final textSecondary =
            isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

        return Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: border)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
                  const SizedBox(height: 14),
                  Text(
                    'wallet_pick_title'.tr,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...wallets.map((w) {
                    final isSelected = w.id == _selectedWalletId;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      leading: Icon(
                        CupertinoIcons.creditcard,
                        color: isSelected
                            ? (isDark
                                ? AppColors.pastelLime
                                : AppColors.textPrimary)
                            : textSecondary,
                        size: 20,
                      ),
                      title: Text(
                        w.walletName,
                        style: TextStyle(
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        CurrencyFormatter.formatCurrency(w.balance),
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                      trailing: isSelected
                          ? Icon(
                              CupertinoIcons.checkmark_alt,
                              color: isDark
                                  ? AppColors.pastelLime
                                  : AppColors.textPrimary,
                            )
                          : null,
                      onTap: () {
                        setState(() => _selectedWalletId = w.id);
                        Navigator.pop(ctx);
                      },
                    );
                  }),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
