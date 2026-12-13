import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/firestore_service.dart';
import '../services/connectivity_service.dart';
import '../models/wallet_model.dart';
import '../models/transaction_model.dart';
import '../utils/app_theme.dart';
import '../utils/ui_helper.dart';
import '../utils/tone_dictionary.dart';
import '../l10n/app_strings.dart';
import '../utils/currency_formatter.dart';
import '../utils/category_matcher.dart';

class AddTransactionScreen extends StatefulWidget {
  final double? initialAmount;
  final String? initialNote;
  final String? initialCategory;
  final String? initialType;

  const AddTransactionScreen({
    super.key,
    this.initialAmount,
    this.initialNote,
    this.initialCategory,
    this.initialType,
  });

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  final FirestoreService _firestoreService = FirestoreService();
  final String _uid = FirebaseAuth.instance.currentUser!.uid;
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  Timer? _debounceTimer;
  StreamSubscription<List<WalletModel>>? _walletsSub;

  String _selectedType = 'expense';
  String? _selectedCategory;
  String? _selectedWalletId;
  String? _targetWalletId;
  bool _isLoading = false;
  List<WalletModel> _wallets = [];
  final Map<String, int> _usageMap = {};

  @override
  void initState() {
    super.initState();
    // Pre-fill if values are passed
    if (widget.initialAmount != null) {
      _amountController.text = widget.initialAmount!.toInt().toString();
    }
    if (widget.initialNote != null) _noteController.text = widget.initialNote!;

    // Safer category pre-fill: only set if it exists in the available list for the selected type
    if (widget.initialType != null) _selectedType = widget.initialType!;
    final availableCategories =
        TransactionCategory.getCategoriesForType(_selectedType);
    if (widget.initialCategory != null &&
        availableCategories.contains(widget.initialCategory)) {
      _selectedCategory = widget.initialCategory;
    }

    _noteController.addListener(_onNoteChanged);
    _loadWallets();
  }

  void _onNoteChanged() {
    if (_debounceTimer?.isActive ?? false) _debounceTimer!.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 600), () {
      if (_noteController.text.isNotEmpty && _selectedCategory == null) {
        final matched = CategoryMatcher.matchCategory(_noteController.text);
        if (matched != null) {
          final categories =
              TransactionCategory.getCategoriesForType(_selectedType);
          if (categories.contains(matched)) {
            setState(() => _selectedCategory = matched);
          }
        }
      }
    });
  }

  Future<void> _loadWallets() async {
    try {
      final txSnapshot = await FirebaseFirestore.instance
          .collection('transactions')
          .where('createdBy', isEqualTo: _uid)
          .limit(100)
          .get();

      for (var doc in txSnapshot.docs) {
        final data = doc.data();
        final wId = data['walletId'] as String?;
        final tId = data['targetWalletId'] as String?;
        if (wId != null && wId.isNotEmpty) {
          _usageMap[wId] = (_usageMap[wId] ?? 0) + 1;
        }
        if (tId != null && tId.isNotEmpty) {
          _usageMap[tId] = (_usageMap[tId] ?? 0) + 1;
        }
      }
    } catch (_) {}

    _walletsSub?.cancel();
    _walletsSub = _firestoreService.getWalletsStream(_uid).listen((wallets) {
      if (mounted) {
        // Sort wallets based on frequency of usage (most frequently used first)
        wallets.sort((a, b) {
          final countA = _usageMap[a.id] ?? 0;
          final countB = _usageMap[b.id] ?? 0;
          if (countA != countB) {
            return countB.compareTo(countA);
          }
          return a.walletName.compareTo(b.walletName);
        });

        setState(() {
          _wallets = wallets;
          if (_selectedWalletId == null && wallets.isNotEmpty) {
            _selectedWalletId = wallets.first.id;
          }
          if (_targetWalletId == null && wallets.length > 1) {
            _targetWalletId = wallets[1].id;
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _walletsSub?.cancel();
    _amountController.dispose();
    _noteController.dispose();
    _debounceTimer?.cancel();
    super.dispose();
  }

  Future<void> _saveTransaction() async {
    final amountText = _amountController.text.replaceAll(RegExp(r'[^0-9]'), '');
    
    if (_selectedType == 'transfer') {
      if (amountText.isEmpty ||
          _selectedWalletId == null ||
          _targetWalletId == null) {
        UIHelper.showErrorSnackBar(context, 'Lengkapi semua field yaa!');
        return;
      }
      if (_selectedWalletId == _targetWalletId) {
        UIHelper.showErrorSnackBar(context, 'Dompet asal dan tujuan tidak boleh sama!');
        return;
      }
    } else {
      if (amountText.isEmpty ||
          _selectedCategory == null ||
          _selectedWalletId == null) {
        UIHelper.showErrorSnackBar(context, 'Lengkapi semua field yaa!');
        return;
      }
    }

    if (_isLoading) return;

    setState(() => _isLoading = true);

    try {
      final isOnline = await ConnectivityService.isOnline();
      final transaction = TransactionModel(
        id: '',
        walletId: _selectedWalletId!,
        amount: double.parse(amountText),
        type: _selectedType,
        category: _selectedType == 'transfer' ? 'Pindah Dana' : _selectedCategory!,
        note: _noteController.text.trim(),
        createdBy: _uid,
        createdByName:
            FirebaseAuth.instance.currentUser?.displayName ?? 'Anonim',
        date: DateTime.now(),
        targetWalletId: _selectedType == 'transfer' ? _targetWalletId : null,
      );

      if (!isOnline) {
        // Mode Offline: Langsung simpan ke cache dan tutup
        _firestoreService.addTransaction(
            transaction); // Jangan di-await agar tidak nge-hang jika stream error
        if (mounted) {
          Navigator.pop(context);
          UIHelper.showInfoSnackBar(context, 'Transaksi disimpan offline');
        }
        return;
      }

      // Mode Online: Tunggu konfirmasi (timeout if necessary)
      await _firestoreService.addTransaction(transaction).timeout(
            const Duration(seconds: 10),
            onTimeout: () =>
                throw TimeoutException('Gagal menghubungi server.'),
          );

      if (mounted) {
        Navigator.pop(context);
        UIHelper.showSuccessSnackBar(
            context, ToneManager.t('snack_tx_success'));
      }
    } catch (e) {
      if (mounted) {
        final errorMsg = e is TimeoutException
            ? 'Koneksi lambat, transaksi akan disinkronkan di latar belakang.'
            : 'Gagal simpan: ${e.toString()}';

        if (e is TimeoutException) {
          Navigator.pop(context);
          UIHelper.showInfoSnackBar(context, errorMsg);
        } else {
          UIHelper.showErrorSnackBar(context, errorMsg);
        }
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Color _activeSemanticColor(bool isDark) {
    if (_selectedType == 'expense') {
      return isDark ? AppColors.pastelCoral : const Color(0xFFDC2626);
    }
    if (_selectedType == 'income') {
      return isDark ? AppColors.pastelMint : const Color(0xFF047857);
    }
    return isDark ? AppColors.pastelSky : const Color(0xFF0369A1);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = ToneManager.isEnglish;
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final sheetBg = isDark ? const Color(0xFF121214) : Colors.white;
    final cardBg = isDark ? AppColors.surfaceDark : const Color(0xFFF4F4F5);
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final activeColor = _activeSemanticColor(isDark);

    final sourceWalletName = _selectedWalletId == null
        ? (_selectedType == 'transfer'
            ? (isEn ? 'Select source wallet' : 'Pilih dompet asal')
            : (isEn ? 'Select wallet' : 'Pilih dompet'))
        : _wallets
            .firstWhere(
              (w) => w.id == _selectedWalletId,
              orElse: () => WalletModel(
                id: '',
                walletName: _selectedType == 'transfer'
                    ? (isEn ? 'Select source wallet' : 'Pilih dompet asal')
                    : (isEn ? 'Select wallet' : 'Pilih dompet'),
                type: '',
                balance: 0,
                owner: '',
                createdAt: DateTime.now(),
                members: [],
              ),
            )
            .walletName;

    final targetWalletName = _targetWalletId == null
        ? (isEn ? 'Select destination wallet' : 'Pilih dompet tujuan')
        : _wallets
            .firstWhere(
              (w) => w.id == _targetWalletId,
              orElse: () => WalletModel(
                id: '',
                walletName: isEn
                    ? 'Select destination wallet'
                    : 'Pilih dompet tujuan',
                type: '',
                balance: 0,
                owner: '',
                createdAt: DateTime.now(),
                members: [],
              ),
            )
            .walletName;

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom +
            (bottomPadding > 0 ? bottomPadding + 12 : 24),
      ),
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF3F3F46)
                      : const Color(0xFFD4D4D8),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Header Row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  isEn ? 'Add Transaction' : 'Tambah Transaksi',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: textPrimary,
                  ),
                ),
                IconButton(
                  tooltip: isEn ? 'Close' : 'Tutup',
                  icon: const Icon(CupertinoIcons.xmark_circle_fill, size: 22),
                  color: textSecondary,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Type segmented control
            _buildTypeToggle(isDark, isEn),
            const SizedBox(height: 16),

            // Amount card with visible label
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: borderColor, width: 0.8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isEn ? 'Amount' : 'Nominal',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _amountController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.0,
                      color: activeColor,
                    ),
                    decoration: InputDecoration(
                      hintText: '0',
                      hintStyle: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.0,
                        color: textSecondary.withOpacity(0.45),
                      ),
                      prefixIcon: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text(
                          'Rp',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                            color: activeColor,
                          ),
                        ),
                      ),
                      prefixIconConstraints:
                          const BoxConstraints(minWidth: 0, minHeight: 0),
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Grouped Details Card (AppliQ Style: Category, Wallet(s), Note)
            Material(
              color: cardBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: borderColor, width: 0.8),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_selectedType != 'transfer') ...[
                    _buildSelectorRow(
                      icon: _selectedCategory == null
                          ? CupertinoIcons.square_grid_2x2
                          : TransactionCategory.getIconForCategory(
                              _selectedCategory!),
                      iconColor: _selectedCategory == null
                          ? textSecondary
                          : activeColor,
                      label: _selectedCategory?.trCategory ??
                          (isEn ? 'Select category' : 'Pilih kategori'),
                      isPlaceholder: _selectedCategory == null,
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                      onTap: _showCategoryPicker,
                    ),
                    Divider(
                      height: 1,
                      thickness: 0.8,
                      indent: 50,
                      color: borderColor,
                    ),
                  ],
                  _buildSelectorRow(
                    icon: CupertinoIcons.creditcard,
                    iconColor: isDark
                        ? AppColors.pastelMint
                        : const Color(0xFF047857),
                    label: sourceWalletName,
                    isPlaceholder: _selectedWalletId == null,
                    trailingHint: _selectedType == 'transfer'
                        ? (isEn ? 'From' : 'Asal')
                        : null,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                    onTap: () => _showWalletPicker(isSource: true),
                  ),
                  if (_selectedType == 'transfer') ...[
                    Divider(
                      height: 1,
                      thickness: 0.8,
                      indent: 50,
                      color: borderColor,
                    ),
                    _buildSelectorRow(
                      icon: CupertinoIcons.creditcard_fill,
                      iconColor: isDark
                          ? AppColors.pastelSky
                          : const Color(0xFF0369A1),
                      label: targetWalletName,
                      isPlaceholder: _targetWalletId == null,
                      trailingHint: isEn ? 'To' : 'Tujuan',
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                      onTap: () => _showWalletPicker(isSource: false),
                    ),
                  ],
                  Divider(
                    height: 1,
                    thickness: 0.8,
                    indent: 50,
                    color: borderColor,
                  ),
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          CupertinoIcons.doc_text,
                          size: 20,
                          color: textSecondary,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: TextField(
                            controller: _noteController,
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w500,
                            ),
                            decoration: InputDecoration(
                              hintText: isEn
                                  ? 'Note (optional)'
                                  : 'Catatan (opsional)',
                              hintStyle: TextStyle(
                                color: textSecondary,
                                fontSize: 14.5,
                              ),
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Save button (AppliQ Neo-Pastel Lime in dark / Obsidian in light)
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: _isLoading ? null : _saveTransaction,
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      isDark ? AppColors.pastelLime : AppColors.surfaceDark,
                  foregroundColor:
                      isDark ? AppColors.textOnPastel : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(100),
                  ),
                  elevation: 0,
                ),
                child: _isLoading
                    ? SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: isDark ? AppColors.textOnPastel : Colors.white,
                        ),
                      )
                    : Text(
                        isEn ? 'Save Transaction' : 'Simpan Transaksi',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectorRow({
    required IconData icon,
    required Color iconColor,
    required String label,
    required bool isPlaceholder,
    required Color textPrimary,
    required Color textSecondary,
    required VoidCallback onTap,
    String? trailingHint,
  }) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Icon(icon, color: iconColor, size: 20),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight:
                        isPlaceholder ? FontWeight.w500 : FontWeight.w600,
                    letterSpacing: -0.2,
                    color: isPlaceholder ? textSecondary : textPrimary,
                  ),
                ),
              ),
              if (trailingHint != null) ...[
                const SizedBox(width: 8),
                Text(
                  trailingHint,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: textSecondary,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Icon(
                CupertinoIcons.chevron_right,
                size: 16,
                color: textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTypeToggle(bool isDark, bool isEn) {
    final containerBg =
        isDark ? AppColors.surfaceDark : const Color(0xFFF4F4F5);
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: containerBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: 0.8),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildTypeButton(
              type: 'expense',
              label: isEn ? 'Expense' : 'Pengeluaran',
              icon: CupertinoIcons.arrow_up_right,
              accentColor:
                  isDark ? AppColors.pastelCoral : const Color(0xFFDC2626),
              isDark: isDark,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _buildTypeButton(
              type: 'income',
              label: isEn ? 'Income' : 'Pemasukan',
              icon: CupertinoIcons.arrow_down_left,
              accentColor:
                  isDark ? AppColors.pastelMint : const Color(0xFF047857),
              isDark: isDark,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _buildTypeButton(
              type: 'transfer',
              label: isEn ? 'Transfer' : 'Transfer',
              icon: CupertinoIcons.arrow_right_arrow_left,
              accentColor:
                  isDark ? AppColors.pastelSky : const Color(0xFF0369A1),
              isDark: isDark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTypeButton({
    required String type,
    required String label,
    required IconData icon,
    required Color accentColor,
    required bool isDark,
  }) {
    final isSelected = _selectedType == type;
    final selectedBg = isDark ? accentColor : AppColors.surfaceDark;
    final selectedFg = isDark ? AppColors.textOnPastel : Colors.white;
    final unselectedFg =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          _selectedType = type;
          _selectedCategory = type == 'transfer' ? 'Pindah Dana' : null;
        });
      },
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        constraints: const BoxConstraints(minHeight: 42),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? selectedBg : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              color: isSelected ? selectedFg : unselectedFg,
              size: 14,
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: isSelected ? selectedFg : unselectedFg,
                  fontSize: 12,
                  letterSpacing: -0.1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showCategoryPicker() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = ToneManager.isEnglish;
    final categories = TransactionCategory.getCategoriesForType(_selectedType);
    final searchController = TextEditingController();
    List<String> filteredCategories = List.from(categories);
    final activeColor = _activeSemanticColor(isDark);
    final sheetBg = isDark ? const Color(0xFF121214) : Colors.white;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final safeBottom = MediaQuery.of(context).padding.bottom;
        return StatefulBuilder(
          builder: (context, setModalState) => Container(
            height: MediaQuery.of(context).size.height * 0.72,
            decoration: BoxDecoration(
              color: sheetBg,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              children: [
                const SizedBox(height: 12),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF3F3F46)
                        : const Color(0xFFD4D4D8),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isEn ? 'Select Category' : 'Pilih Kategori',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: textPrimary,
                        ),
                      ),
                      IconButton(
                        tooltip: isEn ? 'Close' : 'Tutup',
                        icon: const Icon(CupertinoIcons.xmark_circle_fill,
                            size: 22),
                        color: textSecondary,
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: CupertinoSearchTextField(
                    controller: searchController,
                    placeholder:
                        isEn ? 'Search categories...' : 'Cari kategori...',
                    style: TextStyle(color: textPrimary),
                    onChanged: (val) {
                      setModalState(() {
                        filteredCategories = categories
                            .where((c) =>
                                c.toLowerCase().contains(val.toLowerCase()))
                            .toList();
                      });
                    },
                  ),
                ),
                const SizedBox(height: 12),

                Expanded(
                  child: filteredCategories.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(CupertinoIcons.search,
                                  size: 40, color: textSecondary),
                              const SizedBox(height: 12),
                              Text(
                                ToneManager.t('category_not_found'),
                                style: TextStyle(
                                  color: textSecondary,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: EdgeInsets.only(
                            left: 20,
                            right: 20,
                            bottom: safeBottom > 0 ? safeBottom + 24 : 24,
                          ),
                          itemCount: filteredCategories.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            thickness: 0.8,
                            indent: 34,
                            color: borderColor,
                          ),
                          itemBuilder: (context, index) {
                            final category = filteredCategories[index];
                            final isSelected = _selectedCategory == category;
                            final iconData =
                                TransactionCategory.getIconForCategory(
                                    category);

                            return InkWell(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _selectedCategory = category);
                                Navigator.pop(context);
                              },
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(minHeight: 50),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                  child: Row(
                                    children: [
                                      Icon(
                                        iconData,
                                        color: isSelected
                                            ? activeColor
                                            : textSecondary,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Text(
                                          category.trCategory,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: isSelected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: textPrimary,
                                          ),
                                        ),
                                      ),
                                      if (isSelected)
                                        Container(
                                          width: 22,
                                          height: 22,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: isDark
                                                ? Colors.white
                                                : AppColors.surfaceDark,
                                          ),
                                          child: Icon(
                                            CupertinoIcons.checkmark_alt,
                                            size: 14,
                                            color: isDark
                                                ? AppColors.surfaceDark
                                                : Colors.white,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    ).whenComplete(() {
      Future.delayed(
          const Duration(milliseconds: 400), searchController.dispose);
    });
  }

  void _showWalletPicker({bool isSource = true}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = ToneManager.isEnglish;
    final searchController = TextEditingController();
    List<WalletModel> filteredWallets = List.from(_wallets);
    final sheetBg = isDark ? const Color(0xFF121214) : Colors.white;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final accentIconColor = isSource
        ? (isDark ? AppColors.pastelMint : const Color(0xFF047857))
        : (isDark ? AppColors.pastelSky : const Color(0xFF0369A1));

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final safeBottom = MediaQuery.of(context).padding.bottom;
        return StatefulBuilder(
          builder: (context, setModalState) => Container(
            height: MediaQuery.of(context).size.height * 0.72,
            decoration: BoxDecoration(
              color: sheetBg,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              children: [
                const SizedBox(height: 12),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF3F3F46)
                        : const Color(0xFFD4D4D8),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isSource
                            ? (isEn ? 'Select Source Wallet' : 'Pilih Dompet Asal')
                            : (isEn
                                ? 'Select Destination Wallet'
                                : 'Pilih Dompet Tujuan'),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: textPrimary,
                        ),
                      ),
                      IconButton(
                        tooltip: isEn ? 'Close' : 'Tutup',
                        icon: const Icon(CupertinoIcons.xmark_circle_fill,
                            size: 22),
                        color: textSecondary,
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: CupertinoSearchTextField(
                    controller: searchController,
                    placeholder: isEn ? 'Search wallets...' : 'Cari dompet...',
                    style: TextStyle(color: textPrimary),
                    onChanged: (val) {
                      setModalState(() {
                        filteredWallets = _wallets
                            .where((w) => w.walletName
                                .toLowerCase()
                                .contains(val.toLowerCase()))
                            .toList();
                      });
                    },
                  ),
                ),
                const SizedBox(height: 12),

                Expanded(
                  child: filteredWallets.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(CupertinoIcons.creditcard,
                                  size: 40, color: textSecondary),
                              const SizedBox(height: 12),
                              Text(
                                ToneManager.t('wallet_not_found'),
                                style: TextStyle(
                                  color: textSecondary,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: EdgeInsets.only(
                            left: 20,
                            right: 20,
                            bottom: safeBottom > 0 ? safeBottom + 24 : 24,
                          ),
                          itemCount: filteredWallets.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            thickness: 0.8,
                            indent: 34,
                            color: borderColor,
                          ),
                          itemBuilder: (context, index) {
                            final wallet = filteredWallets[index];
                            final isSelected = isSource
                                ? _selectedWalletId == wallet.id
                                : _targetWalletId == wallet.id;
                            final isMostUsed = index == 0 &&
                                (_usageMap[wallet.id] ?? 0) > 0;

                            return InkWell(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  if (isSource) {
                                    _selectedWalletId = wallet.id;
                                  } else {
                                    _targetWalletId = wallet.id;
                                  }
                                });
                                Navigator.pop(context);
                              },
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(minHeight: 56),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                  child: Row(
                                    children: [
                                      Icon(
                                        CupertinoIcons.creditcard_fill,
                                        color: isSelected
                                            ? accentIconColor
                                            : textSecondary,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Wrap(
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              spacing: 8,
                                              runSpacing: 4,
                                              children: [
                                                Text(
                                                  wallet.walletName,
                                                  style: TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: isSelected
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                    color: textPrimary,
                                                  ),
                                                ),
                                                if (isMostUsed)
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: isDark
                                                          ? AppColors
                                                              .surfaceVariantDark
                                                          : const Color(
                                                              0xFFE4E4E7),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                    ),
                                                    child: Text(
                                                      isEn
                                                          ? 'Most used'
                                                          : 'Sering dipakai',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: textSecondary,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              CurrencyFormatter.formatCurrency(
                                                  wallet.balance),
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (isSelected)
                                        Container(
                                          width: 22,
                                          height: 22,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: isDark
                                                ? Colors.white
                                                : AppColors.surfaceDark,
                                          ),
                                          child: Icon(
                                            CupertinoIcons.checkmark_alt,
                                            size: 14,
                                            color: isDark
                                                ? AppColors.surfaceDark
                                                : Colors.white,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    ).whenComplete(() {
      Future.delayed(
          const Duration(milliseconds: 400), searchController.dispose);
    });
  }
}
