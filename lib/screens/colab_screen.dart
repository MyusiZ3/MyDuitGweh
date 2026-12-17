import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/firestore_service.dart';
import '../models/wallet_model.dart';
import '../models/transaction_model.dart';
import '../widgets/shimmer_loading.dart';
import '../utils/app_theme.dart';
import '../utils/currency_formatter.dart';
import '../utils/ui_helper.dart';
import '../utils/tone_dictionary.dart';
import '../l10n/app_strings.dart';
import '../utils/debouncer.dart';
import '../widgets/bottom_sheets/create_wallet_sheet.dart';
import '../widgets/bottom_sheets/edit_transaction_sheet.dart';
import '../widgets/wallet/slidable_delete_tile.dart';
import '../widgets/wallet/wallet_icon_avatar.dart';
import '../widgets/notched_section_card.dart';
import 'wallet_chat_screen.dart';

class ColabScreen extends StatefulWidget {
  const ColabScreen({super.key});

  @override
  State<ColabScreen> createState() => ColabScreenState();
}

class ColabScreenState extends State<ColabScreen> {
  final FirestoreService _firestoreService = FirestoreService();
  final String _uid = FirebaseAuth.instance.currentUser!.uid;
  final TextEditingController _searchController = TextEditingController();
  final Debouncer _searchDebouncer =
      Debouncer(delay: const Duration(milliseconds: 250));
  late final Stream<List<WalletModel>> _colabWalletsStream;
  String _searchQuery = "";
  bool _isSearchOpen = false;

  @override
  void initState() {
    super.initState();
    _colabWalletsStream = _firestoreService.getColabWalletsStream(_uid);
  }

  void resetSearch() {
    if (mounted) {
      _searchController.clear();
      setState(() {
        _searchQuery = "";
        _isSearchOpen = false;
      });
    }
  }

  @override
  void dispose() {
    _searchDebouncer.dispose();
    _searchController.dispose();
    super.dispose();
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
              child: CustomScrollView(
                cacheExtent: 400,
                physics: const BouncingScrollPhysics(),
                slivers: [
                  const SliverToBoxAdapter(child: SizedBox(height: 8)),
                  StreamBuilder<List<WalletModel>>(
                    stream: _colabWalletsStream,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData) {
                        return SliverPadding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 8),
                          sliver: SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (context, index) => const Padding(
                                padding: EdgeInsets.only(bottom: 10),
                                child: ShimmerWalletCard(),
                              ),
                              childCount: 4,
                            ),
                          ),
                        );
                      }

                      final wallets = snapshot.data ?? [];
                      final filteredWallets = wallets.where((w) {
                        return w.walletName
                            .toLowerCase()
                            .contains(_searchQuery);
                      }).toList();

                      if (wallets.isEmpty) {
                        return SliverFillRemaining(
                          hasScrollBody: false,
                          child: _buildEmptyState(isSearchEmpty: false),
                        );
                      }

                      if (filteredWallets.isEmpty) {
                        return SliverFillRemaining(
                          hasScrollBody: false,
                          child: _buildEmptyState(isSearchEmpty: true),
                        );
                      }

                      final totalBalance = wallets.fold<double>(
                        0.0,
                        (sum, w) => sum + w.balance,
                      );

                      return SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 130),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              if (index == 0) {
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 14),
                                  child: RepaintBoundary(
                                    child: _buildSummaryStrip(
                                      context,
                                      isDark: isDark,
                                      totalBalance: totalBalance,
                                      walletCount: wallets.length,
                                    ),
                                  ),
                                );
                              }
                              final wallet = filteredWallets[index - 1];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: RepaintBoundary(
                                  child: _ColabWalletCard(
                                    key: ValueKey(wallet.id),
                                    wallet: wallet,
                                    firestoreService: _firestoreService,
                                    currentUid: _uid,
                                  ),
                                ),
                              );
                            },
                            childCount: filteredWallets.length + 1,
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryStrip(
    BuildContext context, {
    required bool isDark,
    required double totalBalance,
    required int walletCount,
  }) {
    final surface = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final skyAccent = isDark ? AppColors.pastelSky : const Color(0xFF0284C7);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 0.8),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'colab_total_balance'.tr,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    CurrencyFormatter.formatCurrency(totalBalance),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: skyAccent.withOpacity(isDark ? 0.14 : 0.12),
              borderRadius: BorderRadius.circular(100),
            ),
            child: Text(
              'wallet_count'.trParams({'count': '$walletCount'}),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: skyAccent,
              ),
            ),
          ),
        ],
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
                    'colab_title'.tr,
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
        ],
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
            tooltip: 'common_search'.tr,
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
            icon: CupertinoIcons.person_badge_plus,
            tooltip: 'colab_join_tooltip'.tr,
            onPressed: _showJoinWalletDialog,
            isDark: isDark,
          ),
          _buildCircularIconButton(
            icon: CupertinoIcons.plus,
            tooltip: 'colab_create_tooltip'.tr,
            onPressed: () => showCreateWalletSheet(context),
            isDark: isDark,
            isPrimaryAccent: true,
          ),
        ],
      ),
    );
  }

  Widget _buildCircularIconButton({
    required IconData icon,
    required VoidCallback onPressed,
    required bool isDark,
    String? tooltip,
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
        tooltip: tooltip,
        icon: Icon(icon, size: 18),
        color: iconColor,
        onPressed: onPressed,
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        padding: EdgeInsets.zero,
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
            hintText: 'colab_search_hint'.tr,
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
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState({required bool isSearchEmpty}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final skyAccent = isDark ? AppColors.pastelSky : const Color(0xFF0284C7);
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 64, 32, 120),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: skyAccent.withOpacity(isDark ? 0.14 : 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isSearchEmpty
                      ? CupertinoIcons.search
                      : CupertinoIcons.person_2_fill,
                  size: 34,
                  color: skyAccent,
                ),
              ),
              const SizedBox(height: 22),
              Text(
                isSearchEmpty
                    ? 'colab_not_found_title'.tr
                    : ToneManager.t('colab_empty_title'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isSearchEmpty
                    ? 'colab_not_found_msg'.tr
                    : ToneManager.t('colab_empty_msg'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: textSecondary,
                ),
              ),
              if (!isSearchEmpty) ...[
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _showJoinWalletDialog,
                    icon:
                        const Icon(CupertinoIcons.person_badge_plus, size: 18),
                    label: Text(
                      'colab_join_btn'.tr,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      backgroundColor:
                          isDark ? AppColors.pastelLime : AppColors.textPrimary,
                      foregroundColor:
                          isDark ? AppColors.textOnPastel : Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: () => showCreateWalletSheet(context),
                    icon: const Icon(CupertinoIcons.plus, size: 18),
                    label: Text(
                      'colab_create_btn'.tr,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: textPrimary,
                      side: BorderSide(color: borderColor, width: 1),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showJoinWalletDialog() {
    final codeController = TextEditingController();
    bool isChecking = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (sbCtx, setModalState) {
          final isDark = Theme.of(sbCtx).brightness == Brightness.dark;
          final sheetBg = isDark ? const Color(0xFF121214) : Colors.white;
          final inputBg =
              isDark ? AppColors.surfaceDark : const Color(0xFFF4F4F5);
          final borderColor =
              isDark ? AppColors.borderDark : AppColors.borderLight;
          final textPrimary =
              isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
          final textSecondary =
              isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
          final skyAccent =
              isDark ? AppColors.pastelSky : const Color(0xFF0284C7);

          return Container(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 12,
              bottom: MediaQuery.of(sbCtx).viewInsets.bottom +
                  MediaQuery.of(sbCtx).padding.bottom +
                  20,
            ),
            decoration: BoxDecoration(
              color: sheetBg,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF3F3F46)
                        : const Color(0xFFD4D4D8),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'colab_join_sheet_title'.tr,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'colab_join_sheet_sub'.tr,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(sbCtx),
                      icon: Icon(CupertinoIcons.xmark,
                          size: 18, color: textSecondary),
                      style: IconButton.styleFrom(
                        backgroundColor: inputBg,
                        minimumSize: const Size(34, 34),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Container(
                  decoration: BoxDecoration(
                    color: inputBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: borderColor, width: 0.8),
                  ),
                  child: TextField(
                    controller: codeController,
                    maxLength: 6,
                    autofocus: true,
                    textCapitalization: TextCapitalization.characters,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 8,
                      color: textPrimary,
                    ),
                    cursorColor: skyAccent,
                    decoration: InputDecoration(
                      hintText: '• • • • • •',
                      counterText: '',
                      hintStyle: TextStyle(
                        color: textSecondary.withOpacity(0.4),
                        fontSize: 24,
                        letterSpacing: 8,
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: isChecking
                        ? null
                        : () async {
                            final code =
                                codeController.text.trim().toUpperCase();
                            if (code.length < 6) {
                              UIHelper.showErrorSnackBar(
                                  sbCtx, 'colab_join_err_len'.tr);
                              return;
                            }
                            setModalState(() => isChecking = true);
                            try {
                              final success = await _firestoreService
                                  .joinWalletByCode(code, _uid);
                              if (!sbCtx.mounted) return;
                              if (success) {
                                Navigator.pop(sbCtx);
                                if (mounted) {
                                  UIHelper.showSuccessSnackBar(
                                      context, 'colab_join_success'.tr);
                                }
                              } else {
                                UIHelper.showErrorSnackBar(
                                    sbCtx, 'colab_join_invalid'.tr);
                                setModalState(() => isChecking = false);
                              }
                            } catch (e) {
                              if (sbCtx.mounted) {
                                UIHelper.showErrorSnackBar(
                                  sbCtx,
                                  'wallet_join_failed'
                                      .trParams({'error': '$e'}),
                                );
                                setModalState(() => isChecking = false);
                              }
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      backgroundColor:
                          isDark ? AppColors.pastelLime : AppColors.textPrimary,
                      foregroundColor:
                          isDark ? AppColors.textOnPastel : Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: isChecking
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: isDark
                                  ? AppColors.textOnPastel
                                  : Colors.white,
                            ),
                          )
                        : Text(
                            'colab_join_submit'.tr,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 400), codeController.dispose);
    });
  }
}

class _ColabWalletCard extends StatefulWidget {
  final WalletModel wallet;
  final FirestoreService firestoreService;
  final String currentUid;

  const _ColabWalletCard({
    super.key,
    required this.wallet,
    required this.firestoreService,
    required this.currentUid,
  });

  @override
  State<_ColabWalletCard> createState() => _ColabWalletCardState();
}

class _ColabWalletCardState extends State<_ColabWalletCard> {
  bool _expanded = false;
  bool _showAllMembers = false;
  final Map<String, String> _memberNames = {};
  late Stream<int> _unreadStream;
  Stream<List<TransactionModel>>? _txStream;

  @override
  void initState() {
    super.initState();
    _loadMembers();
    _unreadStream = widget.firestoreService
        .getUnreadCountStream(widget.wallet.id, widget.currentUid);
  }

  @override
  void didUpdateWidget(covariant _ColabWalletCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.wallet.members.length != widget.wallet.members.length) {
      _loadMembers();
    }
  }

  Future<void> _loadMembers() async {
    final missingUids = widget.wallet.members
        .where((uid) => !_memberNames.containsKey(uid))
        .toList();
    if (missingUids.isEmpty) return;

    final results = await Future.wait(
      missingUids.map((uid) async {
        try {
          final info = await widget.firestoreService.getUserInfo(uid);
          return MapEntry(
            uid,
            (info?['displayName'] ?? info?['name'] ?? 'Pengguna').toString(),
          );
        } catch (_) {
          return MapEntry(uid, 'Pengguna');
        }
      }),
    );

    if (mounted) {
      setState(() {
        for (final entry in results) {
          _memberNames[entry.key] = entry.value;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final skyAccent = isDark ? AppColors.pastelSky : const Color(0xFF0284C7);
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return NotchedSectionCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Column(
          children: [
            // Header
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _expanded = !_expanded;
                    if (_expanded && _txStream == null) {
                      _txStream = widget.firestoreService
                          .getTransactionsStream(widget.wallet.id, limit: 20);
                    }
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 14, 16),
                  child: Row(
                    children: [
                      StreamBuilder<int>(
                        stream: _unreadStream,
                        builder: (context, unreadSnap) {
                          final unreadCount = unreadSnap.data ?? 0;

                          return Stack(
                            clipBehavior: Clip.none,
                            children: [
                              if (widget.wallet.iconKey != null &&
                                  widget.wallet.iconKey!.isNotEmpty)
                                WalletIconAvatar.fromWallet(
                                  widget.wallet,
                                  size: 44,
                                )
                              else
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: skyAccent
                                        .withOpacity(isDark ? 0.14 : 0.12),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    CupertinoIcons.person_2_fill,
                                    color: skyAccent,
                                    size: 20,
                                  ),
                                ),
                              if (unreadCount > 0)
                                Positioned(
                                  top: -3,
                                  right: -3,
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minWidth: 18,
                                      minHeight: 18,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 4),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? AppColors.expense
                                          : const Color(0xFFDC2626),
                                      borderRadius: BorderRadius.circular(100),
                                      border: Border.all(
                                        color: isDark
                                            ? AppColors.surfaceDark
                                            : AppColors.surface,
                                        width: 2,
                                      ),
                                    ),
                                    child: Center(
                                      child: Text(
                                        unreadCount > 9 ? '9+' : '$unreadCount',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.wallet.walletName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                                color: textPrimary,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'wallet_members_count'.trParams({
                                'count': '${widget.wallet.members.length}',
                              }),
                              style: TextStyle(
                                fontSize: 12,
                                color: textSecondary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            CurrencyFormatter.formatCurrency(
                                widget.wallet.balance),
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              color: textPrimary,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                          const SizedBox(height: 2),
                          AnimatedRotation(
                            turns: _expanded ? 0.5 : 0.0,
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            child: Icon(
                              CupertinoIcons.chevron_down,
                              size: 13,
                              color: textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Expanded section
            AnimatedSize(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _expanded
                  ? _buildExpandedContent()
                  : const SizedBox(width: double.infinity, height: 0),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExpandedContent() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final skyAccent = isDark ? AppColors.pastelSky : const Color(0xFF0284C7);
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final isOwner = widget.wallet.owner == widget.currentUid;
    final inviteCode = widget.wallet.inviteCode;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(height: 1, thickness: 0.8, color: borderColor),
          const SizedBox(height: 16),

          // Members section header + invite actions
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'colab_members_header'.tr,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                  color: textSecondary,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isOwner && inviteCode != null && inviteCode.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Material(
                        color: isDark
                            ? AppColors.surfaceVariantDark
                            : const Color(0xFFF4F4F5),
                        borderRadius: BorderRadius.circular(100),
                        child: InkWell(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: inviteCode));
                            HapticFeedback.lightImpact();
                            UIHelper.showSuccessSnackBar(
                              context,
                              'colab_code_copied'
                                  .trParams({'code': inviteCode}),
                            );
                          },
                          borderRadius: BorderRadius.circular(100),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(CupertinoIcons.doc_on_doc,
                                    size: 12, color: textSecondary),
                                const SizedBox(width: 5),
                                Text(
                                  inviteCode,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.8,
                                    color: isDark
                                        ? AppColors.textPrimaryDark
                                        : AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (isOwner)
                    Material(
                      color: skyAccent.withOpacity(isDark ? 0.14 : 0.12),
                      borderRadius: BorderRadius.circular(100),
                      child: InkWell(
                        onTap: _showAddMemberDialog,
                        borderRadius: BorderRadius.circular(100),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(CupertinoIcons.person_add_solid,
                                  size: 12, color: skyAccent),
                              const SizedBox(width: 5),
                              Text(
                                'colab_invite_btn'.tr,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: skyAccent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildMembersList(),

          const SizedBox(height: 16),

          // Chat & Leave Actions
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => WalletChatScreen(
                            walletId: widget.wallet.id,
                            walletName: widget.wallet.walletName,
                          ),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      minimumSize: const Size(0, 44),
                      backgroundColor:
                          isDark ? AppColors.pastelLime : AppColors.textPrimary,
                      foregroundColor:
                          isDark ? AppColors.textOnPastel : Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      'colab_open_chat'.tr,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ),
              ),
              if (!isOwner) ...[
                const SizedBox(width: 10),
                SizedBox(
                  height: 44,
                  width: 44,
                  child: Material(
                    color:
                        (isDark ? AppColors.expense : const Color(0xFFDC2626))
                            .withOpacity(0.12),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      onTap: () async {
                        HapticFeedback.heavyImpact();
                        final confirm = await UIHelper.showConfirmDialog(
                          context: context,
                          title: ToneManager.t('dialog_leave_wallet_title'),
                          message: ToneManager.t('dialog_leave_wallet_msg'),
                        );
                        if (confirm == true) {
                          await widget.firestoreService
                              .leaveWallet(widget.wallet.id, widget.currentUid);
                          if (mounted) {
                            UIHelper.showSuccessSnackBar(
                                context, 'toast_colab_left'.tr);
                          }
                        }
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Icon(
                        CupertinoIcons.square_arrow_right,
                        size: 18,
                        color: isDark
                            ? AppColors.expense
                            : const Color(0xFFDC2626),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 18),
          _buildTransactionsList(),
        ],
      ),
    );
  }

  Widget _buildMembersList() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final members = widget.wallet.members;
    const int limit = 6;
    final bool hasMore = members.length > limit;
    final displayMembers =
        _showAllMembers ? members : members.take(limit).toList();
    final skyAccent = isDark ? AppColors.pastelSky : const Color(0xFF0284C7);
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ...displayMembers.map((uid) {
          final name = _memberNames[uid] ?? '...';
          final isOwner = uid == widget.wallet.owner;
          final isMe = uid == widget.currentUid;
          final canKick = widget.wallet.owner == widget.currentUid && !isOwner;

          return Container(
            padding: EdgeInsets.fromLTRB(10, 6, canKick ? 6 : 11, 6),
            decoration: BoxDecoration(
              color: isOwner
                  ? skyAccent.withOpacity(isDark ? 0.14 : 0.10)
                  : (isDark
                      ? AppColors.surfaceVariantDark
                      : const Color(0xFFF4F4F5)),
              borderRadius: BorderRadius.circular(100),
              border: Border.all(
                color: isOwner ? skyAccent.withOpacity(0.28) : borderColor,
                width: 0.8,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isOwner) ...[
                  Icon(CupertinoIcons.star_fill, size: 10, color: skyAccent),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    isMe ? '$name (${'common_you'.tr})' : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight:
                          isOwner || isMe ? FontWeight.w700 : FontWeight.w500,
                      color: isOwner ? skyAccent : textPrimary,
                    ),
                  ),
                ),
                if (canKick) ...[
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: () async {
                      HapticFeedback.heavyImpact();
                      final confirm = await UIHelper.showConfirmDialog(
                        context: context,
                        title: ToneManager.t('dialog_kick_member_title'),
                        message: ToneManager.t('dialog_kick_member_msg'),
                      );
                      if (confirm == true) {
                        await widget.firestoreService
                            .kickMember(widget.wallet.id, uid);
                        if (mounted) {
                          UIHelper.showSuccessSnackBar(
                              context, 'toast_colab_kicked'.tr);
                        }
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                        color: AppColors.expense.withOpacity(0.14),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(CupertinoIcons.xmark,
                          size: 10, color: AppColors.expense),
                    ),
                  ),
                ],
              ],
            ),
          );
        }),
        if (hasMore)
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _showAllMembers = !_showAllMembers);
              },
              borderRadius: BorderRadius.circular(100),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(100),
                  border: Border.all(color: borderColor, width: 0.8),
                ),
                child: Text(
                  _showAllMembers
                      ? 'common_less'.tr
                      : 'common_more'
                          .trParams({'count': '${members.length - limit}'}),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: textSecondary,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTransactionsList() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final incomeColor = isDark ? AppColors.income : const Color(0xFF059669);
    final expenseColor = isDark ? AppColors.expense : const Color(0xFFDC2626);
    final transferColor =
        isDark ? const Color(0xFF38BDF8) : AppColors.pastelBlue;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'colab_tx_header'.tr,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
                color: textSecondary,
              ),
            ),
            Text(
              'colab_tx_latest'.tr,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        StreamBuilder<List<TransactionModel>>(
          stream: _txStream ??= widget.firestoreService
              .getTransactionsStream(widget.wallet.id, limit: 20),
          builder: (context, snapshot) {
            if (!snapshot.hasData || snapshot.data!.isEmpty) {
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.surfaceVariantDark.withOpacity(0.5)
                      : const Color(0xFFF4F4F5),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    Icon(CupertinoIcons.tray, size: 26, color: textSecondary),
                    const SizedBox(height: 8),
                    Text(
                      'colab_tx_empty'.tr,
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            }

            final transactions = snapshot.data!;

            return ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 4),
                physics: const BouncingScrollPhysics(),
                itemCount: transactions.length,
                separatorBuilder: (_, __) => Divider(
                  height: 1,
                  thickness: 0.8,
                  indent: 34,
                  color: borderColor,
                ),
                itemBuilder: (context, index) {
                  final txn = transactions[index];
                  final isTransfer = txn.isTransfer;
                  final isIncome = isTransfer
                      ? txn.targetWalletId == widget.wallet.id
                      : txn.isIncome;
                  final color = isTransfer
                      ? (isIncome ? incomeColor : transferColor)
                      : (isIncome ? incomeColor : expenseColor);
                  final sign = isIncome ? '+' : '-';

                  final creatorName = txn.createdByName.trim().isNotEmpty
                      ? txn.createdByName
                      : (_memberNames[txn.createdBy] ?? '');
                  final relativeDate =
                      CurrencyFormatter.formatRelativeDate(txn.date);
                  final subtitle = creatorName.isNotEmpty
                      ? '$relativeDate • $creatorName'
                      : relativeDate;

                  return SlidableDeleteTile(
                    key: Key(txn.id),
                    onEdit: () async {
                      if (txn.createdBy != widget.currentUid) {
                        UIHelper.showErrorSnackBar(
                            context, 'tx_edit_not_creator'.tr);
                        return;
                      }
                      await showEditTransactionSheet(
                        context,
                        transaction: txn,
                        firestoreService: widget.firestoreService,
                      );
                    },
                    onDelete: () async {
                      if (txn.createdBy != widget.currentUid) {
                        UIHelper.showErrorSnackBar(
                            context, ToneManager.t('error_not_creator_delete'));
                        return;
                      }
                      final confirmed = await UIHelper.showConfirmDialog(
                        context: context,
                        title: ToneManager.t('dialog_del_tx_title'),
                        message: ToneManager.t('dialog_del_tx_msg'),
                      );
                      if (confirmed == true) {
                        await widget.firestoreService.deleteTransaction(txn);
                        if (context.mounted) {
                          UIHelper.showSuccessSnackBar(
                              context, 'wallet_tx_deleted'.tr);
                        }
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          Icon(
                            TransactionCategory.getIconForCategory(
                                txn.category),
                            color: color,
                            size: 20,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  txn.category.trCategory,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.2,
                                    color: textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '$sign${CurrencyFormatter.formatCurrency(txn.amount)}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                              color: color,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ],
    );
  }

  void _showAddMemberDialog() {
    final emailController = TextEditingController();
    bool isSending = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setModalState) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final sheetBg = isDark ? const Color(0xFF121214) : Colors.white;
        final inputBg =
            isDark ? AppColors.surfaceDark : const Color(0xFFF4F4F5);
        final borderColor =
            isDark ? AppColors.borderDark : AppColors.borderLight;
        final textPrimary =
            isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
        final textSecondary =
            isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
        final skyAccent =
            isDark ? AppColors.pastelSky : const Color(0xFF0284C7);

        return Container(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 12,
            bottom: MediaQuery.of(ctx).viewInsets.bottom +
                MediaQuery.of(ctx).padding.bottom +
                20,
          ),
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF3F3F46)
                        : const Color(0xFFD4D4D8),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'colab_invite_title'.tr,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'colab_invite_sub'.tr,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: Icon(CupertinoIcons.xmark,
                          size: 18, color: textSecondary),
                      style: IconButton.styleFrom(
                        backgroundColor: inputBg,
                        minimumSize: const Size(34, 34),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: emailController,
                  autofocus: true,
                  keyboardType: TextInputType.emailAddress,
                  style: TextStyle(
                    fontSize: 14,
                    color: textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'contoh@email.com',
                    hintStyle: TextStyle(color: textSecondary),
                    prefixIcon:
                        Icon(CupertinoIcons.mail, size: 18, color: skyAccent),
                    filled: true,
                    fillColor: inputBg,
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: borderColor, width: 0.8),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: skyAccent, width: 1.4),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: isSending
                        ? null
                        : () async {
                            final email = emailController.text.trim();
                            if (email.isEmpty) {
                              UIHelper.showErrorSnackBar(
                                  ctx, 'toast_email_empty'.tr);
                              return;
                            }
                            if (!email.contains('@') || !email.contains('.')) {
                              UIHelper.showErrorSnackBar(
                                  ctx, 'toast_email_invalid'.tr);
                              return;
                            }
                            setModalState(() => isSending = true);
                            final success =
                                await widget.firestoreService.addMemberByEmail(
                              widget.wallet.id,
                              email,
                            );
                            if (!ctx.mounted) return;
                            Navigator.pop(ctx);
                            if (success) {
                              if (mounted) {
                                UIHelper.showSuccessSnackBar(
                                    context, 'toast_invite_sent'.tr);
                              }
                            } else {
                              if (mounted) {
                                UIHelper.showErrorSnackBar(
                                    context, 'toast_invite_not_found'.tr);
                              }
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          isDark ? AppColors.pastelLime : AppColors.textPrimary,
                      foregroundColor:
                          isDark ? AppColors.textOnPastel : Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: isSending
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: isDark
                                  ? AppColors.textOnPastel
                                  : Colors.white,
                            ),
                          )
                        : Text(
                            'colab_invite_send'.tr,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    ).whenComplete(() {
      Future.delayed(
          const Duration(milliseconds: 400), emailController.dispose);
    });
  }
}
