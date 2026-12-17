import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/firestore_service.dart';
import '../services/connectivity_service.dart';
import '../models/wallet_model.dart';
import '../models/transaction_model.dart';
import '../models/debt_model.dart';
import '../services/debt_service.dart';
import '../models/subscription_model.dart';
import '../services/subscription_service.dart';
import '../widgets/shimmer_loading.dart';
import '../utils/app_theme.dart';
import '../utils/currency_formatter.dart';
import '../utils/ui_helper.dart';
import '../utils/tone_dictionary.dart';
import '../l10n/app_strings.dart';
import '../utils/debouncer.dart';
import 'package:intl/intl.dart';
import 'package:flutter/services.dart';
import '../widgets/bottom_sheets/create_wallet_sheet.dart';
import '../widgets/bottom_sheets/edit_transaction_sheet.dart';
import '../widgets/bottom_sheets/wallet_icon_picker_sheet.dart';
import '../widgets/empty_state_widget.dart';
import '../widgets/wallet/subscription_card.dart';
import '../widgets/wallet/keep_alive_wrapper.dart';
import '../widgets/wallet/slidable_delete_tile.dart';
import '../widgets/wallet/expandable_transaction_tile.dart';
import '../widgets/wallet/unified_wallet_group_card.dart';
import '../widgets/wallet/wallet_icon_avatar.dart';
import '../widgets/wallet/debt_card.dart';
import '../widgets/notched_section_card.dart';
import '../utils/wallet_icon_catalog.dart';

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  WalletScreenState createState() => WalletScreenState();
}

class WalletScreenState extends State<WalletScreen>
    with SingleTickerProviderStateMixin {
  final FirestoreService _firestoreService = FirestoreService();
  final DebtService _debtService = DebtService();
  final SubscriptionService _subscriptionService = SubscriptionService();
  final String _uid = FirebaseAuth.instance.currentUser!.uid;

  // Search State
  final TextEditingController _searchController = TextEditingController();
  final Debouncer _searchDebouncer =
      Debouncer(delay: const Duration(milliseconds: 250));
  String _searchQuery = "";
  bool _isSearchOpen = false;
  late TabController _tabController;
  int _currentTabIndex = 0;

  // Cached Stream variables to prevent rebuild/flashing issues
  StreamSubscription<List<WalletModel>>? _walletsSub;
  final StreamController<List<WalletModel>> _walletsBroadcast =
      StreamController<List<WalletModel>>.broadcast();
  List<WalletModel>? _latestWallets;
  late Stream<List<WalletModel>> _walletsStream;
  late Stream<List<DebtModel>> _debtsStream;
  late Stream<List<SubscriptionModel>> _subscriptionsStream;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(() {
      if (mounted && _tabController.index != _currentTabIndex) {
        setState(() {
          _currentTabIndex = _tabController.index;
        });
      }
    });

    // Single Firestore listener with cached latest snapshot so late tabs/modals render immediately
    _walletsStream = _walletsBroadcast.stream;
    _walletsSub = _firestoreService.getWalletsStream(_uid).listen(
      (wallets) {
        _latestWallets = wallets;
        if (!_walletsBroadcast.isClosed) {
          _walletsBroadcast.add(wallets);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!_walletsBroadcast.isClosed) {
          _walletsBroadcast.addError(error, stackTrace);
        }
      },
    );
    _debtsStream = _debtService.getUserDebts(_uid);
    _subscriptionsStream = _subscriptionService.getSubscriptionsStream(_uid);
  }

  @override
  void dispose() {
    _walletsSub?.cancel();
    _walletsBroadcast.close();
    _searchDebouncer.dispose();
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  // Method to reset search when leaving screen
  void resetSearch() {
    if (mounted) {
      setState(() {
        _searchController.clear();
        _searchQuery = "";
        _isSearchOpen = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildHeader(context, isDark),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                physics: const BouncingScrollPhysics(),
                children: [
                  KeepAliveWrapper(child: _buildPersonalTab(context)),
                  KeepAliveWrapper(child: _buildSharedTab(context)),
                  KeepAliveWrapper(child: _buildDebtTab(context)),
                  KeepAliveWrapper(child: _buildSubscriptionTab(context)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool isDark) {
    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    ToneManager.t('wallet_list_title'),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 24,
                      letterSpacing: -0.8,
                      color: isDark
                          ? AppColors.textPrimaryDark
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
                _buildHeaderActions(context, isDark),
              ],
            ),
          ),
          if (_isSearchOpen) ...[
            _buildSearchBar(context, isDark),
            const SizedBox(height: 8),
          ],
          _buildSegmentedControl(context, isDark),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildCircularIconButton({
    required IconData icon,
    required VoidCallback onPressed,
    required bool isDark,
    bool isActive = false,
    bool isPrimaryAccent = false,
  }) {
    final bg = isPrimaryAccent
        ? (isDark ? AppColors.pastelLime : AppColors.textPrimary)
        : isActive
            ? (isDark ? Colors.white : AppColors.textPrimary)
            : (isDark ? AppColors.surfaceDark : AppColors.surface);
    final iconColor = isPrimaryAccent
        ? (isDark ? AppColors.textOnPastel : Colors.white)
        : isActive
            ? (isDark ? AppColors.textOnPastel : Colors.white)
            : (isDark ? AppColors.textPrimaryDark : AppColors.textPrimary);

    return Container(
      margin: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: isPrimaryAccent || isActive
            ? null
            : Border.all(
                color: isDark ? AppColors.borderDark : AppColors.borderLight,
                width: 0.8,
              ),
      ),
      child: IconButton(
        icon: Icon(icon, size: 18),
        color: iconColor,
        onPressed: onPressed,
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        padding: EdgeInsets.zero,
      ),
    );
  }

  Widget _buildHeaderActions(BuildContext context, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildCircularIconButton(
            icon: _isSearchOpen ? CupertinoIcons.xmark : CupertinoIcons.search,
            onPressed: () {
              setState(() {
                _isSearchOpen = !_isSearchOpen;
                if (!_isSearchOpen) {
                  _searchController.clear();
                  _searchQuery = "";
                }
              });
            },
            isDark: isDark,
            isActive: _isSearchOpen,
          ),
          _buildCircularIconButton(
            icon: CupertinoIcons.plus,
            onPressed: () {
              if (_currentTabIndex == 3) {
                _showCreateSubscriptionDialog();
              } else {
                _showCreateWalletDialog();
              }
            },
            isDark: isDark,
            isPrimaryAccent: true,
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context, bool isDark) {
    final bg = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final mutedColor =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: 0.8),
        ),
        child: TextField(
          controller: _searchController,
          scrollPadding: EdgeInsets.zero,
          style: TextStyle(
            fontSize: 13.5,
            color: isDark ? AppColors.textPrimaryDark : AppColors.textPrimary,
          ),
          onChanged: (val) => _searchDebouncer.run(() {
            if (mounted) setState(() => _searchQuery = val.toLowerCase());
          }),
          decoration: InputDecoration(
            hintText: ToneManager.t('wallet_search_hint'),
            hintStyle: TextStyle(
              color: mutedColor,
              fontSize: 13.5,
            ),
            prefixIcon: Icon(
              CupertinoIcons.search,
              color: mutedColor,
              size: 16,
            ),
            suffixIcon: _searchQuery.isEmpty
                ? null
                : GestureDetector(
                    onTap: () {
                      _searchController.clear();
                      setState(() => _searchQuery = "");
                    },
                    child: Icon(
                      CupertinoIcons.xmark_circle_fill,
                      color: mutedColor,
                      size: 16,
                    ),
                  ),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
          ),
        ),
      ),
    );
  }

  Widget _buildSegmentedControl(BuildContext context, bool isDark) {
    final bg = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final indicatorBg = isDark ? Colors.white : AppColors.textPrimary;

    return Container(
      height: 40,
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: borderColor, width: 0.8),
      ),
      child: TabBar(
        controller: _tabController,
        onTap: (_) => HapticFeedback.selectionClick(),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelPadding: EdgeInsets.zero,
        indicator: BoxDecoration(
          color: indicatorBg,
          borderRadius: BorderRadius.circular(100),
        ),
        labelColor: isDark ? AppColors.textOnPastel : Colors.white,
        unselectedLabelColor:
            isDark ? AppColors.textSecondaryDark : AppColors.textSecondary,
        labelStyle: const TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 12.5,
          letterSpacing: -0.2,
        ),
        unselectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 12.5,
          letterSpacing: -0.2,
        ),
        tabs: [
          Tab(height: 34, text: ToneManager.t('tab_pribadi')),
          Tab(height: 34, text: ToneManager.t('tab_bersama')),
          Tab(height: 34, text: ToneManager.t('tab_hutang')),
          Tab(height: 34, text: ToneManager.t('tab_tagihan')),
        ],
      ),
    );
  }

  Widget _buildPersonalTab(BuildContext context) {
    return Builder(
      builder: (context) => CustomScrollView(
        key: const PageStorageKey('personal_wallets'),
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          StreamBuilder<List<WalletModel>>(
            stream: _walletsStream,
            initialData: _latestWallets,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return SliverToBoxAdapter(
                  child: Center(
                    child: Padding(
                      padding:
                          const EdgeInsets.only(top: 80, left: 24, right: 24),
                      child: Text(
                        'wallet_err_load'
                            .trParams({'error': '${snapshot.error}'}),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red, fontSize: 14),
                      ),
                    ),
                  ),
                );
              }
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return _buildShimmerSliverList();
              }
              final wallets = snapshot.data ?? [];
              final filtered = wallets
                  .where((w) =>
                      w.walletName.toLowerCase().contains(_searchQuery) &&
                      w.isPersonal)
                  .toList();
              filtered.sort((a, b) {
                final cmp = b.balance.compareTo(a.balance);
                if (cmp != 0) return cmp;
                return b.createdAt.compareTo(a.createdAt);
              });
              return _buildWalletSliverList(filtered, isColab: false);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSharedTab(BuildContext context) {
    return Builder(
      builder: (context) => CustomScrollView(
        key: const PageStorageKey('shared_wallets'),
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          StreamBuilder<List<WalletModel>>(
            stream: _walletsStream,
            initialData: _latestWallets,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return SliverToBoxAdapter(
                  child: Center(
                    child: Padding(
                      padding:
                          const EdgeInsets.only(top: 80, left: 24, right: 24),
                      child: Text(
                        'wallet_err_load_shared'
                            .trParams({'error': '${snapshot.error}'}),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red, fontSize: 14),
                      ),
                    ),
                  ),
                );
              }
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return _buildShimmerSliverList();
              }
              final wallets = snapshot.data ?? [];
              final filtered = wallets
                  .where((w) =>
                      w.walletName.toLowerCase().contains(_searchQuery) &&
                      w.isColab)
                  .toList();
              filtered.sort((a, b) {
                final cmp = b.balance.compareTo(a.balance);
                if (cmp != 0) return cmp;
                return b.createdAt.compareTo(a.createdAt);
              });
              return _buildWalletSliverList(filtered, isColab: true);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDebtTab(BuildContext context) {
    return Builder(
      builder: (context) => CustomScrollView(
        key: const PageStorageKey('debt_list'),
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          StreamBuilder<List<DebtModel>>(
            stream: _debtsStream,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return SliverToBoxAdapter(
                  child: Center(
                    child: Padding(
                      padding:
                          const EdgeInsets.only(top: 80, left: 24, right: 24),
                      child: Text(
                        'wallet_err_load_debt'
                            .trParams({'error': '${snapshot.error}'}),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red, fontSize: 14),
                      ),
                    ),
                  ),
                );
              }
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return _buildShimmerSliverList();
              }
              final debts = snapshot.data ?? [];
              final filtered = debts
                  .where((d) => d.title.toLowerCase().contains(_searchQuery))
                  .toList();
              return _buildDebtSliverList(filtered);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildShimmerSliverList() {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, _) => const ShimmerWalletCard(),
          childCount: 4,
        ),
      ),
    );
  }

  Widget _buildWalletSliverList(List<WalletModel> wallets,
      {required bool isColab}) {
    if (wallets.isEmpty) {
      return SliverToBoxAdapter(
        child: _buildEmptyState(
          titleKey: isColab ? 'colab_empty_title' : 'wallet_empty_title',
          msgKey: isColab ? 'colab_empty_msg' : 'wallet_empty_msg',
          btnText: 'wallet_btn_create'.tr,
          icon: CupertinoIcons.creditcard,
          onPressed: _showCreateWalletDialog,
        ),
      );
    }

    final double totalBalance = wallets.fold(0.0, (acc, w) => acc + w.balance);

    return SliverPadding(
      padding: const EdgeInsets.only(left: 24, right: 24, top: 12, bottom: 130),
      sliver: SliverToBoxAdapter(
        child: UnifiedWalletGroupCard(
          wallets: wallets,
          totalBalance: totalBalance,
          isColab: isColab,
          onWalletTap: (wallet) => _showWalletDetails(wallet),
        ),
      ),
    );
  }

  void _showCreateWalletDialog() {
    showCreateWalletSheet(context);
  }

  void _showWalletPicker(BuildContext context, List<WalletModel> wallets,
      Function(WalletModel) onPicked) {
    if (wallets.isEmpty) {
      UIHelper.showInfoSnackBar(context, 'wallet_no_wallet_available'.tr);
      return;
    }
    _showWalletPickerDialog(
      context: context,
      wallets: wallets,
      currentSelectedId: null,
      onSelected: (selectedId) {
        if (wallets.isEmpty) return;
        final w = wallets.firstWhere((item) => item.id == selectedId,
            orElse: () => wallets.first);
        onPicked(w);
      },
    );
  }

  void _showEditDebtDialog(DebtModel debt) {
    final titleController = TextEditingController(text: debt.title);
    final amountController =
        TextEditingController(text: debt.totalAmount.toStringAsFixed(0));
    DateTime? selectedDate = debt.dueDate;
    bool isSaving = false;
    final String typeLabel =
        debt.isUtang ? 'debt_label_payable'.tr : 'debt_label_receivable'.tr;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (sbCtx, setModalState) {
          final isDark = Theme.of(sbCtx).brightness == Brightness.dark;
          final backgroundColor =
              isDark ? const Color(0xFF141416) : Colors.white;
          final sectionColor =
              isDark ? const Color(0xFF1C1C1F) : const Color(0xFFF4F4F5);
          final borderColor =
              isDark ? AppColors.borderDark : AppColors.borderLight;
          final primaryAccent =
              isDark ? AppColors.pastelLime : AppColors.textPrimary;

          return Container(
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(
                top: BorderSide(color: borderColor),
              ),
            ),
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sbCtx).viewInsets.bottom +
                  (MediaQuery.of(sbCtx).padding.bottom > 0
                      ? MediaQuery.of(sbCtx).padding.bottom + 12
                      : 24),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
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
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: borderColor,
                        width: 0.7,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(sbCtx),
                        child: Text(
                          'common_cancel'.tr,
                          style: TextStyle(
                            color: isDark ? Colors.white60 : Colors.black54,
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Text(
                        'debt_edit_title'.trParams({'type': typeLabel}),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextButton(
                        onPressed: isSaving
                            ? null
                            : () async {
                                final newAmount =
                                    double.tryParse(amountController.text);
                                if (newAmount == null ||
                                    titleController.text.isEmpty) {
                                  UIHelper.showErrorSnackBar(
                                      sbCtx, 'debt_fill_first'.tr);
                                  return;
                                }

                                setModalState(() => isSaving = true);
                                try {
                                  await _debtService.updateDebt(
                                    userId: _uid,
                                    debtId: debt.id,
                                    title: titleController.text,
                                    newTotalAmount: newAmount,
                                    dueDate: selectedDate,
                                  );
                                  if (sbCtx.mounted) {
                                    UIHelper.showSuccessSnackBar(
                                      sbCtx,
                                      'debt_updated'
                                          .trParams({'type': typeLabel}),
                                    );
                                    Navigator.pop(sbCtx);
                                  }
                                } catch (e) {
                                  if (sbCtx.mounted) {
                                    setModalState(() => isSaving = false);
                                    UIHelper.showErrorSnackBar(
                                        sbCtx, '${'common_failed'.tr}: $e');
                                  }
                                }
                              },
                        child: isSaving
                            ? const CupertinoActivityIndicator()
                            : Text(
                                'common_save'.tr,
                                style: TextStyle(
                                  color: primaryAccent,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'debt_details_section'
                              .trParams({'type': typeLabel.toUpperCase()}),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          decoration: BoxDecoration(
                            color: sectionColor,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: borderColor, width: 0.9),
                          ),
                          child: Column(
                            children: [
                              // Title
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 4),
                                child: TextField(
                                  controller: titleController,
                                  textCapitalization: TextCapitalization.words,
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: isDark
                                        ? AppColors.textPrimaryDark
                                        : AppColors.textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: 'debt_note_hint'.tr,
                                    hintStyle: TextStyle(
                                      fontSize: 14.5,
                                      color: isDark
                                          ? Colors.white38
                                          : Colors.black38,
                                    ),
                                    prefixIcon: Icon(
                                      CupertinoIcons.pencil,
                                      size: 18,
                                      color: isDark
                                          ? Colors.white54
                                          : Colors.black45,
                                    ),
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    filled: false,
                                  ),
                                ),
                              ),
                              Divider(
                                  height: 1, indent: 48, color: borderColor),
                              // Amount
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 4),
                                child: TextField(
                                  controller: amountController,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly
                                  ],
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? AppColors.textPrimaryDark
                                        : AppColors.textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: '0',
                                    prefixIcon: Padding(
                                      padding: const EdgeInsets.only(
                                          left: 12, right: 8),
                                      child: Text(
                                        'Rp',
                                        style: TextStyle(
                                          color: isDark
                                              ? Colors.white54
                                              : Colors.black54,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ),
                                    prefixIconConstraints: const BoxConstraints(
                                        minWidth: 0, minHeight: 0),
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    filled: false,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'debt_due_section'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          decoration: BoxDecoration(
                            color: sectionColor,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: borderColor, width: 0.9),
                          ),
                          child: ListTile(
                            onTap: () async {
                              final DateTime? picked = await showDatePicker(
                                context: sbCtx,
                                initialDate: selectedDate ?? DateTime.now(),
                                firstDate: DateTime(2000),
                                lastDate: DateTime(2101),
                                builder: (context, child) {
                                  return Theme(
                                    data: isDark
                                        ? ThemeData.dark().copyWith(
                                            colorScheme: ColorScheme.dark(
                                              primary: primaryAccent,
                                              onPrimary: AppColors.textOnPastel,
                                              surface: backgroundColor,
                                              onSurface: Colors.white,
                                            ),
                                            dialogBackgroundColor:
                                                backgroundColor,
                                          )
                                        : ThemeData.light().copyWith(
                                            colorScheme: ColorScheme.light(
                                              primary: primaryAccent,
                                              onPrimary: Colors.white,
                                              surface: Colors.white,
                                              onSurface: Colors.black,
                                            ),
                                          ),
                                    child: child!,
                                  );
                                },
                              );
                              if (picked != null) {
                                setModalState(() => selectedDate = picked);
                              }
                            },
                            leading: Icon(
                              CupertinoIcons.calendar,
                              size: 18,
                              color: isDark ? Colors.white54 : Colors.black45,
                            ),
                            title: Text(
                              selectedDate != null
                                  ? DateFormat('dd MMMM yyyy')
                                      .format(selectedDate!)
                                  : 'debt_pick_date'.tr,
                              style: const TextStyle(fontSize: 15),
                            ),
                            trailing: Icon(CupertinoIcons.chevron_right,
                                size: 14,
                                color:
                                    isDark ? Colors.white24 : Colors.black26),
                          ),
                        ),
                        const SizedBox(height: 24),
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
        titleController.dispose();
        amountController.dispose();
      });
    });
  }

  void _showIncreaseDebtDialog(DebtModel debt) {
    final amountController = TextEditingController();
    String? selectedWalletId;
    bool isSaving = false;
    final String typeLabel = debt.isUtang ? 'Hutang' : 'Piutang';
    final walletsStream = _walletsStream;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (sbCtx, setModalState) {
          final isDark = Theme.of(sbCtx).brightness == Brightness.dark;
          final backgroundColor =
              isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7);
          final sectionColor = isDark ? const Color(0xFF2C2C2E) : Colors.white;
          final primaryBlue = isDark ? Colors.white : AppColors.primary;

          return Container(
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sbCtx).viewInsets.bottom +
                  (MediaQuery.of(sbCtx).padding.bottom > 0
                      ? MediaQuery.of(sbCtx).padding.bottom + 12
                      : 24),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Center(
                  child: Container(
                    width: 36,
                    height: 5,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white24 : Colors.black12,
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: isDark ? Colors.white10 : Colors.black12,
                        width: 0.5,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(sbCtx),
                        child: Text(
                          'Batal',
                          style: TextStyle(
                            color: primaryBlue,
                            fontSize: 17,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                      Text(
                        'Tambah $typeLabel',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextButton(
                        onPressed: isSaving
                            ? null
                            : () async {
                                final amount =
                                    double.tryParse(amountController.text);
                                if (amount == null ||
                                    amount <= 0 ||
                                    selectedWalletId == null) {
                                  UIHelper.showErrorSnackBar(
                                      sbCtx, 'Lengkapi data terlebih dahulu.');
                                  return;
                                }

                                setModalState(() => isSaving = true);
                                try {
                                  await _debtService.increaseDebt(
                                    userId: _uid,
                                    userName: FirebaseAuth.instance.currentUser
                                            ?.displayName ??
                                        'User',
                                    debt: debt,
                                    additionalAmount: amount,
                                    walletId: selectedWalletId!,
                                  );
                                  if (sbCtx.mounted) {
                                    UIHelper.showSuccessSnackBar(sbCtx,
                                        'Berhasil menambahkan nominal $typeLabel');
                                    Navigator.pop(sbCtx);
                                  }
                                } catch (e) {
                                  if (sbCtx.mounted) {
                                    setModalState(() => isSaving = false);
                                    UIHelper.showErrorSnackBar(
                                        sbCtx, 'Gagal: $e');
                                  }
                                }
                              },
                        child: isSaving
                            ? const CupertinoActivityIndicator()
                            : Text(
                                'Tambah',
                                style: TextStyle(
                                  color: primaryBlue,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'NOMINAL TAMBAHAN',
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontWeight: FontWeight.w400,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          decoration: BoxDecoration(
                            color: sectionColor,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 4),
                                child: TextField(
                                  controller: amountController,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly
                                  ],
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600),
                                  decoration: InputDecoration(
                                    hintText: 'Nominal',
                                    prefixIcon: Padding(
                                      padding: const EdgeInsets.only(
                                          left: 12, right: 8),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(CupertinoIcons.plus_circle,
                                              size: 20,
                                              color:
                                                  primaryBlue.withOpacity(0.7)),
                                          const SizedBox(width: 8),
                                          Text('Rp ',
                                              style: TextStyle(
                                                  color: primaryBlue,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 16)),
                                        ],
                                      ),
                                    ),
                                    prefixIconConstraints: const BoxConstraints(
                                        minWidth: 0, minHeight: 0),
                                    border: InputBorder.none,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          'SUMBER DANA',
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontWeight: FontWeight.w400,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        StreamBuilder<List<WalletModel>>(
                          stream: walletsStream,
                          initialData: _latestWallets,
                          builder: (ctx, snapshot) {
                            final wallets = (snapshot.data ?? [])
                                .where((w) => w.isPersonal)
                                .toList();
                            final WalletModel? selectedWallet =
                                (selectedWalletId != null && wallets.isNotEmpty)
                                    ? wallets.firstWhere(
                                        (w) => w.id == selectedWalletId,
                                        orElse: () => wallets.first)
                                    : null;

                            return Container(
                              decoration: BoxDecoration(
                                color: sectionColor,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: ListTile(
                                onTap: wallets.isEmpty
                                    ? null
                                    : () => _showWalletPicker(sbCtx, wallets,
                                            (wallet) {
                                          setModalState(() =>
                                              selectedWalletId = wallet.id);
                                        }),
                                leading: Icon(CupertinoIcons.creditcard,
                                    size: 20,
                                    color: primaryBlue.withOpacity(0.7)),
                                title: Text(
                                  wallets.isEmpty
                                      ? 'Belum ada dompet pribadi'
                                      : (selectedWallet != null
                                          ? selectedWallet.walletName
                                          : 'Pilih Dompet'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 15),
                                ),
                                trailing: Icon(CupertinoIcons.chevron_right,
                                    size: 14,
                                    color: isDark
                                        ? Colors.white24
                                        : Colors.black26),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 24),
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
      Future.delayed(
          const Duration(milliseconds: 400), amountController.dispose);
    });
  }

  void _deleteDebt(DebtModel debt) async {
    final String typeLabel = debt.isUtang ? 'Hutang' : 'Piutang';

    final confirmed = await UIHelper.showConfirmDialog(
      context: context,
      title: ToneManager.t('debt_delete_confirm_title')
          .replaceAll('{type}', typeLabel),
      message: ToneManager.t('debt_delete_confirm_msg')
          .replaceAll('{type}', typeLabel)
          .replaceAll('{title}', debt.title),
      confirmText: ToneManager.t('profile_logout').contains('Keluar')
          ? 'Hapus'
          : 'Delete', // Fallback if no specific delete btn
      cancelText: ToneManager.t('dialog_no'),
      isDangerous: true,
    );

    if (confirmed == true) {
      try {
        await _debtService.deleteDebt(_uid, debt.id);
        if (!mounted) return;
        UIHelper.showSuccessSnackBar(
            context,
            ToneManager.t('debt_success_delete')
                .replaceAll('{type}', typeLabel));
      } catch (e) {
        if (!mounted) return;
        UIHelper.showErrorSnackBar(context, 'Gagal menghapus: $e');
      }
    }
  }

  void _showWalletDetails(WalletModel wallet) {
    final walletTxStream =
        _firestoreService.getTransactionsStream(wallet.id, limit: 100);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (_, scrollController) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          return Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF09090B) : const Color(0xFFF4F4F5),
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
                        color: Theme.of(context).dividerColor.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(2))),
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      WalletIconAvatar.fromWallet(wallet, size: 42),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(wallet.walletName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 21, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            Text(
                              wallet.isDebt
                                  ? (wallet.debtType == 'payable'
                                      ? 'wallet_subtitle_payable'.tr
                                      : 'wallet_subtitle_receivable'.tr)
                                  : wallet.isColab
                                      ? 'wallet_subtitle_shared'.tr
                                      : 'wallet_subtitle_personal'.tr,
                              style: TextStyle(
                                  color: wallet.isDebt
                                      ? AppColors.warning
                                      : Theme.of(context).hintColor,
                                  fontWeight: wallet.isDebt
                                      ? FontWeight.w600
                                      : FontWeight.normal),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        icon: Icon(CupertinoIcons.ellipsis,
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                    ? Colors.white
                                    : (Theme.of(context)
                                            .textTheme
                                            .bodyLarge
                                            ?.color ??
                                        Colors.black87)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                        onSelected: (value) async {
                          if (value == 'rename') {
                            _showRenameWalletDialog(wallet);
                          } else if (value == 'delete') {
                            final confirm = await UIHelper.showConfirmDialog(
                              context: context,
                              title:
                                  '${ToneManager.t('dialog_del_wallet_title')} "${wallet.walletName}"?',
                              message: ToneManager.t('dialog_del_wallet_msg'),
                            );
                            if (confirm == true) {
                              final isOnline =
                                  await ConnectivityService.isOnline();
                              if (!isOnline) {
                                _firestoreService.deleteWallet(wallet.id);
                                if (!context.mounted) return;
                                Navigator.of(context).pop(); // Close sheet
                                UIHelper.showInfoSnackBar(
                                    context, 'wallet_del_offline'.tr);
                                return;
                              }

                              try {
                                await _firestoreService
                                    .deleteWallet(wallet.id)
                                    .timeout(
                                      const Duration(seconds: 10),
                                      onTimeout: () =>
                                          throw TimeoutException('Timeout'),
                                    );
                                if (!context.mounted) return;
                                Navigator.of(context).pop(); // Close sheet
                                UIHelper.showSuccessSnackBar(
                                    context, 'wallet_del_success'.tr);
                              } catch (e) {
                                if (context.mounted) {
                                  if (e is TimeoutException) {
                                    Navigator.of(context).pop();
                                    UIHelper.showInfoSnackBar(
                                        context, 'wallet_del_slow'.tr);
                                  } else {
                                    UIHelper.showErrorSnackBar(
                                      context,
                                      'sub_del_failed'
                                          .trParams({'error': '$e'}),
                                    );
                                  }
                                }
                              }
                            }
                          } else if (value == 'leave') {
                            final confirm = await UIHelper.showConfirmDialog(
                              context: context,
                              title:
                                  '${ToneManager.t('dialog_leave_wallet_title')} "${wallet.walletName}"?',
                              message: ToneManager.t('dialog_leave_wallet_msg'),
                            );
                            if (confirm == true) {
                              await _firestoreService.leaveWallet(
                                  wallet.id, _uid);
                              if (!context.mounted) return;
                              Navigator.of(context).pop(); // Close sheet
                              UIHelper.showSuccessSnackBar(
                                  context, 'wallet_leave_success'.tr);
                            }
                          }
                        },
                        itemBuilder: (context) => [
                          if (wallet.owner == _uid || !wallet.isColab) ...[
                            PopupMenuItem(
                              value: 'rename',
                              child: Row(
                                children: [
                                  const Icon(CupertinoIcons.pencil, size: 20),
                                  const SizedBox(width: 12),
                                  Text('wallet_edit_menu'.tr),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Row(
                                children: [
                                  const Icon(CupertinoIcons.trash,
                                      size: 20, color: AppColors.expense),
                                  const SizedBox(width: 12),
                                  Text('wallet_menu_delete'.tr,
                                      style: const TextStyle(
                                          color: AppColors.expense)),
                                ],
                              ),
                            ),
                          ] else ...[
                            PopupMenuItem(
                              value: 'leave',
                              child: Row(
                                children: [
                                  const Icon(CupertinoIcons.square_arrow_right,
                                      size: 20, color: AppColors.expense),
                                  const SizedBox(width: 12),
                                  Text('wallet_menu_leave'.tr,
                                      style: const TextStyle(
                                          color: AppColors.expense)),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                if (wallet.isColab) ...[
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: (Theme.of(context).brightness == Brightness.dark
                              ? Colors.white
                              : AppColors.primary)
                          .withOpacity(0.12),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color:
                              (Theme.of(context).brightness == Brightness.dark
                                      ? Colors.white
                                      : AppColors.primary)
                                  .withOpacity(0.2)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('wallet_invite_code_label'.tr,
                                style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Colors.white70
                                        : Theme.of(context).hintColor,
                                    letterSpacing: 1)),
                            const SizedBox(height: 6),
                            Text(wallet.inviteCode ?? '-',
                                style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 2,
                                    color: Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Colors.white
                                        : AppColors.primary)),
                          ],
                        ),
                        InkWell(
                          onTap: () {
                            Clipboard.setData(
                                ClipboardData(text: wallet.inviteCode ?? ''));
                            UIHelper.showSuccessSnackBar(
                                context, 'wallet_invite_copied'.tr);
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 10),
                            decoration: BoxDecoration(
                              color: Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? Colors.white
                                  : AppColors.primary,
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                    color: (Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? Colors.white
                                            : AppColors.primary)
                                        .withOpacity(0.3),
                                    blurRadius: 8,
                                    offset: const Offset(0, 4))
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(CupertinoIcons.doc_on_doc,
                                    size: 18,
                                    color: Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Colors.black
                                        : Colors.white),
                                const SizedBox(width: 8),
                                Text('wallet_invite_btn'.tr,
                                    style: TextStyle(
                                        color: Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? Colors.black
                                            : Colors.white,
                                        fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 32),
                  // Member List (only for colab)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('wallet_members_label'.tr,
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).hintColor,
                                letterSpacing: 1)),
                        const SizedBox(height: 12),
                        ...wallet.members.take(2).map((memberUid) =>
                            FutureBuilder<Map<String, dynamic>?>(
                                future:
                                    _firestoreService.getUserInfo(memberUid),
                                builder: (context, snapshot) {
                                  final name = snapshot.data?['displayName'] ??
                                      'wallet_member_loading'.tr;
                                  final isOwner = memberUid == wallet.owner;
                                  final isMe = memberUid == _uid;

                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 14,
                                          backgroundColor:
                                              (Theme.of(context).brightness ==
                                                          Brightness.dark
                                                      ? Colors.white
                                                      : AppColors.primary)
                                                  .withOpacity(0.1),
                                          child: Text(
                                              name.isNotEmpty
                                                  ? name[0].toUpperCase()
                                                  : '?',
                                              style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                  color: Theme.of(context)
                                                              .brightness ==
                                                          Brightness.dark
                                                      ? Colors.white
                                                      : AppColors.primary)),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            isMe
                                                ? 'wallet_member_you'
                                                    .trParams({'name': name})
                                                : name,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: isMe
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: Theme.of(context)
                                                  .textTheme
                                                  .bodyLarge
                                                  ?.color,
                                            ),
                                          ),
                                        ),
                                        if (isOwner)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: (Theme.of(context)
                                                              .brightness ==
                                                          Brightness.dark
                                                      ? Colors.white
                                                      : AppColors.primary)
                                                  .withOpacity(0.1),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text('OWNER',
                                                style: TextStyle(
                                                    fontSize: 8,
                                                    fontWeight: FontWeight.w800,
                                                    color: Theme.of(context)
                                                                .brightness ==
                                                            Brightness.dark
                                                        ? Colors.white
                                                        : AppColors.primary)),
                                          )
                                        else if (wallet.owner == _uid)
                                          IconButton(
                                            icon: Icon(
                                                CupertinoIcons
                                                    .person_badge_minus,
                                                color: AppColors.expense,
                                                size: 18),
                                            onPressed: () async {
                                              final confirm = await UIHelper
                                                  .showConfirmDialog(
                                                context: context,
                                                title: 'wallet_kick_title'.tr,
                                                message: 'wallet_kick_msg'
                                                    .trParams({'name': name}),
                                              );
                                              if (confirm == true) {
                                                await _firestoreService
                                                    .kickMember(
                                                        wallet.id, memberUid);
                                              }
                                            },
                                          ),
                                      ],
                                    ),
                                  );
                                })),
                        if (wallet.members.length > 2)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: TextButton(
                              onPressed: () =>
                                  _showAllMembersDialog(context, wallet),
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(0, 30),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                'wallet_members_see_all'.trParams(
                                    {'count': '${wallet.members.length}'}),
                                style: const TextStyle(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                // Info Hutang/Piutang
                if (wallet.isDebt) ...[
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: (wallet.debtType == 'payable'
                              ? AppColors.expense
                              : AppColors.income)
                          .withOpacity(0.06),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: (wallet.debtType == 'payable'
                                  ? AppColors.expense
                                  : AppColors.income)
                              .withOpacity(0.15)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              wallet.debtType == 'payable'
                                  ? CupertinoIcons.arrow_up_circle
                                  : CupertinoIcons.arrow_down_circle,
                              size: 18,
                              color: wallet.debtType == 'payable'
                                  ? AppColors.expense
                                  : AppColors.income,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              wallet.debtType == 'payable'
                                  ? 'wallet_debt_badge_payable'.tr
                                  : 'wallet_debt_badge_receivable'.tr,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.2,
                                color: wallet.debtType == 'payable'
                                    ? AppColors.expense
                                    : AppColors.income,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? const Color(0xFF2C2C2E)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(CupertinoIcons.person_fill,
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white
                                      : AppColors.primary),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    wallet.debtorName?.isNotEmpty == true
                                        ? wallet.debtorName!
                                        : 'wallet_not_specified'.tr,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700),
                                  ),
                                  if (wallet.debtorPhone?.isNotEmpty == true)
                                    Text(
                                      wallet.debtorPhone!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Theme.of(context).hintColor),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                const Divider(height: 1),
                Expanded(
                  child: StreamBuilder<List<TransactionModel>>(
                    stream: walletTxStream,
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final txns = snapshot.data!;
                      if (txns.isEmpty) {
                        return EmptyStateWidget(
                          title: 'wallet_tx_empty_title'.tr,
                          subtitle: 'wallet_tx_empty_sub'.tr,
                          icon: CupertinoIcons.doc_plaintext,
                          paddingVertical: 32,
                        );
                      }

                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;
                      final grouped = _groupWalletTransactions(txns);

                      return ListView.builder(
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        itemCount: grouped.length,
                        itemBuilder: (context, index) {
                          final group = grouped[index];
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
                                child: Text(
                                  _getWalletTxDateLabel(group.date)
                                      .toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                    color: isDark
                                        ? const Color(0xFF71717A)
                                        : const Color(0xFF9CA3AF),
                                  ),
                                ),
                              ),
                              NotchedSectionCard(
                                margin: const EdgeInsets.only(bottom: 12),
                                padding: EdgeInsets.zero,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(20),
                                  child: Column(
                                    children: [
                                      for (int i = 0;
                                          i < group.transactions.length;
                                          i++) ...[
                                        if (i > 0)
                                          Divider(
                                            height: 1,
                                            thickness: 1,
                                            indent: 64,
                                            color: isDark
                                                ? Colors.white.withOpacity(0.06)
                                                : Colors.black
                                                    .withOpacity(0.05),
                                          ),
                                        SlidableDeleteTile(
                                          key: Key(group.transactions[i].id),
                                          onEdit: () async {
                                            final t = group.transactions[i];
                                            if (t.createdBy != _uid) {
                                              UIHelper.showErrorSnackBar(
                                                  context,
                                                  'tx_edit_not_creator'.tr);
                                              return;
                                            }
                                            await showEditTransactionSheet(
                                              context,
                                              transaction: t,
                                              firestoreService:
                                                  _firestoreService,
                                            );
                                          },
                                          onDelete: () async {
                                            final t = group.transactions[i];
                                            if (t.createdBy != _uid) {
                                              UIHelper.showErrorSnackBar(
                                                  context,
                                                  ToneManager.t(
                                                      'error_not_creator_delete'));
                                              return;
                                            }
                                            final confirmed = await UIHelper
                                                .showConfirmDialog(
                                              context: context,
                                              title: ToneManager.t(
                                                  'dialog_del_tx_title'),
                                              message: ToneManager.t(
                                                  'dialog_del_tx_msg'),
                                            );
                                            if (confirmed == true) {
                                              await _firestoreService
                                                  .deleteTransaction(t);
                                              if (!context.mounted) return;
                                              UIHelper.showSuccessSnackBar(
                                                  context,
                                                  'wallet_tx_deleted'.tr);
                                            }
                                          },
                                          child: ExpandableTransactionTile(
                                            t: group.transactions[i],
                                            wallet: wallet,
                                            isFlat: true,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  List<_WalletTxGroup> _groupWalletTransactions(List<TransactionModel> txns) {
    final Map<DateTime, List<TransactionModel>> grouped = {};

    for (var tx in txns) {
      final date = DateTime(tx.date.year, tx.date.month, tx.date.day);
      if (grouped[date] == null) {
        grouped[date] = [];
      }
      grouped[date]!.add(tx);
    }

    final sortedDates = grouped.keys.toList()..sort((a, b) => b.compareTo(a));

    return sortedDates
        .map((date) => _WalletTxGroup(date, grouped[date]!))
        .toList();
  }

  String _getWalletTxDateLabel(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));

    if (date == today) return ToneManager.t('date_today');
    if (date == yesterday) return ToneManager.t('date_yesterday');

    return DateFormat('dd MMMM yyyy').format(date);
  }

  void _showAllMembersDialog(BuildContext context, WalletModel wallet) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        builder: (_, scrollController) => Container(
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context).dividerColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'wallet_members_all'.tr,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).textTheme.titleLarge?.color,
                  ),
                ),
              ),
              Expanded(
                child: ListView.separated(
                  controller: scrollController,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  itemCount: wallet.members.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 16),
                  itemBuilder: (context, index) {
                    final memberUid = wallet.members[index];
                    return FutureBuilder<Map<String, dynamic>?>(
                      future: _firestoreService.getUserInfo(memberUid),
                      builder: (context, snapshot) {
                        final name = snapshot.data?['displayName'] ??
                            'wallet_member_loading'.tr;
                        final isOwner = memberUid == wallet.owner;
                        final isMe = memberUid == _uid;

                        return Row(
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: (Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white
                                      : AppColors.primary)
                                  .withOpacity(0.1),
                              child: Text(
                                name.isNotEmpty ? name[0].toUpperCase() : '?',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white
                                      : AppColors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                isMe
                                    ? 'wallet_member_you'
                                        .trParams({'name': name})
                                    : name,
                                style: const TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (isOwner)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: (Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? Colors.white
                                          : AppColors.primary)
                                      .withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text('OWNER',
                                    style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? Colors.white
                                            : AppColors.primary)),
                              ),
                          ],
                        );
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  void _showRenameWalletDialog(WalletModel wallet) {
    final nameController = TextEditingController(text: wallet.walletName);
    String? selectedIconKey = wallet.iconKey;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (sbCtx, setModalState) {
          final isDark = Theme.of(sbCtx).brightness == Brightness.dark;
          final backgroundColor =
              isDark ? const Color(0xFF141416) : Colors.white;
          final sectionColor =
              isDark ? const Color(0xFF1C1C1F) : const Color(0xFFF4F4F5);
          final borderColor =
              isDark ? AppColors.borderDark : AppColors.borderLight;
          final primaryAccent =
              isDark ? AppColors.pastelLime : AppColors.textPrimary;

          return Container(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sbCtx).viewInsets.bottom +
                  (MediaQuery.of(sbCtx).padding.bottom > 0
                      ? MediaQuery.of(sbCtx).padding.bottom + 12
                      : 24),
            ),
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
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
                      bottom: BorderSide(
                        color: borderColor,
                        width: 0.7,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(sbCtx),
                        child: Text(
                          'common_cancel'.tr,
                          style: TextStyle(
                            color: isDark ? Colors.white60 : Colors.black54,
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Text(
                        'wallet_edit_title'.tr,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final newName = nameController.text.trim();
                          final nameChanged = newName.isNotEmpty &&
                              newName != wallet.walletName;
                          final iconChanged = selectedIconKey != wallet.iconKey;

                          if (newName.isNotEmpty &&
                              (nameChanged || iconChanged)) {
                            final isOnline =
                                await ConnectivityService.isOnline();
                            final clearIcon =
                                iconChanged && selectedIconKey == null;
                            if (!isOnline) {
                              _firestoreService.updateWallet(
                                wallet.id,
                                walletName: nameChanged ? newName : null,
                                iconKey: iconChanged ? selectedIconKey : null,
                                clearIconKey: clearIcon,
                              );
                              if (!mounted) return;
                              Navigator.of(context).pop(); // Pop dialog
                              Navigator.of(context).pop(); // Pop details sheet
                              UIHelper.showInfoSnackBar(
                                  context, 'wallet_rename_offline'.tr);
                              return;
                            }

                            try {
                              await _firestoreService
                                  .updateWallet(
                                    wallet.id,
                                    walletName: nameChanged ? newName : null,
                                    iconKey:
                                        iconChanged ? selectedIconKey : null,
                                    clearIconKey: clearIcon,
                                  )
                                  .timeout(
                                    const Duration(seconds: 10),
                                    onTimeout: () =>
                                        throw TimeoutException('Timeout'),
                                  );
                              if (!mounted) return;
                              Navigator.of(context).pop(); // Pop dialog
                              Navigator.of(context).pop(); // Pop details sheet
                              UIHelper.showSuccessSnackBar(
                                context,
                                'wallet_edit_success'
                                    .trParams({'name': newName}),
                              );
                            } catch (e) {
                              if (mounted) {
                                if (e is TimeoutException) {
                                  Navigator.of(context).pop();
                                  Navigator.of(context).pop();
                                  UIHelper.showInfoSnackBar(
                                      context, 'wallet_rename_slow'.tr);
                                } else {
                                  UIHelper.showErrorSnackBar(
                                    context,
                                    'wallet_rename_failed'
                                        .trParams({'error': '$e'}),
                                  );
                                }
                              }
                            }
                          } else {
                            Navigator.pop(sbCtx);
                          }
                        },
                        child: Text(
                          'common_save'.tr,
                          style: TextStyle(
                            color: primaryAccent,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Content
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20.0),
                    child: Column(
                      children: [
                        // Icon Selector Card
                        if (!wallet.isDebt) ...[
                          InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () async {
                              final picked = await showWalletIconPickerSheet(
                                sbCtx,
                                currentIconKey: selectedIconKey,
                                walletType: wallet.type,
                              );
                              if (picked != null) {
                                setModalState(() {
                                  selectedIconKey = picked.iconKey;
                                });
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 12),
                              decoration: BoxDecoration(
                                color: sectionColor,
                                borderRadius: BorderRadius.circular(14),
                                border:
                                    Border.all(color: borderColor, width: 0.9),
                              ),
                              child: Row(
                                children: [
                                  WalletIconAvatar(
                                    iconKey: selectedIconKey,
                                    walletType: wallet.type,
                                    size: 40,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'wallet_icon_picker_title'.tr,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w600,
                                            color: isDark
                                                ? AppColors.textPrimaryDark
                                                : AppColors.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          WalletIconCatalog.findById(
                                                      selectedIconKey)
                                                  ?.label ??
                                              'wallet_icon_default'.tr,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: isDark
                                                ? AppColors.textSecondaryDark
                                                : AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    'wallet_icon_change'.tr,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: primaryAccent,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    CupertinoIcons.chevron_right,
                                    size: 14,
                                    color: isDark
                                        ? Colors.white54
                                        : Colors.black45,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        Container(
                          decoration: BoxDecoration(
                            color: sectionColor,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: borderColor, width: 0.9),
                          ),
                          child: TextField(
                            controller: nameController,
                            textCapitalization: TextCapitalization.words,
                            style: TextStyle(
                              fontSize: 16,
                              color: isDark
                                  ? AppColors.textPrimaryDark
                                  : AppColors.textPrimary,
                            ),
                            decoration: InputDecoration(
                              hintText: 'wallet_rename_hint'.tr,
                              hintStyle: TextStyle(
                                color: isDark ? Colors.white38 : Colors.black38,
                              ),
                              prefixIcon: Icon(
                                CupertinoIcons.pencil,
                                color: isDark ? Colors.white54 : Colors.black45,
                                size: 18,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 14),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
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
      Future.delayed(const Duration(milliseconds: 400), nameController.dispose);
    });
  }

  Widget _buildEmptyState({
    required String titleKey,
    required String msgKey,
    required String btnText,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return EmptyStateWidget(
      title: ToneManager.t(titleKey),
      subtitle: ToneManager.t(msgKey),
      icon: icon,
      actionLabel: btnText,
      onAction: onPressed,
      paddingVertical: 40.0,
    );
  }

  Widget _buildDebtSliverList(List<DebtModel> debts) {
    if (debts.isEmpty) {
      return SliverToBoxAdapter(
        child: _buildEmptyState(
          titleKey: 'debt_empty_title',
          msgKey: 'debt_empty_msg',
          btnText: 'wallet_btn_create_debt'.tr,
          icon: CupertinoIcons.creditcard,
          onPressed: _showCreateWalletDialog,
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.only(left: 24, right: 24, top: 8, bottom: 120),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final debt = debts[index];
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: DebtCard(
                debt: debt,
                onTap: () => _showDebtDetails(debt),
                onEdit: () => _showEditDebtDialog(debt),
                onDelete: () => _deleteDebt(debt),
                onIncrease: () => _showIncreaseDebtDialog(debt),
                onPay: () => _showPayDebtModal(debt),
              ),
            );
          },
          childCount: debts.length,
        ),
      ),
    );
  }

  void _showPayDebtModal(DebtModel debt) {
    final remaining = debt.totalAmount - debt.paidAmount;
    if (remaining <= 0) {
      final typeLabel =
          debt.isUtang ? 'debt_label_payable'.tr : 'debt_label_receivable'.tr;
      UIHelper.showInfoSnackBar(
        context,
        'debt_already_paid'.trParams({'type': typeLabel}),
      );
      return;
    }
    UIHelper.showPremiumBottomSheet(
      context: context,
      child: _DebtPaymentModal(
        debt: debt,
        firestoreService: _firestoreService,
        debtService: _debtService,
        currentUserId: _uid,
      ),
    );
  }

  void _showDebtDetails(DebtModel debt) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (_, scrollController) => _DebtDetailsSheet(
          debt: debt,
          scrollController: scrollController,
          firestoreService: _firestoreService,
          debtService: _debtService,
          currentUserId: _uid,
          onEdit: () => _showEditDebtDialog(debt),
          onDelete: () => _deleteDebt(debt),
          onIncrease: () => _showIncreaseDebtDialog(debt),
          onPay: () => _showPayDebtModal(debt),
        ),
      ),
    );
  }

  // --- Fitur Tagihan / Subscription ---

  Widget _buildSubscriptionTab(BuildContext context) {
    return Builder(
      builder: (context) => CustomScrollView(
        key: const PageStorageKey('subscription_list'),
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          StreamBuilder<List<SubscriptionModel>>(
            stream: _subscriptionsStream,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return SliverToBoxAdapter(
                  child: Center(
                    child: Padding(
                      padding:
                          const EdgeInsets.only(top: 80, left: 24, right: 24),
                      child: Text(
                        'wallet_err_load_sub'
                            .trParams({'error': '${snapshot.error}'}),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red, fontSize: 14),
                      ),
                    ),
                  ),
                );
              }
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return _buildShimmerSliverList();
              }
              final subscriptions = snapshot.data ?? [];
              final filtered = subscriptions
                  .where((s) => s.name.toLowerCase().contains(_searchQuery))
                  .toList();

              if (filtered.isEmpty) {
                return SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 80),
                    child: _buildEmptyState(
                      titleKey: 'sub_empty_title',
                      msgKey: 'sub_empty_msg',
                      btnText: ToneManager.t('btn_add_sub'),
                      icon: CupertinoIcons.doc_text,
                      onPressed: _showCreateSubscriptionDialog,
                    ),
                  ),
                );
              }

              return SliverPadding(
                padding: const EdgeInsets.only(
                    left: 24, right: 24, top: 8, bottom: 120),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final sub = filtered[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SubscriptionCard(
                          subscription: sub,
                          onTap: () => _showSubscriptionDetails(sub),
                          onPay: () => _showPaySubscriptionDialog(sub),
                        ),
                      );
                    },
                    childCount: filtered.length,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  void _showPaySubscriptionDialog(SubscriptionModel sub) {
    final now = DateTime.now();
    final currentMonthStr = DateFormat('yyyy-MM').format(now);
    final monthNameStr = DateFormat(
      'MMMM yyyy',
      ToneManager.isEnglish ? 'en' : 'id',
    ).format(now);

    final amountController =
        TextEditingController(text: sub.amount.toInt().toString());
    String? selectedWalletId;
    final walletsStream = _walletsStream;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (sbCtx, setModalState) {
          final isDark = Theme.of(sbCtx).brightness == Brightness.dark;
          final backgroundColor =
              isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7);
          final sectionColor = isDark ? const Color(0xFF2C2C2E) : Colors.white;
          final primaryBlue = isDark ? Colors.white : AppColors.primary;

          return StreamBuilder<List<WalletModel>>(
            stream: walletsStream,
            initialData: _latestWallets,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return Container(
                  height: MediaQuery.of(sbCtx).size.height * 0.4,
                  decoration: BoxDecoration(
                    color: backgroundColor,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(20)),
                  ),
                  child: const Center(child: CupertinoActivityIndicator()),
                );
              }

              final wallets = snapshot.data ?? [];
              if (wallets.isEmpty) {
                return Container(
                  height: MediaQuery.of(sbCtx).size.height * 0.4,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: backgroundColor,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(20)),
                  ),
                  child: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(CupertinoIcons.creditcard,
                            size: 48, color: Colors.grey),
                        const SizedBox(height: 16),
                        Text(
                          'sub_pay_no_wallet'.tr,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.grey),
                        ),
                        const SizedBox(height: 16),
                        CupertinoButton(
                          color: primaryBlue,
                          onPressed: () => Navigator.pop(modalCtx),
                          child: Text('common_close'.tr),
                        ),
                      ],
                    ),
                  ),
                );
              }

              // Safely set initial selectedWalletId
              if (selectedWalletId == null ||
                  !wallets.any((w) => w.id == selectedWalletId)) {
                selectedWalletId = wallets.any((w) => w.id == sub.walletId)
                    ? sub.walletId
                    : wallets.first.id;
              }

              final activeWallet =
                  wallets.firstWhere((w) => w.id == selectedWalletId);

              return Container(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(sbCtx).viewInsets.bottom +
                      MediaQuery.of(sbCtx).padding.bottom +
                      20,
                  left: 20,
                  right: 20,
                  top: 16,
                ),
                decoration: BoxDecoration(
                  color: backgroundColor,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(20)),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 5,
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white24 : Colors.black12,
                            borderRadius: BorderRadius.circular(2.5),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'sub_pay_title'.tr,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: isDark ? Colors.white : Colors.black,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'sub_pay_confirm_sub'.trParams({
                          'name': sub.name,
                          'month': monthNameStr,
                        }),
                        style: TextStyle(
                          fontSize: 14,
                          color: isDark ? Colors.white54 : Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Input Nominal
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: sectionColor,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isDark
                                ? AppColors.borderDark
                                : AppColors.borderLight,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'sub_pay_amount_label'.tr,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                                color: isDark
                                    ? Colors.white70
                                    : Colors.black.withOpacity(0.7),
                              ),
                            ),
                            const SizedBox(width: 24),
                            Expanded(
                              child: TextField(
                                controller: amountController,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                textAlign: TextAlign.end,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.expense,
                                ),
                                decoration: InputDecoration(
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  filled: false,
                                  hintText: 'sub_pay_amount_hint'.tr,
                                  contentPadding: EdgeInsets.zero,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      Text(
                        'sub_pay_using'.tr,
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? Colors.white54 : Colors.black54,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Wallet Selector Button
                      GestureDetector(
                        onTap: () {
                          _showWalletPickerDialog(
                            context: sbCtx,
                            wallets: wallets,
                            currentSelectedId: selectedWalletId,
                            onSelected: (newId) {
                              setModalState(() {
                                selectedWalletId = newId;
                              });
                            },
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: sectionColor,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isDark
                                  ? Colors.white.withOpacity(0.06)
                                  : Colors.black.withOpacity(0.05),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Row(
                                  children: [
                                    Icon(
                                      CupertinoIcons.creditcard,
                                      color: isDark
                                          ? const Color(0xFFA1A1AA)
                                          : const Color(0xFF71717A),
                                      size: 20,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            activeWallet.walletName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                              color: isDark
                                                  ? Colors.white
                                                  : const Color(0xFF1C1C1E),
                                            ),
                                          ),
                                          Text(
                                            'sub_pay_balance'.trParams({
                                              'amount': CurrencyFormatter
                                                  .formatCurrency(
                                                      activeWallet.balance),
                                            }),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: isDark
                                                  ? const Color(0xFFA1A1AA)
                                                  : const Color(0xFF71717A),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(CupertinoIcons.chevron_down,
                                  size: 16,
                                  color:
                                      isDark ? Colors.white38 : Colors.black38),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 24),

                      // Pay Button
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: CupertinoButton(
                          color: isDark
                              ? const Color(0xFF27272A)
                              : const Color(0xFF18181B),
                          borderRadius: BorderRadius.circular(16),
                          onPressed: () async {
                            final customAmt = double.tryParse(amountController
                                .text
                                .replaceAll(RegExp(r'[^0-9]'), ''));
                            if (customAmt == null || customAmt <= 0) {
                              UIHelper.showErrorSnackBar(
                                  sbCtx, 'sub_pay_invalid'.tr);
                              return;
                            }
                            if (customAmt > activeWallet.balance) {
                              UIHelper.showErrorSnackBar(
                                sbCtx,
                                'sub_pay_insufficient'.trParams(
                                    {'wallet': activeWallet.walletName}),
                              );
                              return;
                            }

                            try {
                              final currentUser =
                                  FirebaseAuth.instance.currentUser;
                              final userName =
                                  currentUser?.displayName ?? 'User';

                              await _subscriptionService.paySubscription(
                                userId: _uid,
                                userName: userName,
                                subscription: sub,
                                monthStr: currentMonthStr,
                                walletId: selectedWalletId!,
                                customAmount: customAmt,
                              );

                              if (!sbCtx.mounted) return;
                              Navigator.pop(modalCtx);
                              UIHelper.showSuccessSnackBar(
                                context,
                                'sub_pay_success'.trParams({'name': sub.name}),
                              );
                            } catch (e) {
                              if (!sbCtx.mounted) return;
                              UIHelper.showErrorSnackBar(
                                sbCtx,
                                'sub_pay_failed'.trParams({'error': '$e'}),
                              );
                            }
                          },
                          child: Text(
                            'sub_pay_now'.tr,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    ).whenComplete(() {
      Future.delayed(
          const Duration(milliseconds: 400), amountController.dispose);
    });
  }

  void _showCreateSubscriptionDialog() {
    final nameController = TextEditingController();
    final amountController = TextEditingController();
    int dueDay = 1;
    String category = 'Tagihan';
    String? selectedWalletId;
    final walletsStream = _walletsStream;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (sbCtx, setModalState) {
          final isDark = Theme.of(sbCtx).brightness == Brightness.dark;
          final backgroundColor =
              isDark ? const Color(0xFF141416) : Colors.white;
          final sectionColor =
              isDark ? const Color(0xFF1C1C1F) : const Color(0xFFF4F4F5);
          final borderColor =
              isDark ? AppColors.borderDark : AppColors.borderLight;
          final primaryAccent =
              isDark ? AppColors.pastelLime : AppColors.textPrimary;

          return Container(
            height: MediaQuery.of(sbCtx).size.height * 0.8,
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sbCtx).viewInsets.bottom +
                  MediaQuery.of(sbCtx).padding.bottom +
                  20,
              left: 20,
              right: 20,
              top: 10,
            ),
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: borderColor)),
            ),
            child: Column(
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
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(sbCtx),
                      child: Text(
                        'common_cancel'.tr,
                        style: TextStyle(
                          color: isDark ? Colors.white60 : Colors.black54,
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Text(
                      'sub_new_title'.tr,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        if (nameController.text.isEmpty ||
                            amountController.text.isEmpty ||
                            selectedWalletId == null) {
                          UIHelper.showErrorSnackBar(sbCtx, 'sub_fill_all'.tr);
                          return;
                        }

                        final amount = double.tryParse(amountController.text
                                .replaceAll(RegExp(r'[^0-9]'), '')) ??
                            0;
                        if (amount <= 0) {
                          UIHelper.showErrorSnackBar(
                              sbCtx, 'sub_invalid_amount'.tr);
                          return;
                        }

                        try {
                          await _subscriptionService.addSubscription(
                            userId: _uid,
                            name: nameController.text.trim(),
                            amount: amount,
                            dueDay: dueDay,
                            category: category,
                            walletId: selectedWalletId!,
                          );

                          if (!sbCtx.mounted) return;
                          Navigator.pop(sbCtx);
                          if (!mounted) return;
                          UIHelper.showSuccessSnackBar(
                            context,
                            'sub_added'.trParams({'name': nameController.text}),
                          );
                        } catch (e) {
                          if (sbCtx.mounted) {
                            UIHelper.showErrorSnackBar(
                                sbCtx, '${'common_failed'.tr}: $e');
                          }
                        }
                      },
                      child: Text(
                        'common_save'.tr,
                        style: TextStyle(
                          color: primaryAccent,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'sub_name_section'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: sectionColor,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: borderColor, width: 0.9),
                          ),
                          child: TextField(
                            controller: nameController,
                            style: TextStyle(
                              fontSize: 15,
                              color: isDark
                                  ? AppColors.textPrimaryDark
                                  : AppColors.textPrimary,
                            ),
                            decoration: InputDecoration(
                              hintText: 'sub_name_hint'.tr,
                              hintStyle: TextStyle(
                                fontSize: 14.5,
                                color: isDark ? Colors.white38 : Colors.black38,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'sub_amount_section'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: sectionColor,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: borderColor, width: 0.9),
                          ),
                          child: Row(
                            children: [
                              Text(
                                'Rp',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color:
                                      isDark ? Colors.white54 : Colors.black54,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: amountController,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? AppColors.textPrimaryDark
                                        : AppColors.textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: 'sub_amount_hint'.tr,
                                    hintStyle: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w400,
                                      color: isDark
                                          ? Colors.white38
                                          : Colors.black38,
                                    ),
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    filled: false,
                                    contentPadding: const EdgeInsets.symmetric(
                                        vertical: 14),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'sub_cat_section'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: sectionColor,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: borderColor, width: 0.8),
                          ),
                          child: Row(
                            children:
                                ['Tagihan', 'Hiburan', 'Lainnya'].map((cat) {
                              final isSelected = category == cat;
                              return Expanded(
                                child: GestureDetector(
                                  onTap: () =>
                                      setModalState(() => category = cat),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? (isDark
                                              ? Colors.white
                                              : AppColors.textPrimary)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Text(
                                      cat.trCategory,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                        color: isSelected
                                            ? (isDark
                                                ? AppColors.textOnPastel
                                                : Colors.white)
                                            : (isDark
                                                ? Colors.white54
                                                : Colors.black54),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'sub_due_section'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: sectionColor,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: borderColor, width: 0.9),
                          ),
                          child: Row(
                            children: [
                              Text(
                                'sub_due_label'.trParams({'day': '$dueDay'}),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600, fontSize: 14),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Slider(
                                  value: dueDay.toDouble(),
                                  min: 1,
                                  max: 31,
                                  divisions: 30,
                                  activeColor: primaryAccent,
                                  label: dueDay.toString(),
                                  onChanged: (val) {
                                    setModalState(() {
                                      dueDay = val.round();
                                    });
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'sub_default_wallet'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 8),
                        StreamBuilder<List<WalletModel>>(
                          stream: walletsStream,
                          initialData: _latestWallets,
                          builder: (context, snapshot) {
                            final wallets = snapshot.data ?? [];
                            if (wallets.isEmpty) {
                              return Center(child: Text('sub_no_wallet'.tr));
                            }
                            selectedWalletId ??= wallets.first.id;

                            final activeWallet = wallets.firstWhere(
                              (w) => w.id == selectedWalletId,
                              orElse: () => wallets.first,
                            );

                            return GestureDetector(
                              onTap: () {
                                _showWalletPickerDialog(
                                  context: sbCtx,
                                  wallets: wallets,
                                  currentSelectedId: selectedWalletId,
                                  onSelected: (newId) {
                                    setModalState(() {
                                      selectedWalletId = newId;
                                    });
                                  },
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 14),
                                decoration: BoxDecoration(
                                  color: sectionColor,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: borderColor, width: 0.9),
                                ),
                                child: Row(
                                  children: [
                                    Icon(CupertinoIcons.creditcard,
                                        color: isDark
                                            ? Colors.white70
                                            : AppColors.textPrimary,
                                        size: 19),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        activeWallet.walletName,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    Text(
                                      CurrencyFormatter.formatCurrency(
                                          activeWallet.balance),
                                      style: const TextStyle(
                                          color: Colors.grey,
                                          fontWeight: FontWeight.w500),
                                    ),
                                    const SizedBox(width: 8),
                                    const Icon(CupertinoIcons.chevron_right,
                                        size: 15, color: Colors.grey),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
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
        nameController.dispose();
        amountController.dispose();
      });
    });
  }

  void _showEditSubscriptionDialog(SubscriptionModel sub) {
    final nameController = TextEditingController(text: sub.name);
    final amountController =
        TextEditingController(text: sub.amount.toInt().toString());
    int dueDay = sub.dueDay;
    String category = sub.category;
    String? selectedWalletId = sub.walletId.isNotEmpty ? sub.walletId : null;
    final walletsStream = _walletsStream;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (sbCtx, setModalState) {
          final isDark = Theme.of(sbCtx).brightness == Brightness.dark;
          final backgroundColor =
              isDark ? const Color(0xFF141416) : Colors.white;
          final sectionColor =
              isDark ? const Color(0xFF1C1C1F) : const Color(0xFFF4F4F5);
          final borderColor =
              isDark ? AppColors.borderDark : AppColors.borderLight;
          final primaryAccent =
              isDark ? AppColors.pastelLime : AppColors.textPrimary;

          return Container(
            height: MediaQuery.of(sbCtx).size.height * 0.8,
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sbCtx).viewInsets.bottom +
                  MediaQuery.of(sbCtx).padding.bottom +
                  20,
              left: 20,
              right: 20,
              top: 10,
            ),
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: borderColor)),
            ),
            child: Column(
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
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(sbCtx),
                      child: Text(
                        'common_cancel'.tr,
                        style: TextStyle(
                          color: isDark ? Colors.white60 : Colors.black54,
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Text(
                      'sub_edit_title'.tr,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        if (nameController.text.isEmpty ||
                            amountController.text.isEmpty ||
                            selectedWalletId == null) {
                          UIHelper.showErrorSnackBar(sbCtx, 'sub_fill_all'.tr);
                          return;
                        }

                        final amount = double.tryParse(amountController.text
                                .replaceAll(RegExp(r'[^0-9]'), '')) ??
                            0;
                        if (amount <= 0) {
                          UIHelper.showErrorSnackBar(
                              sbCtx, 'sub_invalid_amount'.tr);
                          return;
                        }

                        try {
                          await _subscriptionService.updateSubscription(
                            userId: _uid,
                            subId: sub.id,
                            name: nameController.text.trim(),
                            amount: amount,
                            dueDay: dueDay,
                            category: category,
                            walletId: selectedWalletId!,
                          );

                          if (!sbCtx.mounted) return;
                          Navigator.pop(sbCtx);
                          if (!mounted) return;
                          UIHelper.showSuccessSnackBar(
                              context, 'sub_updated'.tr);
                        } catch (e) {
                          if (sbCtx.mounted) {
                            UIHelper.showErrorSnackBar(
                              sbCtx,
                              'sub_update_failed'.trParams({'error': '$e'}),
                            );
                          }
                        }
                      },
                      child: Text(
                        'common_save'.tr,
                        style: TextStyle(
                          color: primaryAccent,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'sub_name_section'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: sectionColor,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: borderColor, width: 0.9),
                          ),
                          child: TextField(
                            controller: nameController,
                            style: TextStyle(
                              fontSize: 15,
                              color: isDark
                                  ? AppColors.textPrimaryDark
                                  : AppColors.textPrimary,
                            ),
                            decoration: InputDecoration(
                              hintText: 'sub_name_hint'.tr,
                              hintStyle: TextStyle(
                                fontSize: 14.5,
                                color: isDark ? Colors.white38 : Colors.black38,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'sub_amount_section'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: sectionColor,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: borderColor, width: 0.9),
                          ),
                          child: Row(
                            children: [
                              Text(
                                'Rp',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color:
                                      isDark ? Colors.white54 : Colors.black54,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: amountController,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? AppColors.textPrimaryDark
                                        : AppColors.textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: 'sub_amount_hint'.tr,
                                    hintStyle: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w400,
                                      color: isDark
                                          ? Colors.white38
                                          : Colors.black38,
                                    ),
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    filled: false,
                                    contentPadding: const EdgeInsets.symmetric(
                                        vertical: 14),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'sub_cat_section'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: sectionColor,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: borderColor, width: 0.8),
                          ),
                          child: Row(
                            children:
                                ['Tagihan', 'Hiburan', 'Lainnya'].map((cat) {
                              final isSelected = category == cat;
                              return Expanded(
                                child: GestureDetector(
                                  onTap: () =>
                                      setModalState(() => category = cat),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? (isDark
                                              ? Colors.white
                                              : AppColors.textPrimary)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Text(
                                      cat.trCategory,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                        color: isSelected
                                            ? (isDark
                                                ? AppColors.textOnPastel
                                                : Colors.white)
                                            : (isDark
                                                ? Colors.white54
                                                : Colors.black54),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'sub_due_section'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: sectionColor,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: borderColor, width: 0.9),
                          ),
                          child: Row(
                            children: [
                              Text(
                                'sub_due_label'.trParams({'day': '$dueDay'}),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600, fontSize: 14),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Slider(
                                  value: dueDay.toDouble(),
                                  min: 1,
                                  max: 31,
                                  divisions: 30,
                                  activeColor: primaryAccent,
                                  label: dueDay.toString(),
                                  onChanged: (val) {
                                    setModalState(() {
                                      dueDay = val.round();
                                    });
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'sub_default_wallet'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 8),
                        StreamBuilder<List<WalletModel>>(
                          stream: walletsStream,
                          initialData: _latestWallets,
                          builder: (context, snapshot) {
                            final wallets = snapshot.data ?? [];
                            if (wallets.isEmpty) {
                              return Center(child: Text('sub_no_wallet'.tr));
                            }
                            selectedWalletId ??= wallets.first.id;

                            final activeWallet = wallets.firstWhere(
                              (w) => w.id == selectedWalletId,
                              orElse: () => wallets.first,
                            );

                            return GestureDetector(
                              onTap: () {
                                _showWalletPickerDialog(
                                  context: sbCtx,
                                  wallets: wallets,
                                  currentSelectedId: selectedWalletId,
                                  onSelected: (newId) {
                                    setModalState(() {
                                      selectedWalletId = newId;
                                    });
                                  },
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 14),
                                decoration: BoxDecoration(
                                  color: sectionColor,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: borderColor, width: 0.9),
                                ),
                                child: Row(
                                  children: [
                                    Icon(CupertinoIcons.creditcard,
                                        color: isDark
                                            ? Colors.white70
                                            : AppColors.textPrimary,
                                        size: 19),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        activeWallet.walletName,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    Text(
                                      CurrencyFormatter.formatCurrency(
                                          activeWallet.balance),
                                      style: const TextStyle(
                                          color: Colors.grey,
                                          fontWeight: FontWeight.w500),
                                    ),
                                    const SizedBox(width: 8),
                                    const Icon(CupertinoIcons.chevron_right,
                                        size: 15, color: Colors.grey),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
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
        nameController.dispose();
        amountController.dispose();
      });
    });
  }

  String _formatPaidMonth(String m) {
    try {
      final parts = m.split('-');
      if (parts.length == 2) {
        final year = parts[0];
        final monthInt = int.tryParse(parts[1]) ?? 1;
        const monthNamesId = [
          'Januari',
          'Februari',
          'Maret',
          'April',
          'Mei',
          'Juni',
          'Juli',
          'Agustus',
          'September',
          'Oktober',
          'November',
          'Desember'
        ];
        const monthNamesEn = [
          'January',
          'February',
          'March',
          'April',
          'May',
          'June',
          'July',
          'August',
          'September',
          'October',
          'November',
          'December'
        ];
        final monthNames = ToneManager.isEnglish ? monthNamesEn : monthNamesId;
        if (monthInt >= 1 && monthInt <= 12) {
          return '${monthNames[monthInt - 1]} $year';
        }
      }
    } catch (_) {}
    return m;
  }

  void _showSubscriptionDetails(SubscriptionModel sub) {
    final subDocStream = FirebaseFirestore.instance
        .collection('users')
        .doc(_uid)
        .collection('subscriptions')
        .doc(sub.id)
        .snapshots();
    final subTxFuture = _subscriptionService.getSubscriptionTransactions(
      _uid,
      sub.id,
      sub.name,
    );
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) {
        final isDark = Theme.of(modalCtx).brightness == Brightness.dark;
        final backgroundColor =
            isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7);
        final sectionColor = isDark ? const Color(0xFF2C2C2E) : Colors.white;

        return StreamBuilder<DocumentSnapshot>(
          stream: subDocStream,
          builder: (streamCtx, snapshot) {
            final activeSub = snapshot.hasData && snapshot.data!.exists
                ? SubscriptionModel.fromJson(
                    snapshot.data!.data() as Map<String, dynamic>,
                    docId: snapshot.data!.id,
                  )
                : sub;

            return Container(
              height: MediaQuery.of(modalCtx).size.height * 0.7,
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(modalCtx).padding.bottom + 16,
                left: 20,
                right: 20,
                top: 14,
              ),
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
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
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          activeSub.name,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color:
                                isDark ? Colors.white : const Color(0xFF1C1C1E),
                            letterSpacing: -0.5,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      PopupMenuButton<String>(
                        icon: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: sectionColor,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isDark
                                  ? Colors.white.withOpacity(0.08)
                                  : Colors.black.withOpacity(0.06),
                            ),
                          ),
                          child: Icon(
                            CupertinoIcons.ellipsis,
                            size: 18,
                            color:
                                isDark ? Colors.white : const Color(0xFF1C1C1E),
                          ),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        onSelected: (value) {
                          if (value == 'edit') {
                            Navigator.pop(modalCtx);
                            _showEditSubscriptionDialog(activeSub);
                          } else if (value == 'delete') {
                            _showDeleteSubscriptionDialog(activeSub);
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: 'edit',
                            child: Row(
                              children: [
                                const Icon(CupertinoIcons.pencil, size: 18),
                                const SizedBox(width: 12),
                                Text('sub_menu_edit'.tr),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Row(
                              children: [
                                const Icon(CupertinoIcons.trash,
                                    size: 18, color: AppColors.expense),
                                const SizedBox(width: 12),
                                Text('sub_menu_delete'.tr,
                                    style: const TextStyle(
                                        color: AppColors.expense)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: sectionColor,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isDark
                            ? Colors.white.withOpacity(0.06)
                            : Colors.black.withOpacity(0.05),
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'sub_detail_amount'.tr,
                              style: TextStyle(
                                fontSize: 13,
                                color: isDark
                                    ? const Color(0xFFA1A1AA)
                                    : const Color(0xFF71717A),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Text(
                              CurrencyFormatter.formatCurrency(
                                  activeSub.amount),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF1C1C1E),
                              ),
                            ),
                          ],
                        ),
                        Divider(
                          height: 20,
                          thickness: 0.8,
                          color: isDark
                              ? Colors.white.withOpacity(0.06)
                              : Colors.black.withOpacity(0.05),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'sub_detail_due'.tr,
                              style: TextStyle(
                                fontSize: 13,
                                color: isDark
                                    ? const Color(0xFFA1A1AA)
                                    : const Color(0xFF71717A),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Text(
                              'sub_detail_every_day'
                                  .trParams({'day': '${activeSub.dueDay}'}),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF1C1C1E),
                              ),
                            ),
                          ],
                        ),
                        Divider(
                          height: 20,
                          thickness: 0.8,
                          color: isDark
                              ? Colors.white.withOpacity(0.06)
                              : Colors.black.withOpacity(0.05),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'sub_detail_category'.tr,
                              style: TextStyle(
                                fontSize: 13,
                                color: isDark
                                    ? const Color(0xFFA1A1AA)
                                    : const Color(0xFF71717A),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF3F3F46).withOpacity(0.4)
                                    : const Color(0xFFE4E4E7),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                activeSub.category.trCategory,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? const Color(0xFFE4E4E7)
                                      : const Color(0xFF3F3F46),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Icon(
                        CupertinoIcons.clock_fill,
                        size: 16,
                        color: isDark
                            ? const Color(0xFFA1A1AA)
                            : const Color(0xFF71717A),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'sub_history_title'.tr,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color:
                              isDark ? Colors.white : const Color(0xFF1C1C1E),
                        ),
                      ),
                      if (activeSub.paidMonths.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF27272A)
                                : const Color(0xFFE4E4E7),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${activeSub.paidMonths.length}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? const Color(0xFFA1A1AA)
                                  : const Color(0xFF71717A),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: FutureBuilder<List<TransactionModel>>(
                      future: subTxFuture,
                      builder: (futCtx, futSnapshot) {
                        final txs = futSnapshot.data ?? [];

                        // Map each YYYY-MM month string to its transaction amount
                        final Map<String, double> paidAmounts = {};
                        for (var tx in txs) {
                          final parts = tx.note.split(' - ');
                          if (parts.length >= 2) {
                            final monthStr = parts.last.trim();
                            paidAmounts[monthStr] = tx.amount;
                          }
                        }

                        if (activeSub.paidMonths.isEmpty) {
                          return Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  CupertinoIcons.doc_text,
                                  size: 40,
                                  color: Theme.of(modalCtx)
                                      .hintColor
                                      .withOpacity(0.3),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  'sub_history_empty'.tr,
                                  style: TextStyle(
                                      color: Theme.of(modalCtx).hintColor),
                                ),
                              ],
                            ),
                          );
                        }

                        return ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(bottom: 24),
                          itemCount: activeSub.paidMonths.length,
                          itemBuilder: (context, idx) {
                            final m = activeSub.paidMonths[idx];
                            final amountPaid =
                                paidAmounts[m] ?? activeSub.amount;

                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 12),
                              decoration: BoxDecoration(
                                color: sectionColor,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.white.withOpacity(0.06)
                                      : Colors.black.withOpacity(0.04),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0xFF14532D)
                                              .withOpacity(0.35)
                                          : const Color(0xFFDCFCE7),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      CupertinoIcons.checkmark_seal_fill,
                                      size: 18,
                                      color: isDark
                                          ? const Color(0xFF4ADE80)
                                          : const Color(0xFF15803D),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'sub_history_paid_month'.trParams({
                                            'month': _formatPaidMonth(m),
                                          }),
                                          style: TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 14,
                                            color: isDark
                                                ? Colors.white
                                                : const Color(0xFF1C1C1E),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'sub_history_paid_badge'.tr,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            color: isDark
                                                ? const Color(0xFF4ADE80)
                                                : const Color(0xFF15803D),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        CurrencyFormatter.formatCurrency(
                                            amountPaid),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                          color: isDark
                                              ? const Color(0xFF4ADE80)
                                              : const Color(0xFF15803D),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      InkWell(
                                        onTap: () {
                                          HapticFeedback.mediumImpact();
                                          _showRollbackPaymentDialog(
                                              activeSub, m);
                                        },
                                        borderRadius: BorderRadius.circular(8),
                                        child: Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Icon(
                                            CupertinoIcons.trash,
                                            size: 16,
                                            color: AppColors.expense
                                                .withOpacity(0.7),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showDeleteSubscriptionDialog(SubscriptionModel sub) {
    showCupertinoDialog(
      context: context,
      builder: (dialogCtx) => CupertinoAlertDialog(
        title: Text('sub_del_title'.tr),
        content: Text('sub_del_msg'.trParams({'name': sub.name})),
        actions: [
          CupertinoDialogAction(
            child: Text('common_cancel'.tr),
            onPressed: () => Navigator.pop(dialogCtx),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () async {
              try {
                await _subscriptionService.deleteSubscription(_uid, sub.id);
                if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                if (!mounted) return;
                Navigator.pop(context);
                UIHelper.showSuccessSnackBar(context, 'sub_del_success'.tr);
              } catch (e) {
                if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                if (!mounted) return;
                UIHelper.showErrorSnackBar(
                  context,
                  'sub_del_failed'.trParams({'error': '$e'}),
                );
              }
            },
            child: Text('common_delete'.tr),
          ),
        ],
      ),
    );
  }

  void _showRollbackPaymentDialog(SubscriptionModel sub, String monthStr) {
    showCupertinoDialog(
      context: context,
      builder: (dialogCtx) => CupertinoAlertDialog(
        title: Text('sub_rollback_title'.tr),
        content: Text('sub_rollback_msg'.trParams({'month': monthStr})),
        actions: [
          CupertinoDialogAction(
            child: Text('common_cancel'.tr),
            onPressed: () => Navigator.pop(dialogCtx),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () async {
              Navigator.pop(dialogCtx);
              // Close the details sheet too to prevent state mismatch
              Navigator.pop(context);

              try {
                UIHelper.showLoadingDialog(context,
                    message: 'sub_rollback_loading'.tr);
                await _subscriptionService.rollbackSubscriptionPayment(
                  userId: _uid,
                  subscription: sub,
                  monthStr: monthStr,
                );
                if (!mounted) return;
                Navigator.pop(context); // Close loading
                UIHelper.showSuccessSnackBar(
                  context,
                  'sub_rollback_success'.trParams({'month': monthStr}),
                );
              } catch (e) {
                if (!mounted) return;
                Navigator.pop(context); // Close loading
                UIHelper.showErrorSnackBar(
                  context,
                  'sub_rollback_failed'.trParams({'error': '$e'}),
                );
              }
            },
            child: Text('sub_rollback_confirm'.tr),
          ),
        ],
      ),
    );
  }

  void _showWalletPickerDialog({
    required BuildContext context,
    required List<WalletModel> wallets,
    required String? currentSelectedId,
    required ValueChanged<String> onSelected,
    String? title,
  }) {
    final resolvedTitle = title ?? 'wallet_pick_title'.tr;
    String searchQuery = '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (bottomCtx) => StatefulBuilder(
        builder: (sbCtx, setPickerState) {
          final isDark = Theme.of(sbCtx).brightness == Brightness.dark;
          final safeBottom = MediaQuery.of(sbCtx).padding.bottom;

          final filteredWallets = wallets.where((w) {
            return w.walletName
                .toLowerCase()
                .contains(searchQuery.toLowerCase());
          }).toList();

          return Container(
            height: MediaQuery.of(sbCtx).size.height * 0.75,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF18181B) : Colors.white,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              children: [
                // iOS Drag Handle
                const SizedBox(height: 12),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : Colors.black12,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  resolvedTitle,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF1C1C1E),
                  ),
                ),
                const SizedBox(height: 16),

                // Search Bar
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: CupertinoSearchTextField(
                    placeholder: 'wallet_pick_search'.tr,
                    style: TextStyle(
                        color: isDark ? Colors.white : const Color(0xFF1C1C1E)),
                    onChanged: (val) {
                      setPickerState(() {
                        searchQuery = val;
                      });
                    },
                  ),
                ),
                const SizedBox(height: 16),

                Expanded(
                  child: filteredWallets.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                CupertinoIcons.creditcard,
                                size: 48,
                                color: isDark ? Colors.white24 : Colors.black12,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                ToneManager.t('wallet_not_found'),
                                style: TextStyle(
                                    color: isDark
                                        ? Colors.white38
                                        : Colors.black38,
                                    fontSize: 15),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: EdgeInsets.only(
                            left: 16,
                            right: 16,
                            bottom: safeBottom > 0 ? safeBottom + 24 : 24,
                          ),
                          itemCount: filteredWallets.length,
                          separatorBuilder: (context, index) => Divider(
                            height: 1,
                            indent: 50,
                            color: isDark
                                ? Colors.white10
                                : Colors.black.withOpacity(0.05),
                          ),
                          itemBuilder: (context, index) {
                            final wallet = filteredWallets[index];
                            final isSelected = wallet.id == currentSelectedId;
                            const activeColor = Color(0xFF34D399);

                            return InkWell(
                              onTap: () {
                                HapticFeedback.lightImpact();
                                onSelected(wallet.id);
                                Navigator.pop(bottomCtx);
                              },
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? activeColor.withOpacity(0.15)
                                            : (isDark
                                                ? const Color(0xFF27272A)
                                                : const Color(0xFFF4F4F5)),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        CupertinoIcons.creditcard_fill,
                                        color: isSelected
                                            ? activeColor
                                            : (isDark
                                                ? const Color(0xFFA1A1AA)
                                                : const Color(0xFF71717A)),
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  wallet.walletName,
                                                  style: TextStyle(
                                                    fontSize: 16,
                                                    fontWeight: isSelected
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                    color: isDark
                                                        ? Colors.white
                                                        : const Color(
                                                            0xFF1C1C1E),
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              if (index == 0 &&
                                                  searchQuery.isEmpty) ...[
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: isDark
                                                        ? const Color(
                                                            0xFF3F3F46)
                                                        : const Color(
                                                            0xFFE4E4E7),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                  ),
                                                  child: Text(
                                                    'Sering dipakai',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: isDark
                                                          ? const Color(
                                                              0xFFA1A1AA)
                                                          : const Color(
                                                              0xFF71717A),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            CurrencyFormatter.formatCurrency(
                                                wallet.balance),
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: isDark
                                                  ? const Color(0xFFA1A1AA)
                                                  : const Color(0xFF71717A),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (isSelected)
                                      const Icon(
                                        CupertinoIcons
                                            .checkmark_alt_circle_fill,
                                        color: activeColor,
                                        size: 22,
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DebtDetailsSheet extends StatelessWidget {
  final DebtModel debt;
  final ScrollController scrollController;
  final FirestoreService firestoreService;
  final DebtService debtService;
  final String currentUserId;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onIncrease;
  final VoidCallback onPay;

  const _DebtDetailsSheet({
    required this.debt,
    required this.scrollController,
    required this.firestoreService,
    required this.debtService,
    required this.currentUserId,
    required this.onEdit,
    required this.onDelete,
    required this.onIncrease,
    required this.onPay,
  });

  @override
  Widget build(BuildContext context) {
    final remaining = debt.totalAmount - debt.paidAmount;
    final accentColor = debt.isUtang ? AppColors.expense : AppColors.income;

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                  color: Theme.of(context).dividerColor.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(2))),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(debt.title,
                          style: const TextStyle(
                              fontSize: 22, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(
                        debt.isUtang
                            ? 'Hutang (Tagihan)'
                            : 'Piutang (Peminjaman)',
                        style: TextStyle(
                            color: accentColor, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  icon: const Icon(CupertinoIcons.ellipsis),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  onSelected: (value) {
                    if (value == 'increase') {
                      onIncrease();
                    } else if (value == 'edit') {
                      onEdit();
                    } else if (value == 'delete') {
                      onDelete();
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'increase',
                      child: Row(
                        children: [
                          Icon(CupertinoIcons.plus_circle, size: 20),
                          SizedBox(width: 12),
                          Text('Tambah Nominal'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(CupertinoIcons.pencil, size: 20),
                          SizedBox(width: 12),
                          Text('Ubah Detail'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(CupertinoIcons.trash,
                              size: 20, color: AppColors.expense),
                          SizedBox(width: 12),
                          Text('Hapus Catatan',
                              style: TextStyle(color: AppColors.expense)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Summary Cards
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: [
                _buildSummaryItem(context, 'Total', debt.totalAmount,
                    Theme.of(context).hintColor),
                const SizedBox(width: 12),
                _buildSummaryItem(
                    context, 'Terbayar', debt.paidAmount, AppColors.income),
                const SizedBox(width: 12),
                _buildSummaryItem(context, 'Sisa', remaining, accentColor),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: [
                Icon(CupertinoIcons.list_bullet, size: 18),
                SizedBox(width: 8),
                Text('Riwayat Transaksi',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: StreamBuilder<List<TransactionModel>>(
              stream: firestoreService.getTransactionsByDebtId(debt.id),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const CupertinoActivityIndicator(),
                        const SizedBox(height: 16),
                        const Text('Memuat riwayat...',
                            style: TextStyle(fontSize: 12)),
                      ],
                    ),
                  );
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Text('Gagal memuat: ${snapshot.error}',
                        style: const TextStyle(
                            color: AppColors.expense, fontSize: 12)),
                  );
                }

                final transactions = snapshot.data ?? [];
                if (transactions.isEmpty) {
                  return const EmptyStateWidget(
                    title: 'Belum Ada Transaksi',
                    subtitle:
                        'Semua histori transaksi keuangan dompet ini akan muncul di sini.',
                    icon: CupertinoIcons.tray_fill,
                    paddingVertical: 40,
                  );
                }

                return ListView.builder(
                  controller: scrollController,
                  padding:
                      const EdgeInsets.only(left: 16, right: 16, bottom: 100),
                  itemCount: transactions.length,
                  itemBuilder: (context, index) {
                    final tx = transactions[index];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: (tx.type == 'income'
                                  ? AppColors.income
                                  : AppColors.expense)
                              .withOpacity(0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          tx.type == 'income'
                              ? CupertinoIcons.arrow_down_left
                              : CupertinoIcons.arrow_up_right,
                          size: 16,
                          color: tx.type == 'income'
                              ? AppColors.income
                              : AppColors.expense,
                        ),
                      ),
                      title: Text(tx.category,
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 14)),
                      subtitle: Text(DateFormat('dd MMM yyyy').format(tx.date),
                          style: const TextStyle(fontSize: 12)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            CurrencyFormatter.formatCurrency(tx.amount),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: tx.type == 'income'
                                  ? AppColors.income
                                  : AppColors.expense,
                            ),
                          ),
                          const SizedBox(width: 4),
                          // Allow edit/delete for all debt transactions
                          PopupMenuButton<String>(
                            icon: Icon(CupertinoIcons.ellipsis_vertical,
                                size: 16,
                                color: Theme.of(context)
                                    .hintColor
                                    .withOpacity(0.4)),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onSelected: (val) {
                              if (val == 'edit') {
                                _showEditDebtTransactionDialog(
                                    context, tx, debt);
                              } else if (val == 'delete') {
                                _deleteDebtTransaction(context, tx, debt);
                              }
                            },
                            itemBuilder: (context) => [
                              PopupMenuItem(
                                value: 'edit',
                                child: Row(
                                  children: [
                                    Icon(CupertinoIcons.pencil, size: 16),
                                    SizedBox(width: 8),
                                    Text(ToneManager.t('debt_tx_edit_title'),
                                        style: TextStyle(fontSize: 13)),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Row(
                                  children: [
                                    Icon(CupertinoIcons.trash,
                                        size: 16, color: AppColors.expense),
                                    SizedBox(width: 8),
                                    Text(
                                        ToneManager.t('dialog_logout_msg')
                                                .contains('keluar')
                                            ? 'Hapus'
                                            : 'Delete',
                                        style: TextStyle(
                                            fontSize: 13,
                                            color: AppColors.expense)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (remaining > 0)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                child: SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(context);
                      onPay();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accentColor,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                    ),
                    child: Text(
                        ToneManager.t('nav_manual').contains('Input')
                            ? 'Bayar Cicilan'
                            : 'Pay Installment',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, color: Colors.white)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSummaryItem(
      BuildContext context, String label, double amount, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.05),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withOpacity(0.1)),
        ),
        child: Column(
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 10,
                    color: Theme.of(context).hintColor,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            FittedBox(
              child: Text(
                CurrencyFormatter.formatCurrency(amount),
                style: TextStyle(
                    fontWeight: FontWeight.bold, color: color, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditDebtTransactionDialog(
      BuildContext context, TransactionModel transaction, DebtModel debt) {
    final amountController =
        TextEditingController(text: transaction.amount.toStringAsFixed(0));
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (sbCtx, setModalState) {
          final isDark = Theme.of(sbCtx).brightness == Brightness.dark;
          final backgroundColor =
              isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7);
          final sectionColor = isDark ? const Color(0xFF2C2C2E) : Colors.white;
          final primaryBlue = isDark ? Colors.white : AppColors.primary;

          return Container(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sbCtx).viewInsets.bottom +
                  (MediaQuery.of(sbCtx).padding.bottom > 0
                      ? MediaQuery.of(sbCtx).padding.bottom + 12
                      : 24),
            ),
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Center(
                  child: Container(
                    width: 36,
                    height: 5,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white24 : Colors.black12,
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: isDark ? Colors.white10 : Colors.black12,
                        width: 0.5,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(sbCtx),
                        child: Text(
                          'Batal',
                          style: TextStyle(
                            color: primaryBlue,
                            fontSize: 17,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                      const Text(
                        'Edit Nominal',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextButton(
                        onPressed: isSaving
                            ? null
                            : () async {
                                final newAmount =
                                    double.tryParse(amountController.text);
                                if (newAmount == null || newAmount <= 0) return;

                                setModalState(() => isSaving = true);
                                try {
                                  await debtService.updateDebtTransaction(
                                    userId: currentUserId,
                                    oldTransaction: transaction,
                                    debt: debt,
                                    newAmount: newAmount,
                                  );
                                  if (sbCtx.mounted) {
                                    UIHelper.showSuccessSnackBar(
                                        sbCtx,
                                        ToneManager.t(
                                            'debt_tx_success_update'));
                                    Navigator.pop(sbCtx);
                                  }
                                } catch (e) {
                                  if (sbCtx.mounted) {
                                    setModalState(() => isSaving = false);
                                    UIHelper.showErrorSnackBar(
                                        sbCtx, 'Gagal: $e');
                                  }
                                }
                              },
                        child: isSaving
                            ? const CupertinoActivityIndicator()
                            : Text(
                                'Simpan',
                                style: TextStyle(
                                  color: primaryBlue,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 8),
                          child: Text(
                            'NOMINAL BARU',
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark ? Colors.white54 : Colors.black54,
                              fontWeight: FontWeight.w400,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 16),
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          decoration: BoxDecoration(
                            color: sectionColor,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: TextField(
                            controller: amountController,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly
                            ],
                            style: const TextStyle(fontWeight: FontWeight.w600),
                            decoration: InputDecoration(
                              hintText: '0',
                              prefixIcon: Padding(
                                padding:
                                    const EdgeInsets.only(left: 12, right: 8),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(CupertinoIcons.creditcard,
                                        size: 20,
                                        color: primaryBlue.withOpacity(0.7)),
                                    const SizedBox(width: 8),
                                    Text('Rp ',
                                        style: TextStyle(
                                            color: primaryBlue,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 16)),
                                  ],
                                ),
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                  minWidth: 0, minHeight: 0),
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            'Perubahan nominal akan menyesuaikan saldo dompet terkait dan sisa ${debt.isUtang ? 'hutang' : 'piutang'}.',
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark ? Colors.white38 : Colors.black38,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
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
      Future.delayed(
          const Duration(milliseconds: 400), amountController.dispose);
    });
  }

  void _deleteDebtTransaction(
      BuildContext context, TransactionModel tx, DebtModel debt) async {
    final confirmed = await UIHelper.showConfirmDialog(
      context: context,
      title: ToneManager.t('debt_tx_delete_title'),
      message: ToneManager.t('debt_tx_delete_msg')
          .replaceAll('{type}', debt.isUtang ? 'Hutang' : 'Piutang'),
    );

    if (confirmed == true) {
      try {
        await debtService.deleteDebtTransaction(
          userId: currentUserId,
          transaction: tx,
          debt: debt,
        );
        if (!context.mounted) return;
        UIHelper.showSuccessSnackBar(
            context, ToneManager.t('debt_tx_success_delete'));
      } catch (e) {
        if (!context.mounted) return;
        UIHelper.showErrorSnackBar(context, 'Gagal menghapus: $e');
      }
    }
  }
}

class _DebtPaymentModal extends StatefulWidget {
  final DebtModel debt;
  final FirestoreService firestoreService;
  final DebtService debtService;
  final String currentUserId;

  const _DebtPaymentModal({
    required this.debt,
    required this.firestoreService,
    required this.debtService,
    required this.currentUserId,
  });

  @override
  State<_DebtPaymentModal> createState() => _DebtPaymentModalState();
}

class _DebtPaymentModalState extends State<_DebtPaymentModal> {
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  WalletModel? _selectedWallet;
  bool _isLoading = false;
  late final Stream<List<WalletModel>> _walletsStream;

  @override
  void initState() {
    super.initState();
    _walletsStream =
        widget.firestoreService.getWalletsStream(widget.currentUserId);
    final remaining = widget.debt.totalAmount - widget.debt.paidAmount;
    _amountController.text = remaining.toStringAsFixed(0);
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _showLocalWalletPicker(BuildContext context, List<WalletModel> wallets) {
    String query = "";
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (sbCtx, setPickerState) {
          final isDark = Theme.of(sbCtx).brightness == Brightness.dark;
          final backgroundColor =
              isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7);
          final sectionColor = isDark ? const Color(0xFF2C2C2E) : Colors.white;
          final primaryBlue = isDark ? Colors.white : AppColors.primary;

          final filtered = wallets.where((w) {
            return w.walletName.toLowerCase().contains(query.toLowerCase());
          }).toList();

          return Container(
            height: MediaQuery.of(sbCtx).size.height * 0.7,
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Column(
              children: [
                const SizedBox(height: 10),
                Center(
                  child: Container(
                    width: 36,
                    height: 5,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white24 : Colors.black12,
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(sbCtx),
                        child: Text('Tutup',
                            style: TextStyle(color: primaryBlue, fontSize: 17)),
                      ),
                      const Text('Pilih Dompet',
                          style: TextStyle(
                              fontSize: 17, fontWeight: FontWeight.bold)),
                      const SizedBox(width: 60),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: CupertinoSearchTextField(
                    onChanged: (v) => setPickerState(() => query = v),
                    placeholder: 'Cari dompet...',
                    style:
                        TextStyle(color: isDark ? Colors.white : Colors.black),
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Text('Dompet tidak ditemukan',
                              style: TextStyle(
                                  color: isDark
                                      ? Colors.white38
                                      : Colors.black38)))
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: filtered.length,
                          itemBuilder: (ctx, index) {
                            final w = filtered[index];
                            final isSelected = _selectedWallet?.id == w.id;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(
                                color: sectionColor,
                                borderRadius: BorderRadius.circular(12),
                                border: isSelected
                                    ? Border.all(color: primaryBlue, width: 2)
                                    : null,
                              ),
                              child: ListTile(
                                leading: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: primaryBlue.withOpacity(0.1),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(CupertinoIcons.creditcard,
                                      color: primaryBlue, size: 20),
                                ),
                                title: Text(w.walletName,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                                subtitle: Text(
                                    CurrencyFormatter.formatCurrency(w.balance),
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: isDark
                                            ? Colors.white54
                                            : Colors.black54)),
                                trailing: isSelected
                                    ? Icon(CupertinoIcons.checkmark_circle_fill,
                                        color: primaryBlue)
                                    : null,
                                onTap: () {
                                  setState(() => _selectedWallet = w);
                                  Navigator.pop(sbCtx);
                                },
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final remaining = widget.debt.totalAmount - widget.debt.paidAmount;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor =
        isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7);
    final sectionColor = isDark ? const Color(0xFF2C2C2E) : Colors.white;
    final primaryBlue = isDark ? Colors.white : AppColors.primary;
    final accentColor =
        widget.debt.isUtang ? AppColors.expense : AppColors.income;

    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom +
            (MediaQuery.of(context).padding.bottom > 0
                ? MediaQuery.of(context).padding.bottom + 12
                : 24),
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 36,
              height: 5,
              decoration: BoxDecoration(
                color: isDark ? Colors.white24 : Colors.black12,
                borderRadius: BorderRadius.circular(2.5),
              ),
            ),
          ),
          const SizedBox(height: 8),

          // Action Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              border: Border(
                  bottom: BorderSide(
                      color: isDark ? Colors.white10 : Colors.black12,
                      width: 0.5)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text('Batal',
                      style: TextStyle(color: primaryBlue, fontSize: 17)),
                ),
                Text(
                  widget.debt.isUtang ? 'Bayar Hutang' : 'Terima Piutang',
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w600),
                ),
                TextButton(
                  onPressed: _isLoading || _selectedWallet == null
                      ? null
                      : () async {
                          final amount =
                              double.tryParse(_amountController.text);
                          if (amount == null || amount <= 0) return;
                          if (amount > remaining) {
                            UIHelper.showErrorSnackBar(context,
                                'Melebihi sisa ${widget.debt.isUtang ? 'hutang' : 'piutang'}');
                            return;
                          }

                          setState(() => _isLoading = true);
                          try {
                            await widget.debtService.payInstallment(
                              currentUserId: widget.currentUserId,
                              currentUserName: FirebaseAuth
                                      .instance.currentUser?.displayName ??
                                  'User',
                              targetDebt: widget.debt,
                              installmentAmount: amount,
                              paymentWalletId: _selectedWallet!.id,
                            );
                            if (mounted) {
                              UIHelper.showSuccessSnackBar(this.context,
                                  ToneManager.t('debt_tx_success_add'));
                              Navigator.pop(this.context);
                            }
                          } catch (e) {
                            if (mounted) {
                              setState(() => _isLoading = false);
                              UIHelper.showErrorSnackBar(
                                  this.context, 'Gagal: $e');
                            }
                          }
                        },
                  child: _isLoading
                      ? const CupertinoActivityIndicator()
                      : Text(
                          'Simpan',
                          style: TextStyle(
                            color: _selectedWallet == null
                                ? Colors.grey
                                : primaryBlue,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ],
            ),
          ),

          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Debt Info
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Text(
                      'INFO ${widget.debt.isUtang ? 'HUTANG' : 'PIUTANG'}',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white54 : Colors.black54,
                        fontWeight: FontWeight.w400,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: sectionColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        _buildInfoRow('Pihak', widget.debt.title,
                            CupertinoIcons.person_2, isDark),
                        const Divider(height: 24),
                        _buildInfoRow(
                            'Sisa',
                            CurrencyFormatter.formatCurrency(remaining),
                            CupertinoIcons.hourglass,
                            isDark,
                            color: Colors.orange),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Payment Form
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Text(
                      'PEMBAYARAN',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white54 : Colors.black54,
                        fontWeight: FontWeight.w400,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: sectionColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        // Amount
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 4),
                          child: TextField(
                            controller: _amountController,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly
                            ],
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 18),
                            decoration: InputDecoration(
                              hintText: '0',
                              border: InputBorder.none,
                              prefixIcon: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(CupertinoIcons.money_rubl,
                                      size: 20, color: accentColor),
                                  const SizedBox(width: 8),
                                  Text('Rp ',
                                      style: TextStyle(
                                          color: accentColor,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16)),
                                ],
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                  minWidth: 0, minHeight: 0),
                            ),
                          ),
                        ),
                        Divider(
                            height: 1,
                            indent: 52,
                            color: isDark ? Colors.white10 : Colors.black12),
                        // Wallet Selection
                        StreamBuilder<List<WalletModel>>(
                          stream: _walletsStream,
                          builder: (ctx, snapshot) {
                            final wallets = (snapshot.data ?? [])
                                .where((w) => !w.isDebt)
                                .toList();
                            return ListTile(
                              onTap: wallets.isEmpty
                                  ? null
                                  : () =>
                                      _showLocalWalletPicker(context, wallets),
                              leading: Icon(CupertinoIcons.creditcard,
                                  size: 20,
                                  color: primaryBlue.withOpacity(0.7)),
                              title: Text(
                                _selectedWallet?.walletName ?? 'Pilih Dompet',
                                style: TextStyle(
                                    fontSize: 15,
                                    color: _selectedWallet != null
                                        ? (isDark ? Colors.white : Colors.black)
                                        : (isDark
                                            ? Colors.white38
                                            : Colors.black38)),
                              ),
                              trailing: Icon(CupertinoIcons.chevron_right,
                                  size: 14,
                                  color:
                                      isDark ? Colors.white24 : Colors.black26),
                            );
                          },
                        ),
                        Divider(
                            height: 1,
                            indent: 52,
                            color: isDark ? Colors.white10 : Colors.black12),
                        // Note
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 4),
                          child: TextField(
                            controller: _noteController,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: InputDecoration(
                              hintText: 'Catatan (Opsional)',
                              hintStyle: TextStyle(
                                  color:
                                      isDark ? Colors.white38 : Colors.black38),
                              prefixIcon: Icon(CupertinoIcons.pencil,
                                  size: 20,
                                  color: primaryBlue.withOpacity(0.7)),
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value, IconData icon, bool isDark,
      {Color? color}) {
    return Row(
      children: [
        Icon(icon,
            size: 20,
            color: color ?? (isDark ? Colors.white54 : Colors.black54)),
        const SizedBox(width: 12),
        Text(label,
            style: TextStyle(
                color: isDark ? Colors.white54 : Colors.black54, fontSize: 14)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontWeight: FontWeight.w600, fontSize: 15, color: color)),
        ),
      ],
    );
  }
}

class _WalletTxGroup {
  final DateTime date;
  final List<TransactionModel> transactions;

  _WalletTxGroup(this.date, this.transactions);
}
