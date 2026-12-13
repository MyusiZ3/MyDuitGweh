import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

import '../services/firestore_service.dart';
import '../services/auth_service.dart';
import '../services/connectivity_service.dart';
import '../services/notification_service.dart';
import '../models/wallet_model.dart';
import '../widgets/shimmer_loading.dart';
import '../models/debt_model.dart';
import '../services/debt_service.dart';
import '../services/auto_transaction_service.dart';
import '../utils/currency_formatter.dart';
import '../utils/app_theme.dart';
import '../utils/ui_helper.dart';
import '../utils/tone_dictionary.dart';
import '../l10n/app_strings.dart';
import 'main_nav.dart';
import 'add_transaction_screen.dart';
import 'notifications_screen.dart';
import 'profile_screen.dart';
import '../models/survey_config_model.dart';
import '../utils/debouncer.dart';

import '../widgets/home/home_sliver_app_bar.dart';
import '../widgets/home/home_balance_card.dart';
import '../widgets/home/home_wallet_list.dart';
import '../widgets/home/home_recent_transactions.dart';
import '../widgets/home/home_recent_transactions_header.dart';
import '../widgets/home/home_bento_grid.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  /// Notifies other tabs (e.g. ReportScreen) immediately when monthly budget changes.
  static final ValueNotifier<double?> monthlyBudgetNotifier =
      ValueNotifier<double?>(null);

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final FirestoreService _firestoreService = FirestoreService();
  final AuthService _authService = AuthService();
  final NotificationService _notificationService = NotificationService();
  final DebtService _debtService = DebtService();
  final RefreshThrottle _refreshThrottle = RefreshThrottle();
  final String _uid = FirebaseAuth.instance.currentUser!.uid;

  bool _isNotificationEnabled = false;
  bool _isBalanceVisible = true;
  final Set<String> _dismissedBroadcasts = {};
  final Set<String> _seenBroadcasts = {};
  double _monthlyBudget = 0.0;
  TimeOfDay _reminderTime = const TimeOfDay(hour: 20, minute: 0);
  StreamSubscription? _notifListener;
  bool _isAdmin = false;
  bool _isSuperAdmin = false;
  late Stream<List<WalletModel>> _walletsStream;
  late Stream<List<DebtModel>> _debtsStream;
  late Stream<double> _todayExpenseStream;
  late Stream<DocumentSnapshot> _maintenanceConfigStream;
  late Stream<List<Map<String, dynamic>>> _broadcastsBannerStream;
  StreamSubscription? _broadcastSub;
  int _unreadBroadcasts = 0;
  int _unreadPersonal = 0;
  List<Map<String, dynamic>> _currentActiveBroadcasts = [];
  final Set<String> _shownPopupBroadcastIds = {};
  bool _isBroadcastPopupOpen = false;

  @override
  void initState() {
    super.initState();
    // VITAL: Inisialisasi stream SECEPATNYA sebelum build pertama berjalan
    _walletsStream = _firestoreService.getWalletsStream(_uid);
    _debtsStream = _debtService.getUserDebts(_uid);
    _todayExpenseStream = _firestoreService.getTodayExpenseStream(_uid);
    _maintenanceConfigStream = _firestoreService.getMaintenanceConfigStream();
    _broadcastsBannerStream = _firestoreService.getBroadcastsStream();
    _handleInit();
  }

  Future<void> _handleInit() async {
    await _notificationService.init(); // Inisiasi & Minta Izin Notifikasi awal
    _loadSettings();
    AutoTransactionService.loadPending(_uid);
    _initNotificationListener();
    _checkAdminRole();
    _initSurveyListener();
  }

  StreamSubscription? _surveyConfigSub;
  SurveyConfigModel? _currentSurveyConfig;

  void _initSurveyListener() {
    _surveyConfigSub =
        _firestoreService.getSurveyConfigStream().listen((config) {
      if (!mounted) return;

      // If status changed from inactive to active, and we are not in admin mode
      if (_currentSurveyConfig != null &&
          !_currentSurveyConfig!.isAvailable &&
          config.isAvailable &&
          !_isAdmin) {
        UIHelper.showSuccessSnackBar(
            context, 'toast_survey_available'.tr);
      }

      setState(() => _currentSurveyConfig = config);
    });
  }

  void _initNotificationListener() {
    // 1. Listen for standard user notifications (Personal / Wallet)
    _notifListener = FirebaseFirestore.instance
        .collection('users')
        .doc(_uid)
        .collection('notifications')
        .where('isRead', isEqualTo: false)
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;

      // Update unread count for personal notifications
      setState(() => _unreadPersonal = snapshot.docs.length);

      for (var change in snapshot.docChanges) {
        if (change.type == DocumentChangeType.added) {
          final data = change.doc.data() as Map<String, dynamic>;
          final docId = change.doc.id;
          final displayCount = data['displayCount'] ?? 0;
          final title = data['title'] ?? '📢 Kabar Baru!';
          final message = data['message'] ?? '';

          // Show Instant Notification (System/Tray)
          _notificationService.showInstant(
            id: docId.hashCode,
            title: title,
            body: message.replaceAll('*', '').replaceAll('_', ''),
          );

          // Premium In-App Dialog (hanya untuk notifikasi sistem/broadcast, bukan undangan dompet)
          final notifType = data['type']?.toString() ?? 'info';
          if (displayCount < 2 && notifType != 'invite') {
            _showPremiumBroadcast(docId, title, message,
                currentCount: displayCount);
          }
        }
      }
    });

    // 2. Listen for GLOBAL announcements (Systemwide)
    _broadcastSub = _firestoreService
        .getBroadcastsStream(includePast: false)
        .listen((broadcasts) async {
      if (!mounted) return;
      final prefs = await SharedPreferences.getInstance();
      final lastNotifiedId =
          prefs.getString('${_uid}_last_notified_broadcast_id') ??
              prefs.getString('last_notified_broadcast_id') ??
              '';

      // Track active broadcasts for marking as seen later
      final activeBroadcasts =
          broadcasts.where((b) => b['status'] == 'ongoing').toList();
      _currentActiveBroadcasts = activeBroadcasts;

      // Local Schedule for Pending Broadcasts
      final pendingBroadcasts =
          broadcasts.where((b) => b['status'] == 'pending').toList();
      for (var b in pendingBroadcasts) {
        final rawId = b['id']?.toString();
        final rawTime = b['scheduledTime'];

        if (rawId != null && rawTime != null && rawTime is Timestamp) {
          try {
            final time = rawTime.toDate();
            _notificationService.scheduleBroadcast(
              id: rawId.hashCode,
              title: b['title']?.toString() ?? 'Pengumuman',
              body: b['message']?.toString() ?? 'Ada info penting nih!',
              scheduledTime: time,
            );
          } catch (e) {
            debugPrint('Error scheduling locally: $e');
          }
        }
      }

      // Unread = active + not yet SEEN by user (not dismissed)
      final unseenCount = activeBroadcasts
          .where((b) => b['id'] != null && !_seenBroadcasts.contains(b['id']))
          .length;

      setState(() => _unreadBroadcasts = unseenCount);

      if (activeBroadcasts.isNotEmpty) {
        final latest = activeBroadcasts.first;
        final latestId = latest['id'] as String;

        // Show System Notification IF we haven't notified for this specific ID before
        if (latestId != lastNotifiedId) {
          _notificationService.showInstant(
            id: latestId.hashCode,
            title: latest['title'] ?? '📣 MyDuitGweh Update',
            body: latest['message'] ?? 'Ada info menarik nih buat kamu!',
          );
          await prefs.setString('${_uid}_last_notified_broadcast_id', latestId);

          // Premium In-App Dialog for Broadcast
          if (mounted) {
            _showPremiumBroadcast(
              null,
              latest['title'] ?? 'PENGUMUMAN',
              latest['message'] ?? 'Ada info menarik nih buat kamu!',
            );
          }
        }
      }
    });
  }

  void _showPremiumBroadcast(String? docId, String title, String message,
      {int? currentCount}) {
    if (!mounted || _isBroadcastPopupOpen) return;
    _isBroadcastPopupOpen = true;

    if (docId != null && currentCount != null) {
      FirebaseFirestore.instance
          .collection('users')
          .doc(_uid)
          .collection('notifications')
          .doc(docId)
          .update({'displayCount': currentCount + 1});
    }

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      barrierColor: Colors.black.withOpacity(0.4),
      transitionDuration: const Duration(milliseconds: 500),
      pageBuilder: (ctx, anim1, anim2) => Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.78,
          ),
          child: Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xE61C1C1E) // 0.9 opacity
                  : const Color(0xD9FFFFFF), // 0.85 opacity
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                  color: Theme.of(context).dividerColor.withOpacity(0.1),
                  width: 1),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x1A000000), // 0.1 opacity
                    blurRadius: 10,
                    offset: Offset(0, 10)),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 4,
                  width: 40,
                  decoration: BoxDecoration(
                      color: Colors.black12,
                      borderRadius: BorderRadius.circular(2)),
                ),
                const SizedBox(height: 24),
                Icon(CupertinoIcons.sparkles,
                    color: AppColors.primary, size: 32),
                const SizedBox(height: 16),
                Text(title.toUpperCase(),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2,
                        color: AppColors.primary,
                        decoration: TextDecoration.none)),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Material(
                        color: Colors.transparent,
                        child: _renderMarkdown(message)),
                  ),
                ),
                const SizedBox(height: 32),
                GestureDetector(
                  onTap: () => Navigator.pop(ctx),
                  child: Container(
                    width: double.infinity,
                    height: 54,
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? Colors.white
                          : Colors.black,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Center(
                      child: Text('OK, UNDERSTOOD',
                          style: TextStyle(
                              color: Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? Colors.black
                                  : Colors.white,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              fontSize: 13,
                              decoration: TextDecoration.none)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      transitionBuilder: (ctx, anim1, anim2, child) => FadeTransition(
        opacity: anim1,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.1), end: Offset.zero)
              .animate(
                  CurvedAnimation(parent: anim1, curve: Curves.easeOutCubic)),
          child: child,
        ),
      ),
    ).whenComplete(() => _isBroadcastPopupOpen = false);
  }

  Widget _renderMarkdown(String text) {
    // Parser Sederhana untuk Bold (**) dan Italic (*)
    List<TextSpan> spans = [];
    final regExp = RegExp(r'(\*\*.*?\*\*|\*.*?\*)');
    int lastMatchEnd = 0;

    for (var match in regExp.allMatches(text)) {
      // Teks sebelum match
      if (match.start > lastMatchEnd) {
        spans.add(TextSpan(text: text.substring(lastMatchEnd, match.start)));
      }

      String found = match.group(0)!;
      if (found.startsWith('**')) {
        spans.add(TextSpan(
            text: found.substring(2, found.length - 2),
            style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Theme.of(context).textTheme.titleLarge?.color)));
      } else {
        spans.add(TextSpan(
            text: found.substring(1, found.length - 1),
            style: TextStyle(
                fontStyle: FontStyle.italic,
                color: Theme.of(context).textTheme.titleLarge?.color)));
      }
      lastMatchEnd = match.end;
    }

    if (lastMatchEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastMatchEnd)));
    }

    return RichText(
      textAlign: TextAlign.center,
      text: TextSpan(
        style: TextStyle(
            fontSize: 15,
            color: Theme.of(context).textTheme.bodyMedium?.color,
            height: 1.5),
        children: spans,
      ),
    );
  }

  @override
  void dispose() {
    _notifListener?.cancel();
    _broadcastSub?.cancel();
    _surveyConfigSub?.cancel();
    super.dispose();
  }

  Future<void> _loadSettings({bool rescheduleReminder = true}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _isNotificationEnabled = prefs.getBool('use_notifications') ?? false;
      _isBalanceVisible = prefs.getBool('${_uid}_show_balance') ??
          prefs.getBool('show_balance') ??
          true;
      _monthlyBudget = prefs.getDouble('${_uid}_monthly_budget') ??
          prefs.getDouble('monthly_budget') ??
          0.0;
      final dismissedList =
          prefs.getStringList('${_uid}_dismissed_broadcasts') ??
              prefs.getStringList('dismissed_broadcasts') ??
              [];
      _dismissedBroadcasts.clear();
      _dismissedBroadcasts.addAll(dismissedList);
      final seenList = prefs.getStringList('${_uid}_seen_broadcasts') ??
          prefs.getStringList('seen_broadcasts') ??
          [];
      _seenBroadcasts.clear();
      _seenBroadcasts.addAll(seenList);

      final savedHour = prefs.getInt('reminder_hour') ?? 20;
      final savedMinute = prefs.getInt('reminder_minute') ?? 0;
      _reminderTime = TimeOfDay(hour: savedHour, minute: savedMinute);
    });
    HomeScreen.monthlyBudgetNotifier.value = _monthlyBudget;

    // Re-schedule notification on startup to ensure latest channel settings are applied
    if (rescheduleReminder && _isNotificationEnabled) {
      try {
        await _notificationService.scheduleDailyReminder(
          hour: _reminderTime.hour,
          minute: _reminderTime.minute,
        );
      } catch (e) {
        debugPrint('Auto-schedule notification failed: $e');
      }
    }
  }

  Future<void> _saveDismissedBroadcast(String id) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() => _dismissedBroadcasts.add(id));
    await prefs.setStringList(
        '${_uid}_dismissed_broadcasts', _dismissedBroadcasts.toList());
  }

  Future<void> _checkAdminRole() async {
    // Pengecekan pertama (Langsung & Force Refresh)
    bool isAdmin = await _authService.isAdmin(uid: _uid, forceRefresh: true);
    bool isSuper =
        await _authService.isSuperAdmin(uid: _uid, forceRefresh: true);

    // Jika gagal, coba lagi sekali setelah 1.5 detik
    // (Beri napas buat Firestore sinkron data session/role)
    if (!isAdmin) {
      await Future.delayed(const Duration(milliseconds: 1500));
      isAdmin = await _authService.isAdmin(uid: _uid, forceRefresh: true);
      isSuper = await _authService.isSuperAdmin(uid: _uid, forceRefresh: true);
    }

    if (mounted) {
      setState(() {
        _isAdmin = isAdmin;
        _isSuperAdmin = isSuper;
      });
    }
  }

  Future<void> _handleRefresh() async {
    if (!_refreshThrottle.canRefresh) {
      UIHelper.showInfoSnackBar(context, 'toast_refresh_wait'.tr);
      return;
    }

    // Mark as refreshed to start cooldown
    _refreshThrottle.markRefreshed();

    // Karena menggunakan StreamBuilder, data otomatis terupdate.
    // Kita berikan delay kecil untuk estetika UX (memberi rasa 'loading').
    await Future.delayed(const Duration(milliseconds: 800));

    if (mounted) {
      final isOnline = await ConnectivityService.isOnline();

      if (isOnline) {
        // Source of Truth Repair: Recalculate all balances from transactions
        await _firestoreService.syncAllBalances(_uid);
        await _loadSettings();
        if (!mounted) return;
        UIHelper.showSuccessSnackBar(context, 'toast_sync_success'.tr);
      } else {
        await _loadSettings();
        if (!mounted) return;
        UIHelper.showInfoSnackBar(context, 'toast_sync_offline'.tr);
      }
    }
  }

  void _handleNotificationsTap() async {
    // Mark all current broadcasts as seen
    final prefs = await SharedPreferences.getInstance();
    for (var b in _currentActiveBroadcasts) {
      final id = b['id'] as String?;
      if (id != null) _seenBroadcasts.add(id);
    }
    await prefs.setStringList(
        '${_uid}_seen_broadcasts', _seenBroadcasts.toList());
    if (!mounted) return;
    setState(() => _unreadBroadcasts = 0);

    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const NotificationsScreen()),
    );

    // Refresh after returning (in case they deleted some personal notifs or seen broadcasts)
    if (mounted) _loadSettings();
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser; // Test edit

    return ValueListenableBuilder<AppTone>(
      valueListenable: ToneManager.notifier,
      builder: (context, activeTone, child) {
        return Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: StreamBuilder<List<WalletModel>>(
            stream: _walletsStream,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const ShimmerHomeScreen();
              }
              if (!snapshot.hasData) {
                return Center(child: Text('common_no_data'.tr));
              }

              final wallets = snapshot.data!;
              final walletIds = wallets.map((w) => w.id).toList();
              final totalBalance =
                  wallets.fold<double>(0, (acc, w) => acc + w.balance);

              return StreamBuilder<List<DebtModel>>(
                stream: _debtsStream,
                builder: (context, debtSnapshot) {
                  double totalDebt = 0;
                  double totalReceivable = 0;

                  if (debtSnapshot.hasData) {
                    for (var debt in debtSnapshot.data!) {
                      if (debt.status != 'completed') {
                        final remaining = debt.totalAmount - debt.paidAmount;
                        if (debt.type == 'utang') {
                          totalDebt += remaining;
                        } else {
                          totalReceivable += remaining;
                        }
                      }
                    }
                  }

                  final netWorth = totalBalance - totalDebt + totalReceivable;

                  return RefreshIndicator(
                    onRefresh: _handleRefresh,
                    color: AppColors.primary,
                    backgroundColor: Colors.white,
                    child: CustomScrollView(
                      cacheExtent: 450,
                      physics: const AlwaysScrollableScrollPhysics(
                          parent: BouncingScrollPhysics()),
                      slivers: [
                        // 1. STICKY APP BAR
                        HomeSliverAppBar(
                          user: user,
                          isAdmin: _isAdmin,
                          isSuperAdmin: _isSuperAdmin,
                          unreadBroadcasts: _unreadBroadcasts + _unreadPersonal,
                          uid: _uid,
                          onProfileTap: _showProfileMenu,
                          onNotificationsTap: _handleNotificationsTap,
                        ),

                        // 1.5 BROADCAST & MAINTENANCE BANNERS
                        SliverToBoxAdapter(
                          child: _buildBroadcastAndMaintenanceBanners(),
                        ),

                        // 2. MAIN BALANCE CARD
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                          sliver: SliverToBoxAdapter(
                            child: StreamBuilder<double>(
                              stream: _todayExpenseStream,
                              builder: (context, todayExpenseSnapshot) {
                                final todayExpense =
                                    todayExpenseSnapshot.data ?? 0.0;

                                return RepaintBoundary(
                                  child: HomeBalanceCard(
                                    totalBalance: totalBalance,
                                    netWorth: netWorth,
                                    todayExpense: todayExpense,
                                    isBalanceVisible: _isBalanceVisible,
                                    onToggleVisibility: () {
                                      setState(() {
                                        _isBalanceVisible = !_isBalanceVisible;
                                      });
                                      SharedPreferences.getInstance()
                                          .then((prefs) {
                                        prefs.setBool('${_uid}_show_balance',
                                            _isBalanceVisible);
                                      });
                                    },
                                  ),
                                );
                              },
                            ),
                          ),
                        ),

                        // 2.5 QUICK ACTIONS ROW (Send, Request, TopUp, More)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 8),
                            child: _buildQuickActionsRow(context),
                          ),
                        ),

                        // 3. BENTO GRID (Budget Tracker, Daily Spend, Insights)
                        SliverPadding(
                          padding: const EdgeInsets.only(top: 16),
                          sliver: SliverToBoxAdapter(
                            child: RepaintBoundary(
                              child: HomeBentoGrid(
                                uid: _uid,
                                monthlyBudget: _monthlyBudget,
                                netWorth: netWorth,
                                firestoreService: _firestoreService,
                              ),
                            ),
                          ),
                        ),

                        // 4. WALLET SUMMARY
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(24, 32, 24, 12),
                            child: Text(
                              'home_wallet_list_title'.tr,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.5,
                                color: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.color,
                              ),
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.only(bottom: 8),
                          sliver: SliverToBoxAdapter(
                            child: RepaintBoundary(
                              child: HomeWalletList(
                                wallets: wallets,
                                isBalanceVisible: _isBalanceVisible,
                              ),
                            ),
                          ),
                        ),

                        // 4.5 PENDING AUTO-BANK TRANSACTIONS (MANUAL ACC)
                        SliverToBoxAdapter(
                          child: ValueListenableBuilder<List<PendingAutoTx>>(
                            valueListenable:
                                AutoTransactionService.pendingNotifier,
                            builder: (context, pendingList, _) {
                              if (pendingList.isEmpty) {
                                return const SizedBox.shrink();
                              }
                              return _buildPendingAutoTxCard(
                                context,
                                pendingList,
                              );
                            },
                          ),
                        ),

                        // 5. RECENT TRANSACTIONS
                        const HomeRecentTransactionsHeader(),
                        HomeRecentTransactions(
                          walletIds: walletIds,
                          firestoreService: _firestoreService,
                        ),
                        // Bottom spacer for floating navbar
                        const SliverToBoxAdapter(
                          child: SizedBox(height: 150),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildPendingAutoTxCard(
    BuildContext context,
    List<PendingAutoTx> items,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? AppColors.surfaceDark : AppColors.surface;
    final border = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final accentBg = isDark ? AppColors.pastelLime : AppColors.textPrimary;
    final accentFg = isDark ? AppColors.textOnPastel : Colors.white;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border, width: 0.9),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  CupertinoIcons.bolt_horizontal_circle_fill,
                  size: 16,
                  color: isDark ? AppColors.pastelLime : AppColors.textPrimary,
                ),
                const SizedBox(width: 8),
                Text(
                  'pending_tx_title'.trParams({'count': '${items.length}'}),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ...items.take(3).map((item) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${item.sourceApp} · ${item.category.trCategory}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.description,
                            style: TextStyle(
                              fontSize: 11,
                              color: textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${item.isIncome ? '+' : '-'}${CurrencyFormatter.formatCurrency(item.amount)}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: item.isIncome
                            ? AppColors.income
                            : AppColors.expense,
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () async {
                        await AutoTransactionService.approvePending(
                          uid: _uid,
                          item: item,
                        );
                        if (context.mounted) {
                          UIHelper.showSuccessSnackBar(
                              context, 'pending_tx_approved'.tr);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: accentBg,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'pending_tx_approve'.tr,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: accentFg,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    GestureDetector(
                      onTap: () => AutoTransactionService.dismissPending(
                        uid: _uid,
                        pendingId: item.id,
                      ),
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
              );
            }),
          ],
        ),
      ),
    );
  }

  Future<void> _showProfileMenu() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          isAdmin: _isAdmin,
          isSuperAdmin: _isSuperAdmin,
          initialSurveyConfig: _currentSurveyConfig,
        ),
      ),
    );
    if (mounted) {
      await _loadSettings(rescheduleReminder: false);
    }
  }

  Widget _buildBroadcastAndMaintenanceBanners() {
    return Column(
      children: [
        // 1. Maintenance Stream
        StreamBuilder<DocumentSnapshot>(
          stream: _maintenanceConfigStream,
          builder: (context, snapshot) {
            if (!snapshot.hasData || !snapshot.data!.exists) {
              return const SizedBox();
            }
            final config = snapshot.data!.data() as Map<String, dynamic>? ?? {};
            final isMaintenance = config['isMaintenance'] ?? false;
            final startTime =
                (config['maintenanceStartTime'] as Timestamp?)?.toDate();
            final msg = config['message'] ?? 'Maintenance mode aktif.';

            final now = DateTime.now();
            final isRelevant = isMaintenance ||
                (startTime != null && startTime.difference(now).inHours < 24);

            if (!isRelevant) return const SizedBox();

            return Container(
              margin: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).brightness == Brightness.dark
                    ? (isMaintenance
                        ? Colors.red.withOpacity(0.1)
                        : Colors.orange.withOpacity(0.1))
                    : (isMaintenance ? Colors.red[50] : Colors.orange[50]),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                    color: (isMaintenance
                        ? (Theme.of(context).brightness == Brightness.dark
                            ? Colors.red.withOpacity(0.3)
                            : Colors.red[100])
                        : (Theme.of(context).brightness == Brightness.dark
                            ? Colors.orange.withOpacity(0.3)
                            : Colors.orange[100]))!),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: (isMaintenance ? Colors.red : Colors.orange)
                          .withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isMaintenance
                          ? CupertinoIcons.hammer_fill
                          : CupertinoIcons.clock_fill,
                      color: isMaintenance ? Colors.red : Colors.orange,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isMaintenance
                              ? 'SISTEM SEDANG DIPERBAIKI'
                              : 'JADWAL PEMELIHARAAN',
                          style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                              color: isMaintenance
                                  ? (Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.red[300]
                                      : Colors.red[900])
                                  : (Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.orange[300]
                                      : Colors.orange[900])),
                        ),
                        Text(msg,
                            style: TextStyle(
                                fontSize: 10,
                                color: isMaintenance
                                    ? (Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Colors.red[200]
                                        : Colors.red[700])
                                    : (Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Colors.orange[200]
                                        : Colors.orange[700]),
                                height: 1.3)),
                        if (!isMaintenance && startTime != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                                'Direncanakan: ${DateFormat('HH:mm, dd MMM').format(startTime)}',
                                style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                    color: Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Colors.orange[200]
                                        : Colors.orange[800])),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),

        // 2. Broadcast Stream
        StreamBuilder<List<Map<String, dynamic>>>(
          stream: _broadcastsBannerStream,
          builder: (context, snapshot) {
            if (!snapshot.hasData || snapshot.data!.isEmpty) {
              return const SizedBox();
            }

            // Filter: Ongoing broadcasts only, and not dismissed yet
            final activeBroadcasts = snapshot.data!.where((b) {
              final id = b['id'] as String;
              final String status =
                  (b['status']?.toString() ?? 'ongoing').toLowerCase();
              return status == 'ongoing' && !_dismissedBroadcasts.contains(id);
            }).toList();

            if (activeBroadcasts.isEmpty) return const SizedBox();

            final latest = activeBroadcasts.first;
            final id = latest['id'] as String;
            final type = latest['type'] ?? 'info';
            final title = latest['title'] ?? '📢 Kabar Baru!';
            final message = latest['message'] ?? '';

            // PRIORITY: Urgent/Alert/News/Reminder trigger PREMIUM POPUP
            if (type == 'urgent' ||
                type == 'alert' ||
                type == 'news' ||
                type == 'reminder') {
              if (!_shownPopupBroadcastIds.contains(id) &&
                  !_isBroadcastPopupOpen) {
                _shownPopupBroadcastIds.add(id);
                Future.delayed(const Duration(milliseconds: 800), () {
                  if (mounted &&
                      !_dismissedBroadcasts.contains(id) &&
                      !_isBroadcastPopupOpen) {
                    _showPremiumBroadcastPopup(latest);
                  }
                });
              }
              return const SizedBox(); // Hide banner if it's a popup type
            }

            // DEFAULT: Info shows as banner
            return Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Colors.blue.withOpacity(0.1)
                      : Colors.blue[50],
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? Colors.blue.withOpacity(0.3)
                          : Colors.blue[100]!),
                ),
                child: Row(
                  children: [
                    Icon(CupertinoIcons.info_circle_fill,
                        color: Colors.blue, size: 24),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: TextStyle(
                                  fontWeight: FontWeight.w900, fontSize: 14)),
                          const SizedBox(height: 2),
                          Text(message,
                              style: TextStyle(
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white.withOpacity(0.8)
                                      : Colors.black.withOpacity(0.6),
                                  fontSize: 11)),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => _saveDismissedBroadcast(id),
                      icon: Icon(CupertinoIcons.xmark,
                          size: 16, color: Theme.of(context).iconTheme.color),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  void _showPremiumBroadcastPopup(Map<String, dynamic> broadcast) {
    if (!mounted || _isBroadcastPopupOpen) return;
    _isBroadcastPopupOpen = true;
    final id = broadcast['id'] as String;
    final type = broadcast['type'] ?? 'info';
    IconData displayIcon = CupertinoIcons.bell_fill;
    Color displayColor = Colors.blue;

    if (type == 'urgent') {
      displayIcon = CupertinoIcons.exclamationmark_triangle_fill;
      displayColor = Colors.red;
    } else if (type == 'news') {
      displayIcon = CupertinoIcons.sparkles;
      displayColor = Colors.purple;
    } else if (type == 'reminder') {
      displayIcon = CupertinoIcons.alarm_fill;
      displayColor = Colors.teal;
    }

    final title = broadcast['title'] ?? 'Broadcast';
    final message = broadcast['message'] ?? '';
    final isUrgent = type == 'urgent' || type == 'alert';

    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: '',
      barrierColor: Colors.black.withOpacity(0.6),
      transitionDuration: const Duration(milliseconds: 500),
      pageBuilder: (ctx, anim1, anim2) => Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 32),
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.8,
          ),
          child: Container(
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xE61C1C1E) // 0.9 opacity
                  : const Color(0xE6FFFFFF), // 0.9 opacity
              borderRadius: BorderRadius.circular(32),
              border: Border.all(
                  color: Theme.of(context).dividerColor.withOpacity(0.1),
                  width: 1.5),
              boxShadow: [
                BoxShadow(
                    color: (isUrgent ? Colors.red : AppColors.primary)
                        .withOpacity(0.15),
                    blurRadius: 10,
                    offset: const Offset(0, 10)),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: displayColor.withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    displayIcon,
                    color: displayColor,
                    size: 36,
                  ),
                ),
                const SizedBox(height: 24),
                Text(type.toUpperCase().replaceAll('_', ' '),
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2,
                        color: displayColor,
                        decoration: TextDecoration.none)),
                const SizedBox(height: 12),
                Text(title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: Theme.of(context).textTheme.titleLarge?.color,
                        decoration: TextDecoration.none,
                        letterSpacing: -0.5)),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    child: Text(message,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 14,
                            color:
                                Theme.of(context).textTheme.bodyMedium?.color,
                            height: 1.6,
                            fontWeight: FontWeight.normal,
                            decoration: TextDecoration.none)),
                  ),
                ),
                const SizedBox(height: 32),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      _saveDismissedBroadcast(id);
                      Navigator.pop(ctx);
                    },
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      width: double.infinity,
                      height: 56,
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white
                            : Colors.black,
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                              color: Colors.black.withOpacity(0.2),
                              blurRadius: 10,
                              offset: const Offset(0, 4))
                        ],
                      ),
                      child: Center(
                        child: Text(ToneManager.t('understood_button'),
                            style: TextStyle(
                                color: Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? Colors.black
                                    : Colors.white,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1,
                                fontSize: 13)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      transitionBuilder: (ctx, anim1, anim2, child) => FadeTransition(
        opacity: anim1,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.9, end: 1.0).animate(
              CurvedAnimation(parent: anim1, curve: Curves.easeOutBack)),
          child: child,
        ),
      ),
    ).whenComplete(() => _isBroadcastPopupOpen = false);
  }

  Widget _buildQuickActionsRow(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1C1C22) : Colors.white;
    final textColor = isDark ? Colors.white70 : const Color(0xFF4B5563);
    final circleBgColor =
        isDark ? const Color(0xFF27272A) : const Color(0xFFF4F4F5);
    final iconColor = isDark ? Colors.white : const Color(0xFF18181B);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark
              ? Colors.white.withOpacity(0.06)
              : Colors.black.withOpacity(0.04),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.25 : 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          Expanded(
            child: _quickActionItem(
              context,
              icon: CupertinoIcons.arrow_up_right,
              label: ToneManager.t('quick_expense'),
              circleBgColor: circleBgColor,
              iconColor: iconColor,
              textColor: textColor,
              onTap: () {
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) =>
                      const AddTransactionScreen(initialType: 'expense'),
                );
              },
            ),
          ),
          Expanded(
            child: _quickActionItem(
              context,
              icon: CupertinoIcons.arrow_down_left,
              label: ToneManager.t('quick_income'),
              circleBgColor: circleBgColor,
              iconColor: iconColor,
              textColor: textColor,
              onTap: () {
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) =>
                      const AddTransactionScreen(initialType: 'income'),
                );
              },
            ),
          ),
          Expanded(
            child: _quickActionItem(
              context,
              icon: CupertinoIcons.arrow_right_arrow_left,
              label: ToneManager.t('quick_transfer'),
              circleBgColor: circleBgColor,
              iconColor: iconColor,
              textColor: textColor,
              onTap: () {
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) =>
                      const AddTransactionScreen(initialType: 'transfer'),
                );
              },
            ),
          ),
          Expanded(
            child: _quickActionItem(
              context,
              icon: CupertinoIcons.viewfinder,
              label: 'Scan',
              circleBgColor: circleBgColor,
              iconColor: iconColor,
              textColor: textColor,
              onTap: () => MainNav.of(context)?.startOCRScan(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _quickActionItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required Color circleBgColor,
    required Color iconColor,
    required Color textColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: circleBgColor,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              color: iconColor,
              size: 20,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: textColor,
              letterSpacing: -0.1,
            ),
          ),
        ],
      ),
    );
  }
}
