import 'dart:async';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'dart:convert';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:intl/intl.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/services.dart';
import '../services/firestore_service.dart';
import '../services/pdf_service.dart';
import '../models/wallet_model.dart';
import '../models/transaction_model.dart';
import '../widgets/shimmer_loading.dart';
import '../utils/app_theme.dart';
import '../utils/currency_formatter.dart';
import '../services/ai_service.dart';
import '../utils/ui_helper.dart';
import '../utils/tone_dictionary.dart';
import '../l10n/app_strings.dart';
import '../services/notif_listener_bridge.dart';
import '../services/debt_service.dart';
import '../widgets/empty_state_widget.dart';
import '../widgets/report/animated_heartbeat.dart';
import '../widgets/notched_section_card.dart';
import 'home_screen.dart';

class _SummaryChartItemData {
  final String label;
  final double value;
  final String formattedValue;
  final Color color;
  final double radius;

  _SummaryChartItemData({
    required this.label,
    required this.value,
    required this.formattedValue,
    required this.color,
    required this.radius,
  });
}

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  final FirestoreService _firestoreService = FirestoreService();
  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';
  DateTimeRange selectedDateRange = DateTimeRange(
    start: DateTime.now().subtract(const Duration(days: 30)),
    end: DateTime.now(),
  );

  late Stream<List<WalletModel>> _walletStream;
  StreamSubscription<double>? _monthlyExpenseSub;
  final StreamController<double> _monthlyExpenseBroadcast =
      StreamController<double>.broadcast();
  double _latestMonthlyExpense = 0.0;
  StreamSubscription<bool>? _globalNotifSub;
  final StreamController<bool> _globalNotifBroadcast =
      StreamController<bool>.broadcast();
  bool _isGlobalNotifEnabled = false;
  Stream<List<TransactionModel>>? _txnStream;
  String? _lastWalletKey;
  DateTimeRange? _lastDateRange;
  String? _lastPrevPeriodKey;

  String get _userAiApiKeyPref =>
      _uid.isNotEmpty ? 'user_ai_api_key_$_uid' : 'user_ai_api_key';
  String get _userAiPlatformPref =>
      _uid.isNotEmpty ? 'user_ai_api_platform_$_uid' : 'user_ai_api_platform';
  String get _userAllKeysPref =>
      _uid.isNotEmpty ? 'user_all_api_keys_v2_$_uid' : 'user_all_api_keys_v2';

  int _touchedPieIndex = -1;
  int _touchedTrendIndex = -1;
  int _summaryTouchedIndex = -1;
  bool _isCategoryMode = true;
  bool _showLineChart = false;
  bool _isCheckingAi = false;
  String? _aiApiKey;
  String? _aiApiPlatform; // 'gemini' or 'groq'
  List<String> _allApiKeys = []; // Stores combined "key|platform"
  List<String> _currentWalletIds = [];
  List<WalletModel> _allWallets = []; // Store current wallets for AIcontext

  bool _isNotifAccessGranted = false;
  bool _isNotifBannerDismissed = false;

  // Added for new features
  double _monthlyBudget = 0.0;
  double _prevIncome = 0.0;
  double _prevExpense = 0.0;
  bool _isLoadingPrev = false;
  String _activePreset = '30 Hari';
  List<TransactionModel>? _cachedTransactions;

  Future<void> _checkNotifStatus() async {
    final granted = await NotifListenerBridge.isAccessGranted();
    final prefs = await SharedPreferences.getInstance();
    final dismissed = prefs.getBool('notif_banner_dismissed') ?? false;
    final budget =
        (_uid.isNotEmpty ? prefs.getDouble('${_uid}_monthly_budget') : null) ??
            prefs.getDouble('monthly_budget') ??
            0.0;

    if (mounted) {
      setState(() {
        _isNotifAccessGranted = granted;
        _isNotifBannerDismissed = dismissed;
        _monthlyBudget = HomeScreen.monthlyBudgetNotifier.value ?? budget;
      });
    }
  }

  void _onMonthlyBudgetChanged() {
    final updated = HomeScreen.monthlyBudgetNotifier.value;
    if (mounted && updated != null && updated != _monthlyBudget) {
      setState(() => _monthlyBudget = updated);
    }
  }

  @override
  void initState() {
    super.initState();
    HomeScreen.monthlyBudgetNotifier.addListener(_onMonthlyBudgetChanged);
    final uid = _uid;
    _walletStream = uid.isNotEmpty
        ? _firestoreService.getWalletsStream(uid)
        : Stream.value([]);
    if (uid.isNotEmpty) {
      _monthlyExpenseSub =
          _firestoreService.getMonthlyExpenseStream(uid).listen((val) {
        _latestMonthlyExpense = val;
        if (!_monthlyExpenseBroadcast.isClosed) {
          _monthlyExpenseBroadcast.add(val);
        }
      });
    }
    _globalNotifSub = NotifListenerBridge.globalConfigStream.listen((enabled) {
      if (_isGlobalNotifEnabled != enabled) {
        _isGlobalNotifEnabled = enabled;
        if (!_globalNotifBroadcast.isClosed) {
          _globalNotifBroadcast.add(enabled);
        }
      }
    });
    _loadAIKey();
    _checkNotifStatus();
  }

  @override
  void dispose() {
    HomeScreen.monthlyBudgetNotifier.removeListener(_onMonthlyBudgetChanged);
    _monthlyExpenseSub?.cancel();
    _monthlyExpenseBroadcast.close();
    _globalNotifSub?.cancel();
    _globalNotifBroadcast.close();
    super.dispose();
  }

  Stream<List<TransactionModel>> _getTxnStream(List<String> walletIds) {
    // Sort IDs so wallet balance re-ordering never invalidates the cached stream
    final sortedIds = List<String>.from(walletIds)..sort();
    final walletKey = sortedIds.join(',');

    if (_txnStream != null &&
        walletKey == _lastWalletKey &&
        _lastDateRange == selectedDateRange) {
      return _txnStream!;
    }

    _lastWalletKey = walletKey;
    _lastDateRange = selectedDateRange;
    _txnStream = _firestoreService.getFilteredTransactionsStream(
      walletIds: sortedIds,
      startDate: selectedDateRange.start,
      endDate: selectedDateRange.end,
    );

    final prevKey =
        '$walletKey|${selectedDateRange.start.millisecondsSinceEpoch}|${selectedDateRange.end.millisecondsSinceEpoch}';
    if (_lastPrevPeriodKey != prevKey) {
      _lastPrevPeriodKey = prevKey;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _calculatePreviousPeriodData(sortedIds);
        }
      });
    }
    return _txnStream!;
  }

  Future<void> _calculatePreviousPeriodData([List<String>? walletIds]) async {
    final ids = walletIds ?? _currentWalletIds;
    if (ids.isEmpty || _isLoadingPrev) return;

    final duration = selectedDateRange.duration;
    final prevStart = selectedDateRange.start.subtract(duration);
    final prevEnd =
        selectedDateRange.start.subtract(const Duration(seconds: 1));

    _isLoadingPrev = true;

    try {
      final prevTxns = await _firestoreService.getFilteredTransactions(
        walletIds: ids,
        startDate: prevStart,
        endDate: prevEnd,
      );

      double inc = 0;
      double exp = 0;
      for (var t in prevTxns) {
        if (t.isIncome) {
          inc += t.amount;
        } else if (t.isExpense) {
          exp += t.amount;
        }
      }

      _isLoadingPrev = false;
      if (mounted && (inc != _prevIncome || exp != _prevExpense)) {
        setState(() {
          _prevIncome = inc;
          _prevExpense = exp;
        });
      }
    } catch (e) {
      _isLoadingPrev = false;
    }
  }

  void _applyPreset(String preset) {
    setState(() {
      _activePreset = preset;
      final now = DateTime.now();
      switch (preset) {
        case 'Hari Ini':
          selectedDateRange = DateTimeRange(
            start: DateTime(now.year, now.month, now.day),
            end: now,
          );
          break;
        case 'Minggu Ini':
          final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
          selectedDateRange = DateTimeRange(
            start:
                DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day),
            end: now,
          );
          break;
        case 'Bulan Ini':
          selectedDateRange = DateTimeRange(
            start: DateTime(now.year, now.month, 1),
            end: now,
          );
          break;
        case '30 Hari':
          selectedDateRange = DateTimeRange(
            start: now.subtract(const Duration(days: 30)),
            end: now,
          );
          break;
        case 'Tahun Ini':
          selectedDateRange = DateTimeRange(
            start: DateTime(now.year, 1, 1),
            end: now,
          );
          break;
      }
    });
  }

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  Future<void> _loadAIKey() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    // Read encrypted BYOK keys from platform Keystore / Keychain (CWE-312 fix)
    String? loadedKey;
    String? loadedPlatform;
    List<String> loadedAll = [];

    try {
      loadedKey = await _secureStorage.read(key: _userAiApiKeyPref);
      loadedPlatform = await _secureStorage.read(key: _userAiPlatformPref);
      final rawAll = await _secureStorage.read(key: _userAllKeysPref);
      if (rawAll != null && rawAll.isNotEmpty) {
        final decoded = jsonDecode(rawAll);
        if (decoded is List) {
          loadedAll = decoded.map((e) => e.toString()).toList();
        }
      }
    } catch (e) {
      debugPrint('SecureStorage read error: $e');
    }

    // One-time migration from legacy plaintext SharedPreferences -> SecureStorage
    bool migratedFromPlaintext = false;
    if (loadedKey == null) {
      final legacyScopedKey = prefs.getString(_userAiApiKeyPref);
      final legacyGlobalKey = prefs.getString('user_ai_api_key');
      final legacyGeminiKey = prefs.getString('gemini_api_key');

      if (legacyScopedKey != null && legacyScopedKey.isNotEmpty) {
        loadedKey = legacyScopedKey;
        loadedPlatform = prefs.getString(_userAiPlatformPref) ?? 'gemini';
        loadedAll = prefs.getStringList(_userAllKeysPref) ?? [];
        migratedFromPlaintext = true;
      } else if (legacyGlobalKey != null && legacyGlobalKey.isNotEmpty) {
        loadedKey = legacyGlobalKey;
        loadedPlatform = prefs.getString('user_ai_api_platform') ?? 'gemini';
        loadedAll = prefs.getStringList('user_all_api_keys_v2') ?? [];
        migratedFromPlaintext = true;
      } else if (legacyGeminiKey != null && legacyGeminiKey.isNotEmpty) {
        loadedKey = legacyGeminiKey;
        loadedPlatform = 'gemini';
        migratedFromPlaintext = true;
      }
    }

    if (migratedFromPlaintext) {
      try {
        if (loadedKey != null) {
          await _secureStorage.write(key: _userAiApiKeyPref, value: loadedKey);
        }
        await _secureStorage.write(
          key: _userAiPlatformPref,
          value: loadedPlatform ?? 'gemini',
        );
        if (loadedAll.isNotEmpty) {
          await _secureStorage.write(
            key: _userAllKeysPref,
            value: jsonEncode(loadedAll),
          );
        }
      } catch (e) {
        debugPrint('SecureStorage migration write error: $e');
      }
      // Wipe legacy plaintext keys from SharedPreferences
      await prefs.remove(_userAiApiKeyPref);
      await prefs.remove(_userAiPlatformPref);
      await prefs.remove(_userAllKeysPref);
      await prefs.remove('user_ai_api_key');
      await prefs.remove('user_ai_api_platform');
      await prefs.remove('user_all_api_keys_v2');
      await prefs.remove('gemini_api_key');
    }

    final resolvedPlatform = loadedPlatform ?? 'gemini';
    if (loadedKey != null && loadedKey.isNotEmpty) {
      final entry = '$loadedKey|$resolvedPlatform';
      if (!loadedAll.contains(entry)) {
        loadedAll.add(entry);
        try {
          await _secureStorage.write(
            key: _userAllKeysPref,
            value: jsonEncode(loadedAll),
          );
        } catch (_) {}
      }
    }

    if (!mounted) return;
    setState(() {
      _aiApiKey = loadedKey;
      _aiApiPlatform = resolvedPlatform;
      _allApiKeys = loadedAll;
    });
  }

  Future<void> _saveAIKey(String key, String platform) async {
    final trimmedKey = key.trim();
    try {
      await _secureStorage.write(key: _userAiApiKeyPref, value: trimmedKey);
      await _secureStorage.write(key: _userAiPlatformPref, value: platform);
    } catch (e) {
      debugPrint('SecureStorage save error: $e');
    }

    if (trimmedKey.isNotEmpty) {
      final entry = '$trimmedKey|$platform';
      if (!_allApiKeys.contains(entry)) {
        final updated = [entry, ..._allApiKeys];
        if (mounted) {
          setState(() {
            _allApiKeys = updated;
          });
        } else {
          _allApiKeys = updated;
        }
        try {
          await _secureStorage.write(
            key: _userAllKeysPref,
            value: jsonEncode(_allApiKeys),
          );
        } catch (_) {}
      }
    }

    if (mounted) {
      setState(() {
        _aiApiKey = trimmedKey;
        _aiApiPlatform = platform;
      });
    }
  }

  Future<void> _deleteStoredKey(String entryOrKey) async {
    final keyOnly = entryOrKey.split('|').first;
    _allApiKeys.removeWhere(
      (item) => item == entryOrKey || item.split('|').first == keyOnly,
    );
    try {
      await _secureStorage.write(
        key: _userAllKeysPref,
        value: jsonEncode(_allApiKeys),
      );
    } catch (_) {}

    if (_aiApiKey == keyOnly) {
      _aiApiKey = null;
      _aiApiPlatform = null;
      try {
        await _secureStorage.delete(key: _userAiApiKeyPref);
        await _secureStorage.delete(key: _userAiPlatformPref);
      } catch (_) {}
    }
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _removeAIKey() async {
    try {
      await _secureStorage.delete(key: _userAiApiKeyPref);
      await _secureStorage.delete(key: _userAiPlatformPref);
    } catch (_) {}
    if (mounted) {
      setState(() {
        _aiApiKey = null;
        _aiApiPlatform = null;
      });
    }
  }

  Widget _buildHeader(BuildContext context, bool isDark) {
    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                ToneManager.t('report_title'),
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
            _buildCircularIconButton(
              icon: CupertinoIcons.share,
              onPressed: _showExportDialog,
              isDark: isDark,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCircularIconButton({
    required IconData icon,
    required VoidCallback onPressed,
    required bool isDark,
  }) {
    final bg = isDark ? AppColors.surfaceDark : AppColors.surface;
    final iconColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: Border.all(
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildHeader(context, isDark),
            Expanded(
              child: StreamBuilder<List<WalletModel>>(
                stream: _walletStream,
                builder: (context, walletSnapshot) {
                  if (walletSnapshot.connectionState ==
                          ConnectionState.waiting &&
                      !walletSnapshot.hasData) {
                    return const Padding(
                        padding: EdgeInsets.fromLTRB(24, 24, 24, 0),
                        child: ShimmerTransactionList());
                  }

                  final wallets = walletSnapshot.data ?? [];
                  if (wallets.isEmpty) {
                    return _buildNoData(ToneManager.t('wallet_empty_title'),
                        ToneManager.t('wallet_empty_msg'));
                  }

                  final walletIds = wallets.map((w) => w.id).toList();
                  _allWallets = wallets;
                  final set1 = _currentWalletIds.toSet();
                  final set2 = walletIds.toSet();
                  if (set1.length != set2.length || !set1.containsAll(set2)) {
                    _currentWalletIds = walletIds;
                  }

                  return StreamBuilder<List<TransactionModel>>(
                    stream: _getTxnStream(walletIds),
                    builder: (context, txnSnapshot) {
                      final transactions = txnSnapshot.data;
                      if (transactions != null) {
                        _cachedTransactions = transactions;
                      }

                      final displayTransactions =
                          transactions ?? _cachedTransactions;
                      final isLoading = txnSnapshot.connectionState ==
                          ConnectionState.waiting;

                      if (isLoading &&
                          (displayTransactions == null ||
                              displayTransactions.isEmpty)) {
                        return const Padding(
                            padding: EdgeInsets.fromLTRB(24, 100, 24, 0),
                            child: ShimmerTransactionList());
                      }

                      final data = displayTransactions ?? [];
                      if (data.isEmpty) {
                        return ListView(
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 20),
                          children: [
                            _buildQuickPresets(),
                            const SizedBox(height: 16),
                            _buildDateFilter(),
                            const SizedBox(height: 40),
                            _buildNoData(ToneManager.t('home_empty_title'),
                                ToneManager.t('home_empty_msg')),
                          ],
                        );
                      }

                      double totalIncome = 0;
                      double totalExpense = 0;
                      Map<String, double> categoryTotals = {};

                      for (var txn in data) {
                        if (txn.isIncome) {
                          totalIncome += txn.amount;
                        } else if (txn.isExpense) {
                          totalExpense += txn.amount;
                          categoryTotals[txn.category] =
                              (categoryTotals[txn.category] ?? 0) + txn.amount;
                        }
                      }

                      // Sort category totals by amount descending (largest to smallest)
                      final sortedCategoryEntries = categoryTotals.entries
                          .toList()
                        ..sort((a, b) => b.value.compareTo(a.value));
                      final sortedCategoryTotals =
                          Map.fromEntries(sortedCategoryEntries);

                      return ListView(
                        cacheExtent: 500,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.only(
                            left: 20, right: 20, top: 12, bottom: 140),
                        children: [
                          _StaggeredReveal(
                              index: 0, child: _buildQuickPresets()),
                          const SizedBox(height: 14),
                          _StaggeredReveal(index: 1, child: _buildDateFilter()),
                          const SizedBox(height: 18),
                          RepaintBoundary(
                            child: _StaggeredReveal(
                              index: 2,
                              child: _buildSummaryCard(
                                  totalIncome - totalExpense,
                                  totalIncome,
                                  totalExpense),
                            ),
                          ),
                          const SizedBox(height: 14),
                          RepaintBoundary(
                            child: _StaggeredReveal(
                                index: 3, child: _buildAiAdvisorBanner()),
                          ),
                          const SizedBox(height: 20),
                          if (_monthlyBudget > 0) ...[
                            RepaintBoundary(
                              child: _StaggeredReveal(
                                  index: 4, child: _buildBudgetRings()),
                            ),
                            const SizedBox(height: 20),
                          ],
                          RepaintBoundary(
                            child: _StaggeredReveal(
                              index: 5,
                              child: NotchedSectionCard(
                                radius: 28,
                                padding:
                                    const EdgeInsets.fromLTRB(16, 20, 16, 20),
                                child: Column(
                                  children: [
                                    _buildInsightToggle(),
                                    const SizedBox(height: 20),
                                    if (_isCategoryMode)
                                      if (totalExpense > 0)
                                        _buildInteractivePieChart(
                                            sortedCategoryTotals, totalExpense)
                                      else
                                        EmptyStateWidget(
                                          title: 'report_no_expense_title'.tr,
                                          subtitle: 'report_no_expense_sub'.tr,
                                          icon: CupertinoIcons.chart_pie_fill,
                                          paddingVertical: 24,
                                        )
                                    else
                                      _buildWeeklyTrendChart(data),
                                    if (_isCategoryMode &&
                                        totalExpense > 0) ...[
                                      const SizedBox(height: 20),
                                      Divider(
                                        height: 1,
                                        thickness: 0.8,
                                        color: isDark
                                            ? AppColors.borderDark
                                            : AppColors.borderLight,
                                      ),
                                      const SizedBox(height: 20),
                                      _buildCategoryList(
                                          sortedCategoryTotals, totalExpense),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          RepaintBoundary(
                            child: _StaggeredReveal(
                                index: 6, child: _buildActivityHeatmap(data)),
                          ),
                          const SizedBox(height: 24),
                          if (totalExpense > 0) ...[
                            RepaintBoundary(
                              child: _StaggeredReveal(
                                  index: 7,
                                  child: _buildStackedCategoryTimeline(data)),
                            ),
                            const SizedBox(height: 24),
                          ],
                          RepaintBoundary(
                            child: _StaggeredReveal(
                                index: 8, child: _buildNotifSettingsCard()),
                          ),
                          const SizedBox(height: 20),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openAiAdvisor() async {
    if (_isCheckingAi) return;

    setState(() {
      _isCheckingAi = true;
    });

    // Check if AI is globally enabled
    final isEnabled = await AIService.isGlobalAiEnabled();

    if (!mounted) return;
    setState(() {
      _isCheckingAi = false;
    });

    if (isEnabled) {
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => _AIAdvisorSheet(
          apiKey: _aiApiKey,
          apiPlatform: _aiApiPlatform,
          allApiKeys: _allApiKeys,
          onSaveKey: _saveAIKey,
          onDeleteKey: _deleteStoredKey,
          onRemoveKey: _removeAIKey,
          selectedDateRange: selectedDateRange,
          uid: _uid,
          firestoreService: _firestoreService,
          walletIds: _currentWalletIds,
          wallets: _allWallets,
        ),
      );
    } else {
      UIHelper.showAiMaintenanceDialog(context);
    }
  }

  Widget _buildAiAdvisorBanner() {
    // Matches Home Hero Balance Card Rich Soft Lavender (#5E54C8, 5.87:1 AA with white)
    const bannerBg = Color(0xFF5E54C8);

    return _BouncingScaleButton(
      onTap: _openAiAdvisor,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: bannerBg,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: AppColors.pastelLime,
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: Icon(
                    CupertinoIcons.sparkles,
                    color: AppColors.textOnPastel,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          ToneManager.t('arch_ai_button'),
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.18),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'AI',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'report_ai_banner_sub'.tr,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withOpacity(0.88),
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (_isCheckingAi)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              else
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.16),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    CupertinoIcons.chevron_right,
                    size: 15,
                    color: Colors.white,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDateFilter() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final accent = isDark ? AppColors.pastelLavender : const Color(0xFF5E54C8);

    return InkWell(
      onTap: _selectDateRange,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: borderColor, width: 0.8),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: accent.withOpacity(isDark ? 0.14 : 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                CupertinoIcons.calendar,
                color: accent,
                size: 18,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'report_period_label'.tr,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${DateFormat('dd MMM').format(selectedDateRange.start)} - ${DateFormat('dd MMM yyyy').format(selectedDateRange.end)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                      letterSpacing: -0.3,
                      color: textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(CupertinoIcons.chevron_right, color: textSecondary, size: 15),
          ],
        ),
      ),
    );
  }

  Future<void> _selectDateRange() async {
    DateTime tempStart = selectedDateRange.start;
    DateTime? tempEnd = selectedDateRange.end;
    DateTime displayMonth = DateTime(tempStart.year, tempStart.month, 1);
    bool isTextInputMode = false;
    String? inputError;

    final startController = TextEditingController(
      text: DateFormat('dd/MM/yyyy').format(tempStart),
    );
    final endController = TextEditingController(
      text: DateFormat('dd/MM/yyyy').format(tempEnd),
    );

    final newRange = await showDialog<DateTimeRange>(
      context: context,
      barrierDismissible: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final isDarkDialog =
                Theme.of(context).brightness == Brightness.dark;
            final cardBg =
                isDarkDialog ? const Color(0xFF242429) : Colors.white;
            final textColor =
                isDarkDialog ? Colors.white : const Color(0xFF18181B);
            final hintColor =
                isDarkDialog ? Colors.white54 : const Color(0xFF71717A);

            const primaryAccent = Color(0xFF60A5FA); // Soft Pastel Blue
            final rangeBg =
                primaryAccent.withOpacity(isDarkDialog ? 0.25 : 0.18);
            final rangeText = isDarkDialog
                ? const Color(0xFF93C5FD)
                : const Color(0xFF1E40AF);

            final daysInMonth =
                DateTime(displayMonth.year, displayMonth.month + 1, 0).day;
            final firstWeekday =
                DateTime(displayMonth.year, displayMonth.month, 1).weekday % 7;

            final weekdays = ['Min', 'Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab'];
            final endVal = tempEnd;

            return Dialog(
              backgroundColor: Colors.transparent,
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: Container(
                width: 340,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color:
                          Colors.black.withOpacity(isDarkDialog ? 0.5 : 0.15),
                      blurRadius: 30,
                      offset: const Offset(0, 10),
                    ),
                  ],
                  border: Border.all(
                    color: isDarkDialog
                        ? Colors.white.withOpacity(0.08)
                        : Colors.black.withOpacity(0.05),
                    width: 1,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Dialog Header with Title & Pencil Toggle Button
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'report_pick_period'.tr,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: textColor,
                            letterSpacing: -0.3,
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            isTextInputMode
                                ? CupertinoIcons.calendar
                                : CupertinoIcons.pencil,
                            size: 20,
                            color: primaryAccent,
                          ),
                          tooltip: isTextInputMode
                              ? 'Mode Kalender'
                              : 'Ketik Manual',
                          onPressed: () {
                            setDialogState(() {
                              if (!isTextInputMode) {
                                // Switching to Text Input Mode
                                startController.text =
                                    DateFormat('dd/MM/yyyy').format(tempStart);
                                endController.text = DateFormat('dd/MM/yyyy')
                                    .format(tempEnd ?? tempStart);
                              } else {
                                // Switching back to Calendar Grid Mode
                                try {
                                  final pStart = DateFormat('dd/MM/yyyy')
                                      .parseStrict(startController.text.trim());
                                  final pEnd = DateFormat('dd/MM/yyyy')
                                      .parseStrict(endController.text.trim());
                                  if (pEnd.isBefore(pStart)) {
                                    tempStart = pEnd;
                                    tempEnd = pStart;
                                  } else {
                                    tempStart = pStart;
                                    tempEnd = pEnd;
                                  }
                                  displayMonth = DateTime(
                                      tempStart.year, tempStart.month, 1);
                                  inputError = null;
                                } catch (_) {
                                  inputError =
                                      'Format tgl salah (Gunakan: DD/MM/YYYY)';
                                }
                              }
                              if (inputError == null) {
                                isTextInputMode = !isTextInputMode;
                              }
                            });
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    if (isTextInputMode) ...[
                      // Manual Text Input Mode Body
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Ketik tanggal manual (Format: DD/MM/YYYY)',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: hintColor,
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
                                      'TANGGAL AWAL',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w900,
                                        color: primaryAccent,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    TextField(
                                      controller: startController,
                                      keyboardType: TextInputType.datetime,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: textColor,
                                      ),
                                      decoration: InputDecoration(
                                        hintText: '05/08/2026',
                                        hintStyle: TextStyle(
                                            color: hintColor.withOpacity(0.5)),
                                        isDense: true,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                                horizontal: 12, vertical: 10),
                                        filled: true,
                                        fillColor: isDarkDialog
                                            ? Colors.white.withOpacity(0.05)
                                            : Colors.black.withOpacity(0.03),
                                        border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          borderSide: BorderSide.none,
                                        ),
                                        focusedBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          borderSide: const BorderSide(
                                              color: primaryAccent, width: 1.5),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'TANGGAL AKHIR',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w900,
                                        color: primaryAccent,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    TextField(
                                      controller: endController,
                                      keyboardType: TextInputType.datetime,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: textColor,
                                      ),
                                      decoration: InputDecoration(
                                        hintText: '12/08/2026',
                                        hintStyle: TextStyle(
                                            color: hintColor.withOpacity(0.5)),
                                        isDense: true,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                                horizontal: 12, vertical: 10),
                                        filled: true,
                                        fillColor: isDarkDialog
                                            ? Colors.white.withOpacity(0.05)
                                            : Colors.black.withOpacity(0.03),
                                        border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          borderSide: BorderSide.none,
                                        ),
                                        focusedBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          borderSide: const BorderSide(
                                              color: primaryAccent, width: 1.5),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (inputError != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              inputError!,
                              style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.redAccent,
                                  fontWeight: FontWeight.w600),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 20),
                    ] else ...[
                      // Calendar Grid Mode Body
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton(
                            icon: const Icon(CupertinoIcons.chevron_left,
                                size: 18),
                            color: textColor,
                            onPressed: () {
                              setDialogState(() {
                                displayMonth = DateTime(displayMonth.year,
                                    displayMonth.month - 1, 1);
                              });
                            },
                          ),
                          Text(
                            DateFormat('MMMM yyyy').format(displayMonth),
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: textColor,
                              letterSpacing: -0.3,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(CupertinoIcons.chevron_right,
                                size: 18),
                            color: textColor,
                            onPressed: () {
                              setDialogState(() {
                                displayMonth = DateTime(displayMonth.year,
                                    displayMonth.month + 1, 1);
                              });
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // Weekday Labels Row
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: weekdays.map((w) {
                          return SizedBox(
                            width: 38,
                            child: Center(
                              child: Text(
                                w,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: hintColor,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 6),
                      // Calendar Day Grid
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: firstWeekday + daysInMonth,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 7,
                          mainAxisSpacing: 4,
                          crossAxisSpacing: 2,
                          childAspectRatio: 1.0,
                        ),
                        itemBuilder: (context, index) {
                          if (index < firstWeekday) {
                            return const SizedBox.shrink();
                          }
                          final dayNumber = index - firstWeekday + 1;
                          final cellDate = DateTime(
                              displayMonth.year, displayMonth.month, dayNumber);

                          final isStart = cellDate.year == tempStart.year &&
                              cellDate.month == tempStart.month &&
                              cellDate.day == tempStart.day;

                          final isEnd = endVal != null &&
                              cellDate.year == endVal.year &&
                              cellDate.month == endVal.month &&
                              cellDate.day == endVal.day;

                          final isInRange = endVal != null &&
                              cellDate.isAfter(tempStart) &&
                              cellDate.isBefore(endVal);

                          final isSelectedBoundary = isStart || isEnd;

                          Color? cellBg;
                          BorderRadius? cellRadius;

                          if (isSelectedBoundary) {
                            cellBg = primaryAccent;
                            cellRadius = BorderRadius.circular(20);
                          } else if (isInRange) {
                            cellBg = rangeBg;
                          }

                          return GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setDialogState(() {
                                if (tempEnd == null) {
                                  if (cellDate.isBefore(tempStart)) {
                                    tempStart = cellDate;
                                  } else {
                                    tempEnd = cellDate;
                                  }
                                } else {
                                  tempStart = cellDate;
                                  tempEnd = null;
                                }
                              });
                            },
                            child: Container(
                              decoration: BoxDecoration(
                                color: cellBg,
                                borderRadius: cellRadius,
                              ),
                              child: Center(
                                child: Text(
                                  '$dayNumber',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: isSelectedBoundary
                                        ? FontWeight.w900
                                        : (isInRange
                                            ? FontWeight.bold
                                            : FontWeight.w500),
                                    color: isSelectedBoundary
                                        ? Colors.white
                                        : (isInRange ? rangeText : textColor),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],

                    const SizedBox(height: 16),
                    // Action Buttons Footer
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            !isTextInputMode
                                ? (endVal != null
                                    ? '${DateFormat('dd MMM').format(tempStart)} - ${DateFormat('dd MMM yyyy').format(endVal)}'
                                    : DateFormat('dd MMM yyyy')
                                        .format(tempStart))
                                : '',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: textColor,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Row(
                          children: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(
                                'common_cancel'.tr,
                                style: TextStyle(
                                    color: hintColor,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                            const SizedBox(width: 6),
                            ElevatedButton(
                              onPressed: () {
                                if (isTextInputMode) {
                                  try {
                                    final pStart = DateFormat('dd/MM/yyyy')
                                        .parseStrict(
                                            startController.text.trim());
                                    final pEnd = DateFormat('dd/MM/yyyy')
                                        .parseStrict(endController.text.trim());
                                    DateTime finalS = pStart;
                                    DateTime finalE = pEnd;
                                    if (pEnd.isBefore(pStart)) {
                                      finalS = pEnd;
                                      finalE = pStart;
                                    }
                                    Navigator.pop(
                                      context,
                                      DateTimeRange(start: finalS, end: finalE),
                                    );
                                  } catch (_) {
                                    setDialogState(() {
                                      inputError =
                                          'Format tgl salah (Gunakan: DD/MM/YYYY)';
                                    });
                                  }
                                } else {
                                  final finalEnd = tempEnd ?? tempStart;
                                  Navigator.pop(
                                    context,
                                    DateTimeRange(
                                        start: tempStart, end: finalEnd),
                                  );
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: primaryAccent,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 18, vertical: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: Text(
                                'common_apply'.tr,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    startController.dispose();
    endController.dispose();

    if (newRange != null) {
      setState(() {
        selectedDateRange = newRange;
        _activePreset = 'Custom';
      });
      _calculatePreviousPeriodData();
    }
  }

  Widget _buildBudgetRings() {
    if (_monthlyBudget == 0) return const SizedBox.shrink();

    return StreamBuilder<double>(
      stream: _monthlyExpenseBroadcast.stream,
      initialData: _latestMonthlyExpense,
      builder: (context, snapshot) {
        final currentExpense = snapshot.data ?? 0.0;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final percent =
            (_monthlyBudget > 0 ? currentExpense / _monthlyBudget : 0.0)
                .clamp(0.0, 1.0);
        final isOverBudget = currentExpense > _monthlyBudget;

        // Crisp semantic colors matching Home Budget Tracker
        final Color ringColor = isOverBudget
            ? (isDark ? AppColors.expense : const Color(0xFFDC2626))
            : (percent > 0.75
                ? (isDark ? AppColors.warning : const Color(0xFFD97706))
                : (isDark ? AppColors.income : const Color(0xFF059669)));

        final cardBg = isDark ? AppColors.surfaceDark : AppColors.surface;
        final textColor =
            isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
        final hintColor =
            isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

        return NotchedSectionCard(
          radius: 24,
          backgroundColor: cardBg,
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 76,
                    height: 76,
                    child: CircularProgressIndicator(
                      value: percent,
                      strokeWidth: 9,
                      backgroundColor: isDark
                          ? Colors.white.withOpacity(0.08)
                          : Colors.black.withOpacity(0.06),
                      valueColor: AlwaysStoppedAnimation<Color>(ringColor),
                      strokeCap: StrokeCap.round,
                    ),
                  ),
                  Text(
                    '${(percent * 100).toStringAsFixed(0)}%',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                      color: textColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: ringColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'report_budget_title'.tr,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: hintColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${CurrencyFormatter.formatCurrency(currentExpense)} / ${CurrencyFormatter.formatCurrency(_monthlyBudget)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                          letterSpacing: -0.4,
                          color: textColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isOverBudget
                          ? 'report_budget_over'.tr
                          : 'debt_remaining'.trParams({
                              'amount': CurrencyFormatter.formatCurrency(
                                  _monthlyBudget - currentExpense),
                            }),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: isOverBudget ? ringColor : hintColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStackedCategoryTimeline(List<TransactionModel> transactions) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final expenseTransactions = transactions.where((t) => t.isExpense).toList();

    if (expenseTransactions.isEmpty) return const SizedBox.shrink();

    // Group by date
    Map<String, Map<String, double>> dailyData = {};
    List<String> categories = [];

    for (var t in expenseTransactions) {
      final dateKey =
          "${t.date.year}-${t.date.month.toString().padLeft(2, '0')}-${t.date.day.toString().padLeft(2, '0')}";
      if (!dailyData.containsKey(dateKey)) {
        dailyData[dateKey] = {};
      }
      dailyData[dateKey]![t.category] =
          (dailyData[dateKey]![t.category] ?? 0) + t.amount;

      if (!categories.contains(t.category)) {
        categories.add(t.category);
      }
    }

    // Sort dates
    final sortedDates = dailyData.keys.toList()..sort();
    final colors = _getChartColors(isDark);

    final double maxDailyExpense = dailyData.values.isEmpty
        ? 0.0
        : dailyData.values
            .map((e) => e.values.fold(0.0, (prev, curr) => prev + curr))
            .fold(0.0, (a, b) => a > b ? a : b);
    final double safeMaxY = math.max(100.0, maxDailyExpense * 1.28);

    final timelineChartData = BarChartData(
      alignment: BarChartAlignment.spaceAround,
      maxY: safeMaxY,
      barTouchData: BarTouchData(
        enabled: true,
        touchTooltipData: BarTouchTooltipData(
          tooltipBgColor: const Color(0xFFFFEE8C), // Pastel Yellow background
          tooltipRoundedRadius: 10,
          fitInsideVertically: true,
          fitInsideHorizontally: true,
          getTooltipItem: (group, groupIndex, rod, rodIndex) {
            final date = sortedDates[groupIndex];
            final total = rod.toY;
            return BarTooltipItem(
              '$date\n',
              const TextStyle(
                color: Color(0xFF18181B), // Crisp Dark Black text
                fontWeight: FontWeight.w900,
                fontSize: 12,
              ),
              children: [
                TextSpan(
                  text: CurrencyFormatter.formatCurrency(total),
                  style: const TextStyle(
                    color: Color(0xFF27272A),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            );
          },
        ),
      ),
      titlesData: FlTitlesData(
        show: true,
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            getTitlesWidget: (value, meta) {
              if (value.toInt() >= 0 && value.toInt() < sortedDates.length) {
                final dateStr = sortedDates[value.toInt()];
                final day = dateStr.split('-').last;
                bool showLabel = true;
                if (sortedDates.length > 7) {
                  showLabel =
                      value.toInt() % (sortedDates.length ~/ 4 + 1) == 0;
                }

                if (!showLabel) return const SizedBox.shrink();

                return Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: Text(
                    day,
                    style: TextStyle(
                      color: isDark ? Colors.white38 : Colors.black38,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                );
              }
              return const SizedBox.shrink();
            },
            reservedSize: 24,
          ),
        ),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            getTitlesWidget: (value, meta) {
              if (value == 0) return const SizedBox.shrink();
              return Text(
                CurrencyFormatter.formatCompact(value),
                style: TextStyle(
                  color: isDark ? Colors.white24 : Colors.black26,
                  fontSize: 9,
                ),
              );
            },
            reservedSize: 32,
          ),
        ),
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles:
            const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      ),
      gridData: FlGridData(
        show: true,
        drawVerticalLine: false,
        getDrawingHorizontalLine: (value) => FlLine(
          color: isDark
              ? Colors.white.withOpacity(0.06)
              : Colors.black.withOpacity(0.05),
          strokeWidth: 1,
          dashArray: [4, 4],
        ),
      ),
      borderData: FlBorderData(show: false),
      barGroups: sortedDates.asMap().entries.map((entry) {
        final index = entry.key;
        final dateKey = entry.value;
        final catAmounts = dailyData[dateKey]!;

        double currentY = 0;
        List<BarChartRodStackItem> stackItems = [];

        for (int i = 0; i < categories.length; i++) {
          final cat = categories[i];
          final amount = catAmounts[cat] ?? 0;
          if (amount > 0) {
            stackItems.add(BarChartRodStackItem(
              currentY,
              currentY + amount,
              colors[i % colors.length],
            ));
            currentY += amount;
          }
        }

        return BarChartGroupData(
          x: index,
          barRods: [
            BarChartRodData(
              toY: currentY,
              width: sortedDates.length > 8 ? 14 : 18,
              borderRadius: BorderRadius.circular(4),
              rodStackItems: stackItems,
            ),
          ],
        );
      }).toList(),
    );

    return NotchedSectionCard(
      radius: 28,
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'report_timeline_title'.tr,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: isDark ? Colors.white : Colors.black87,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'report_timeline_sub'.tr,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: isDark ? Colors.white54 : Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withOpacity(0.08)
                      : Colors.black.withOpacity(0.05),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  CupertinoIcons.layers_alt_fill,
                  size: 16,
                  color: isDark ? Colors.white70 : Colors.black87,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 220,
            child: sortedDates.length > 8
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    child: SizedBox(
                      width: math.max(
                        MediaQuery.of(context).size.width - 64,
                        sortedDates.length * 36.0,
                      ),
                      child: BarChart(timelineChartData),
                    ),
                  )
                : BarChart(timelineChartData),
          ),
          const SizedBox(height: 16),
          // Solid Full Pastel Legend Pills (No Outline & No Transparency)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: categories.asMap().entries.map((e) {
              final color = colors[e.key % colors.length];
              final isLight = color.computeLuminance() > 0.6;
              final textColor =
                  isLight ? const Color(0xFF18181B) : Colors.white;

              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: color, // Full solid pastel color, no transparency
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: color.withOpacity(0.25),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: textColor.withOpacity(0.75),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      e.value.trCategory,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: textColor,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildActivityHeatmap(List<TransactionModel> transactions) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final now = DateTime.now();
    // Anchor 28-day window to selectedDateRange.end (capped at today)
    final anchor =
        selectedDateRange.end.isBefore(now) ? selectedDateRange.end : now;
    final anchorDate = DateTime(anchor.year, anchor.month, anchor.day);

    Map<DateTime, int> dailyCounts = {};
    for (var tx in transactions) {
      final dateOnly = DateTime(tx.date.year, tx.date.month, tx.date.day);
      dailyCounts[dateOnly] = (dailyCounts[dateOnly] ?? 0) + 1;
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1C1E) : Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.3 : 0.04),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
        border: isDark
            ? Border.all(color: Colors.white.withOpacity(0.05), width: 1)
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'report_heatmap_title'.tr,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  color: isDark ? Colors.white30 : Colors.black38,
                  letterSpacing: 1.2,
                ),
              ),
              Text(
                '${'report_heatmap_days'.tr} (${DateFormat('dd/MM').format(anchorDate.subtract(const Duration(days: 27)))} - ${DateFormat('dd/MM').format(anchorDate)})',
                style:
                    TextStyle(fontSize: 10, color: Theme.of(context).hintColor),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: List.generate(28, (index) {
                final date = anchorDate.subtract(Duration(days: 27 - index));
                final count = dailyCounts[date] ?? 0;

                Color cellColor;
                if (count == 0) {
                  cellColor = isDark
                      ? Colors.white.withOpacity(0.05)
                      : Colors.black.withOpacity(0.03);
                } else if (count <= 2) {
                  cellColor = const Color(0xFF60A5FA).withOpacity(0.3);
                } else if (count <= 5) {
                  cellColor = const Color(0xFF60A5FA).withOpacity(0.6);
                } else {
                  cellColor = const Color(0xFF60A5FA);
                }

                return Container(
                  width: 8,
                  height: 20,
                  margin: const EdgeInsets.only(right: 4),
                  decoration: BoxDecoration(
                    color: cellColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickPresets() {
    final presets = [
      ('Hari Ini', 'report_preset_today'.tr),
      ('Minggu Ini', 'report_preset_week'.tr),
      ('Bulan Ini', 'report_preset_month'.tr),
      ('30 Hari', 'report_preset_30d'.tr),
      ('Tahun Ini', 'report_preset_year'.tr),
    ];
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeBg = isDark ? Colors.white : AppColors.textPrimary;
    final activeText = isDark ? AppColors.textOnPastel : Colors.white;
    final inactiveBg = isDark ? AppColors.surfaceDark : AppColors.surface;
    final inactiveText =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: presets.map((entry) {
          final presetKey = entry.$1;
          final presetLabel = entry.$2;
          final isSelected = _activePreset == presetKey;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(presetLabel),
              selected: isSelected,
              showCheckmark: false,
              onSelected: (bool selected) {
                if (selected) {
                  HapticFeedback.selectionClick();
                  _applyPreset(presetKey);
                }
              },
              labelStyle: TextStyle(
                color: isSelected ? activeText : inactiveText,
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
              ),
              selectedColor: activeBg,
              backgroundColor: inactiveBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(100),
              ),
              side: isSelected
                  ? BorderSide.none
                  : BorderSide(color: borderColor, width: 0.8),
              elevation: 0,
              pressElevation: 0,
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildNotifSettingsCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accentColor =
        isDark ? AppColors.pastelLavender : const Color(0xFF5E54C8);
    final surface = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return StreamBuilder<bool>(
      stream: _globalNotifBroadcast.stream,
      initialData: _isGlobalNotifEnabled,
      builder: (context, snapshot) {
        final globalEnabled = snapshot.data ?? false;

        if (!globalEnabled) return const SizedBox.shrink();

        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: borderColor, width: 0.8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: accentColor.withOpacity(isDark ? 0.14 : 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      CupertinoIcons.sparkles,
                      color: accentColor,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Auto-Magic Sync',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                                letterSpacing: -0.4,
                                color: textPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: accentColor
                                    .withOpacity(isDark ? 0.16 : 0.12),
                                borderRadius: BorderRadius.circular(100),
                              ),
                              child: Text(
                                'BETA',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 9,
                                  color: accentColor,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'report_sync_sub'.tr,
                          style: TextStyle(
                            fontSize: 12,
                            color: textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.surfaceVariantDark
                      : const Color(0xFFF4F4F5),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(
                      _isNotifAccessGranted
                          ? CupertinoIcons.check_mark_circled_solid
                          : CupertinoIcons.info_circle_fill,
                      color: _isNotifAccessGranted
                          ? (isDark
                              ? AppColors.income
                              : const Color(0xFF059669))
                          : (isDark
                              ? AppColors.warning
                              : const Color(0xFFD97706)),
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _isNotifAccessGranted
                            ? 'report_sync_active'.tr
                            : 'report_sync_inactive'.tr,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _isNotifAccessGranted
                              ? (isDark
                                  ? AppColors.income
                                  : const Color(0xFF059669))
                              : (isDark
                                  ? AppColors.warning
                                  : const Color(0xFFD97706)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  onPressed: () async {
                    await NotifListenerBridge.openSettings();
                    Future.delayed(
                        const Duration(seconds: 2), _checkNotifStatus);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor:
                        isDark ? AppColors.pastelLime : AppColors.textPrimary,
                    foregroundColor:
                        isDark ? AppColors.textOnPastel : Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    'report_sync_open_settings'.tr,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (_isNotifBannerDismissed && !_isNotifAccessGranted) ...[
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () async {
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.remove('notif_banner_dismissed');
                    _checkNotifStatus();
                    if (context.mounted) {
                      UIHelper.showSuccessSnackBar(context,
                          'Banner perizinan di-reset! Silakan kembali ke Home.');
                    }
                  },
                  child: Center(
                    child: Text(
                      'report_sync_reset_banner'.tr,
                      style: TextStyle(
                        fontSize: 12,
                        decoration: TextDecoration.underline,
                        color: textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildSummaryCard(double balance, double income, double expense) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.surfaceDark : AppColors.surface;
    final hintColor =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final textColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;

    final days = selectedDateRange.duration.inDays > 0
        ? selectedDateRange.duration.inDays
        : 1;
    final dailyAvg = expense / days;

    final double safeIncome = income > 0 ? income : 0;
    final double safeExpense = expense > 0 ? expense : 0;
    final double safeBalance = balance > 0 ? balance : 0;

    final incomeLabel = 'report_metric_income'.tr;
    final expenseLabel = 'report_metric_expense'.tr;
    final balanceLabel = 'report_metric_balance'.tr;
    final dailyAvgLabel = 'report_metric_daily_avg'.tr;

    // Define chart items with exact reference image pastel colors & organic staggered radii
    final List<_SummaryChartItemData> items = [
      if (safeIncome > 0)
        _SummaryChartItemData(
          label: incomeLabel,
          value: safeIncome,
          formattedValue: CurrencyFormatter.formatCurrency(income),
          color:
              const Color(0xFFFFD8A8), // Warm Peach Cream from reference image
          radius: 24,
        ),
      if (safeExpense > 0)
        _SummaryChartItemData(
          label: expenseLabel,
          value: safeExpense,
          formattedValue: CurrencyFormatter.formatCurrency(expense),
          color:
              const Color(0xFFFF8C94), // Soft Pink Coral from reference image
          radius: 18,
        ),
      if (safeBalance > 0)
        _SummaryChartItemData(
          label: balanceLabel,
          value: safeBalance,
          formattedValue: CurrencyFormatter.formatCurrency(balance),
          color: const Color(
              0xFF7B78FF), // Soft Indigo Violet from reference image
          radius: 22,
        ),
      if (dailyAvg > 0)
        _SummaryChartItemData(
          label: dailyAvgLabel,
          value: dailyAvg,
          formattedValue: CurrencyFormatter.formatCurrency(dailyAvg),
          color: const Color(0xFF4ECDC4), // Soft Mint Teal from reference image
          radius: 16,
        ),
    ];

    return StatefulBuilder(
      builder: (context, setSummaryState) {
        final bool isTouched =
            _summaryTouchedIndex >= 0 && _summaryTouchedIndex < items.length;
        final _SummaryChartItemData? activeItem =
            isTouched ? items[_summaryTouchedIndex] : null;

        final String centerLabel = activeItem?.label ?? balanceLabel;
        final String centerValue = activeItem?.formattedValue ??
            CurrencyFormatter.formatCurrency(balance);
        final Color centerColor = activeItem?.color ??
            const Color(0xFF6C5CE7); // Solid purple/indigo like reference image

        return NotchedSectionCard(
          radius: 28,
          backgroundColor: cardBg,
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'report_analytics_title'.tr,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: textColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        SizedBox(
                          height: 18,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 180),
                              child: activeItem != null
                                  ? Row(
                                      key: ValueKey(activeItem.label),
                                      children: [
                                        Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            color: activeItem.color,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            '${activeItem.label} (${activeItem.formattedValue})',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: isDark
                                                  ? activeItem.color
                                                  : const Color(0xFF4C1D95),
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    )
                                  : Text(
                                      'report_chart_hint'.tr,
                                      key: const ValueKey('default_subtitle'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w500,
                                        color: hintColor,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF2C2C2E)
                          : const Color(0xFFF4F4F5),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      CupertinoIcons.arrow_up_right,
                      size: 16,
                      color: isDark ? Colors.white70 : const Color(0xFF27272A),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Main Body Row (fixed height so holding/expanding slices never shifts card layout)
              SizedBox(
                height: 128,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Left: Organic Donut Chart with Solid Purple Badge in Center
                    SizedBox(
                      width: 126,
                      height: 126,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          PieChart(
                            PieChartData(
                              sectionsSpace: 5,
                              centerSpaceRadius: 35,
                              startDegreeOffset: -90,
                              pieTouchData: PieTouchData(
                                touchCallback:
                                    (FlTouchEvent event, pieTouchResponse) {
                                  if (!event.isInterestedForInteractions ||
                                      pieTouchResponse == null ||
                                      pieTouchResponse.touchedSection == null) {
                                    if (_summaryTouchedIndex != -1) {
                                      setSummaryState(
                                          () => _summaryTouchedIndex = -1);
                                    }
                                    return;
                                  }
                                  final newIndex = pieTouchResponse
                                      .touchedSection!.touchedSectionIndex;
                                  if (newIndex >= 0 &&
                                      newIndex < items.length &&
                                      newIndex != _summaryTouchedIndex) {
                                    HapticFeedback.selectionClick();
                                    setSummaryState(
                                        () => _summaryTouchedIndex = newIndex);
                                  }
                                },
                              ),
                              sections: items.isEmpty
                                  ? [
                                      PieChartSectionData(
                                        color: isDark
                                            ? Colors.white.withOpacity(0.08)
                                            : Colors.black.withOpacity(0.08),
                                        value: 1,
                                        title: '',
                                        radius: 14,
                                      )
                                    ]
                                  : items.asMap().entries.map((entry) {
                                      final idx = entry.key;
                                      final item = entry.value;
                                      final isSelected =
                                          idx == _summaryTouchedIndex;
                                      return PieChartSectionData(
                                        color: item.color,
                                        value: item.value,
                                        title: '',
                                        radius: isSelected
                                            ? item.radius + 5
                                            : item.radius,
                                      );
                                    }).toList(),
                            ),
                          ),
                          // Solid Central Circle (matching reference image)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: 66,
                            height: 66,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: centerColor,
                              boxShadow: [
                                BoxShadow(
                                  color: centerColor.withOpacity(0.35),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.all(4.0),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        centerValue,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w900,
                                          color: activeItem != null &&
                                                  activeItem.color
                                                          .computeLuminance() >
                                                      0.6
                                              ? Colors.black87
                                              : Colors.white,
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      centerLabel,
                                      style: TextStyle(
                                        fontSize: 8,
                                        fontWeight: FontWeight.w600,
                                        color: activeItem != null &&
                                                activeItem.color
                                                        .computeLuminance() >
                                                    0.6
                                            ? Colors.black54
                                            : Colors.white70,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Right: 2x2 Grid Legend matching reference image colors
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _buildMetricTile(
                                  color: const Color(0xFFFFD8A8), // Warm Peach
                                  label: incomeLabel,
                                  value:
                                      CurrencyFormatter.formatCurrency(income),
                                  isDark: isDark,
                                  isSelected: activeItem?.label == incomeLabel,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _buildMetricTile(
                                  color: const Color(0xFFFF8C94), // Soft Pink
                                  label: expenseLabel,
                                  value:
                                      CurrencyFormatter.formatCurrency(expense),
                                  isDark: isDark,
                                  isSelected: activeItem?.label == expenseLabel,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _buildMetricTile(
                                  color: const Color(
                                      0xFF7B78FF), // Soft Indigo Violet matching slice
                                  label: balanceLabel,
                                  value:
                                      CurrencyFormatter.formatCurrency(balance),
                                  isDark: isDark,
                                  isSelected: activeItem?.label == balanceLabel,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _buildMetricTile(
                                  color: const Color(0xFF4ECDC4), // Soft Teal
                                  label: dailyAvgLabel,
                                  value: CurrencyFormatter.formatCurrency(
                                      dailyAvg),
                                  isDark: isDark,
                                  isSelected:
                                      activeItem?.label == dailyAvgLabel,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (!_isLoadingPrev && (_prevIncome > 0 || _prevExpense > 0)) ...[
                const SizedBox(height: 16),
                Divider(
                  height: 1,
                  color: isDark
                      ? Colors.white.withOpacity(0.08)
                      : Colors.black.withOpacity(0.06),
                ),
                const SizedBox(height: 12),
                _buildComparisonRow(income, _prevIncome, incomeLabel,
                    isInverse: false),
                const SizedBox(height: 8),
                _buildComparisonRow(expense, _prevExpense, expenseLabel,
                    isInverse: true),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildMetricTile({
    required Color color,
    required String label,
    required String value,
    required bool isDark,
    bool isSelected = false,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      decoration: BoxDecoration(
        color: isSelected
            ? color.withOpacity(isDark ? 0.25 : 0.2)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        border: isSelected
            ? Border.all(color: color.withOpacity(0.5), width: 1)
            : Border.all(color: Colors.transparent, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight:
                          isSelected ? FontWeight.w800 : FontWeight.w600,
                      color: isSelected
                          ? (isDark ? Colors.white : Colors.black)
                          : (isDark ? Colors.white70 : const Color(0xFF52525B)),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: isDark ? Colors.white : const Color(0xFF18181B),
                letterSpacing: -0.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComparisonRow(double current, double previous, String label,
      {bool isInverse = false}) {
    if (previous == 0) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final difference = current - previous;
    final percentChange = ((difference / previous) * 100).abs();

    final isImprovement = isInverse ? difference < 0 : difference > 0;
    final trendColor = isImprovement
        ? (isDark ? Colors.greenAccent : const Color(0xFF16A34A))
        : (isDark ? Colors.orangeAccent : const Color(0xFFEA580C));

    return Row(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: isDark ? Colors.white60 : const Color(0xFF71717A),
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              'report_vs_prev'.tr,
              style: TextStyle(
                color: isDark ? Colors.white38 : const Color(0xFFA1A1AA),
                fontSize: 9,
              ),
            ),
          ],
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: trendColor.withOpacity(0.1),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: trendColor.withOpacity(0.2), width: 0.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                difference == 0
                    ? CupertinoIcons.minus
                    : (difference > 0
                        ? CupertinoIcons.arrow_up_right
                        : CupertinoIcons.arrow_down_right),
                size: 10,
                color: trendColor,
              ),
              const SizedBox(width: 4),
              Text(
                '${percentChange.toStringAsFixed(1)}%',
                style: TextStyle(
                  color: trendColor,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInsightToggle() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final trackBg = isDark ? AppColors.backgroundDark : const Color(0xFFF4F4F5);
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final activeBg = isDark ? Colors.white : AppColors.textPrimary;
    final activeFg = isDark ? AppColors.textOnPastel : Colors.white;
    final inactiveFg =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: borderColor, width: 0.8),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () {
                if (!_isCategoryMode) {
                  HapticFeedback.selectionClick();
                  setState(() => _isCategoryMode = true);
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: _isCategoryMode ? activeBg : Colors.transparent,
                  borderRadius: BorderRadius.circular(100),
                ),
                child: Center(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        CupertinoIcons.chart_pie_fill,
                        size: 14,
                        color: _isCategoryMode ? activeFg : inactiveFg,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'report_toggle_category'.tr,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: _isCategoryMode
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: _isCategoryMode ? activeFg : inactiveFg,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () {
                if (_isCategoryMode) {
                  HapticFeedback.selectionClick();
                  setState(() => _isCategoryMode = false);
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: !_isCategoryMode ? activeBg : Colors.transparent,
                  borderRadius: BorderRadius.circular(100),
                ),
                child: Center(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        CupertinoIcons.chart_bar_square_fill,
                        size: 14,
                        color: !_isCategoryMode ? activeFg : inactiveFg,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'report_toggle_weekly'.tr,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: !_isCategoryMode
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: !_isCategoryMode ? activeFg : inactiveFg,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Color> _getChartColors(bool isDark) {
    return isDark
        ? [
            const Color(0xFF60A5FA), // Soft Pastel Blue
            const Color(0xFF80EF80), // Soft Pastel Green
            const Color(0xFFC4B5FD), // Soft Pastel Lavender
            const Color(0xFFFFC067), // Soft Pastel Orange
            const Color(0xFFFF746C), // Soft Pastel Red / Coral
            const Color(0xFFFFEE8C), // Soft Pastel Yellow
            const Color(0xFF4ECDC4), // Soft Pastel Mint
            const Color(0xFFF472B6), // Soft Pastel Pink
            const Color(0xFF38BDF8), // Soft Pastel Sky
            const Color(0xFFFCA5A5), // Soft Pastel Rose
          ]
        : [
            const Color(0xFF3B82F6), // Soft Pastel Blue
            const Color(0xFF4ADE80), // Soft Pastel Green
            const Color(0xFFA78BFA), // Soft Pastel Purple
            const Color(0xFFFBBF24), // Soft Pastel Amber
            const Color(0xFFF87171), // Soft Pastel Red
            const Color(0xFFFACC15), // Soft Pastel Yellow
            const Color(0xFF2DD4BF), // Soft Pastel Teal
            const Color(0xFFF472B6), // Soft Pastel Pink
            const Color(0xFF60A5FA), // Soft Pastel Sky
            const Color(0xFFFB923C), // Soft Pastel Coral
          ];
  }

  Widget _buildInteractivePieChart(
      Map<String, double> categoryTotals, double total) {
    return StatefulBuilder(
      builder: (context, setChartState) {
        List<PieChartSectionData> sections = [];
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final colors = _getChartColors(isDark);
        final entries = categoryTotals.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        int i = 0;

        final isTouched =
            _touchedPieIndex >= 0 && _touchedPieIndex < entries.length;
        final touchedEntry = isTouched ? entries[_touchedPieIndex] : null;

        for (var entry in entries) {
          final isSelected = i == _touchedPieIndex;
          final color = colors[i % colors.length];

          sections.add(PieChartSectionData(
            color: color,
            value: entry.value,
            title: '', // Keep pie slices clean without overlapping text
            radius: isSelected ? 34.0 : 26.0,
          ));
          i++;
        }

        final activeColor = isTouched && touchedEntry != null
            ? colors[_touchedPieIndex % colors.length]
            : (isDark ? Colors.white70 : Colors.black54);

        final cardBg = Theme.of(context).cardColor;

        return SizedBox(
          height: 220,
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                PieChartData(
                  pieTouchData: PieTouchData(
                    touchCallback: (FlTouchEvent event, pieTouchResponse) {
                      setChartState(() {
                        if (!event.isInterestedForInteractions ||
                            pieTouchResponse == null ||
                            pieTouchResponse.touchedSection == null) {
                          _touchedPieIndex = -1;
                          return;
                        }
                        final newIndex = pieTouchResponse
                            .touchedSection!.touchedSectionIndex;
                        if (newIndex >= 0 &&
                            newIndex < entries.length &&
                            newIndex != _touchedPieIndex) {
                          HapticFeedback.selectionClick();
                          _touchedPieIndex = newIndex;
                        }
                      });
                    },
                  ),
                  sections: sections,
                  centerSpaceRadius: 52,
                  sectionsSpace: 4,
                  startDegreeOffset: -90,
                ),
              ),
              // Clean Unfilled Center Circle Badge with Separator Border
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 102,
                height: 102,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cardBg, // Keep center background clean & unfilled
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(isDark ? 0.2 : 0.06),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                  border: Border.all(
                    color: isTouched
                        ? activeColor.withOpacity(0.85)
                        : (isDark
                            ? Colors.white.withOpacity(0.15)
                            : Colors.black.withOpacity(0.12)),
                    width: 2.0,
                  ),
                ),
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isTouched
                            ? touchedEntry!.key.trCategory
                            : 'report_total_expense'.tr,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: isTouched
                              ? activeColor
                              : (isDark ? Colors.white70 : Colors.black54),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          CurrencyFormatter.formatCurrency(
                              isTouched ? touchedEntry!.value : total),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.4,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                        ),
                      ),
                      if (isTouched && touchedEntry != null) ...[
                        const SizedBox(height: 1),
                        Text(
                          '${((touchedEntry.value / total) * 100).toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: activeColor,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWeeklyTrendChart(List<TransactionModel> transactions) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final now = DateTime.now();

    // Generate 7 days (Mon-Sun)
    List<DateTime> days =
        List.generate(7, (index) => now.subtract(Duration(days: 6 - index)));
    Map<int, double> expenseByDayIndex = {};
    Map<int, String> dayLabels = {};

    double totalWeeklyExpense = 0;
    int maxExpenseIndex = 0;
    double maxExpense = 0;

    const shortDays = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];

    for (int i = 0; i < 7; i++) {
      final d = days[i];
      expenseByDayIndex[i] = 0;
      // Map DateTime weekday (1=Mon ... 7=Sun) to short name
      dayLabels[i] = shortDays[d.weekday - 1];
    }

    for (var txn in transactions) {
      if (txn.isExpense) {
        for (int i = 0; i < 7; i++) {
          final d = days[i];
          if (txn.date.year == d.year &&
              txn.date.month == d.month &&
              txn.date.day == d.day) {
            expenseByDayIndex[i] = (expenseByDayIndex[i] ?? 0) + txn.amount;
            totalWeeklyExpense += txn.amount;
          }
        }
      }
    }

    // Find index of highest expense day
    expenseByDayIndex.forEach((idx, val) {
      if (val > maxExpense) {
        maxExpense = val;
        maxExpenseIndex = idx;
      }
    });

    return StatefulBuilder(
      builder: (context, setTrendState) {
        int activeIndex = _touchedTrendIndex >= 0 && _touchedTrendIndex < 7
            ? _touchedTrendIndex
            : maxExpenseIndex;

        double maxY = maxExpense > 0 ? maxExpense * 1.3 : 100000;

        List<BarChartGroupData> groups = [];
        for (int i = 0; i < 7; i++) {
          final val = expenseByDayIndex[i] ?? 0;
          final isSelected = i == activeIndex;

          final rodColor = isSelected
              ? (isDark ? Colors.white : const Color(0xFF18181B))
              : (isDark
                  ? Colors.white.withOpacity(0.08)
                  : Colors.black.withOpacity(0.06));

          groups.add(
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: val == 0 ? maxY * 0.04 : val,
                  color: rodColor,
                  width: 28,
                  borderRadius: BorderRadius.circular(16),
                ),
              ],
            ),
          );
        }

        final activeValue = expenseByDayIndex[activeIndex] ?? 0;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Row inside card (matching Gambar 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'report_total_expense'.tr,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white54 : Colors.black54,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      CurrencyFormatter.formatCurrency(totalWeeklyExpense),
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.5,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                  ],
                ),
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _showLineChart = !_showLineChart);
                  },
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withOpacity(0.08)
                          : Colors.black.withOpacity(0.05),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _showLineChart
                          ? CupertinoIcons.graph_square_fill
                          : CupertinoIcons.arrow_up_right,
                      size: 16,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_showLineChart)
              _buildLineChart(expenseByDayIndex, dayLabels)
            else
              // Capsule Bar Chart Container with Floating Tooltip & Dots (Gambar 1 style)
              SizedBox(
                height: 210,
                child: Stack(
                  children: [
                    BarChart(
                      BarChartData(
                        maxY: maxY,
                        barGroups: groups,
                        gridData: FlGridData(
                          show: true,
                          drawVerticalLine: false,
                          horizontalInterval: maxY / 3,
                          getDrawingHorizontalLine: (val) => FlLine(
                            color: isDark
                                ? Colors.white.withOpacity(0.06)
                                : Colors.black.withOpacity(0.05),
                            strokeWidth: 1,
                            dashArray: [4, 4],
                          ),
                        ),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false)),
                          leftTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false)),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 28,
                              getTitlesWidget: (value, meta) {
                                final idx = value.toInt();
                                if (idx < 0 || idx >= 7) {
                                  return const SizedBox();
                                }
                                final dayName = dayLabels[idx] ?? '';
                                final isSelected = idx == activeIndex;
                                return Padding(
                                  padding: const EdgeInsets.only(top: 8.0),
                                  child: Text(
                                    dayName,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: isSelected
                                          ? FontWeight.w900
                                          : FontWeight.w600,
                                      color: isSelected
                                          ? (isDark
                                              ? Colors.white
                                              : Colors.black87)
                                          : (isDark
                                              ? Colors.white38
                                              : Colors.black38),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        barTouchData: BarTouchData(
                          enabled: true,
                          touchCallback: (event, response) {
                            setTrendState(() {
                              if (!event.isInterestedForInteractions ||
                                  response == null ||
                                  response.spot == null) {
                                return;
                              }
                              final idx = response.spot!.touchedBarGroupIndex;
                              if (idx >= 0 &&
                                  idx < 7 &&
                                  idx != _touchedTrendIndex) {
                                HapticFeedback.selectionClick();
                                _touchedTrendIndex = idx;
                              }
                            });
                          },
                          touchTooltipData: BarTouchTooltipData(
                            tooltipBgColor: const Color(
                                0xFFFFEE8C), // Pastel Yellow background
                            tooltipRoundedRadius: 10,
                            getTooltipItem: (group, groupIndex, rod, rodIndex) {
                              // Custom Floating Yellow Tooltip Bubble (Gambar 1 style)
                              return BarTooltipItem(
                                CurrencyFormatter.formatCurrency(activeValue),
                                const TextStyle(
                                  color: Color(
                                      0xFF18181B), // Crisp Dark Black text
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                ),
                              );
                            },
                            tooltipMargin: 6,
                            tooltipBorder: BorderSide.none,
                            tooltipPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            fitInsideHorizontally: true,
                            fitInsideVertically: true,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildLineChart(
      Map<int, double> expenseByDayIndex, Map<int, String> dayLabels) {
    List<FlSpot> expenseSpots = [];

    for (int i = 0; i < 7; i++) {
      expenseSpots.add(FlSpot(i.toDouble(), expenseByDayIndex[i] ?? 0));
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      height: 200,
      padding: const EdgeInsets.only(top: 10, right: 10, left: 10),
      child: LineChart(
        LineChartData(
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (value) => FlLine(
              color: isDark
                  ? Colors.white.withOpacity(0.05)
                  : Colors.black.withOpacity(0.03),
              strokeWidth: 1,
              dashArray: [4, 4],
            ),
          ),
          titlesData: FlTitlesData(
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (value, meta) {
                  final idx = value.toInt();
                  if (idx < 0 || idx >= 7) return const SizedBox.shrink();
                  final day = dayLabels[idx] ?? '';
                  return Padding(
                    padding: const EdgeInsets.only(top: 8.0),
                    child: Text(day,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white54 : Colors.black54)),
                  );
                },
              ),
            ),
          ),
          borderData: FlBorderData(show: false),
          lineBarsData: [
            LineChartBarData(
              spots: expenseSpots,
              isCurved: true,
              color: const Color(0xFF60A5FA),
              barWidth: 3.5,
              isStrokeCapRound: true,
              dotData: FlDotData(
                show: true,
                getDotPainter: (spot, percent, barData, index) =>
                    FlDotCirclePainter(
                  radius: 4,
                  color: isDark ? Colors.white : Colors.black87,
                  strokeWidth: 2,
                  strokeColor: const Color(0xFF60A5FA),
                ),
              ),
              belowBarData: BarAreaData(
                show: true,
                color: const Color(0xFF60A5FA).withOpacity(0.12),
              ),
            ),
          ],
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              tooltipBgColor: const Color(0xFFFFEE8C),
              tooltipRoundedRadius: 10,
              getTooltipItems: (touchedSpots) {
                return touchedSpots.map((spot) {
                  return LineTooltipItem(
                    CurrencyFormatter.formatCurrency(spot.y),
                    const TextStyle(
                        color: Color(0xFF18181B), fontWeight: FontWeight.w900),
                  );
                }).toList();
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryList(Map<String, double> categoryTotals, double total) {
    final categoryEntries = categoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = _getChartColors(isDark);
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    return Column(
      children: List.generate(categoryEntries.length, (i) {
        final e = categoryEntries[i];
        final percentage = (e.value / total);
        final color = colors[i % colors.length];

        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: isDark
                ? AppColors.surfaceVariantDark.withOpacity(0.45)
                : const Color(0xFFF4F4F5),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor, width: 0.8),
          ),
          child: Row(
            children: [
              Icon(
                TransactionCategory.getIconForCategory(e.key),
                color: color,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          e.key.trCategory,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: textPrimary,
                          ),
                        ),
                        Text(
                          '${(percentage * 100).toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: textSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(100),
                      child: LinearProgressIndicator(
                        value: percentage,
                        backgroundColor: isDark
                            ? AppColors.surfaceDark
                            : const Color(0xFFE4E4E7),
                        valueColor: AlwaysStoppedAnimation<Color>(color),
                        minHeight: 5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  CurrencyFormatter.formatCurrency(e.value),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildNoData(String title, String subtitle) {
    return EmptyStateWidget(
      title: title,
      subtitle: subtitle,
      icon: CupertinoIcons.chart_pie_fill,
      paddingVertical: 40,
    );
  }

  void _showExportDialog() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final wallets = await _firestoreService.getWalletsStream(_uid).first;
      final walletIds = wallets.map((w) => w.id).toList();
      final txns = await _firestoreService
          .getFilteredTransactionsStream(
              walletIds: walletIds,
              startDate: selectedDateRange.start,
              endDate: selectedDateRange.end)
          .first;

      if (!mounted) return;
      Navigator.of(context).pop(); // Tutup loading

      if (txns.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('report_export_empty'.tr)),
        );
        return;
      }

      final availableCategories = txns.map((t) => t.category).toSet().toList();
      availableCategories.sort();
      List<String> selectedCategories = List.from(availableCategories);

      if (!mounted) return;
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => StatefulBuilder(builder: (context, setSheetState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final accentColor =
              isDark ? AppColors.pastelLime : AppColors.textPrimary;

          return Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF141416) : Colors.white,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
              border: Border(
                top: BorderSide(
                  color: isDark ? AppColors.borderDark : AppColors.borderLight,
                ),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Handle Bar
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white24 : Colors.black12,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),

                // Header
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'report_export_pick_cat'.tr,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: isDark ? Colors.white : AppColors.textPrimary,
                        ),
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        child: Text(
                          selectedCategories.length ==
                                  availableCategories.length
                              ? 'report_export_clear'.tr
                              : 'report_export_select_all'.tr,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: accentColor,
                          ),
                        ),
                        onPressed: () {
                          HapticFeedback.mediumImpact();
                          setSheetState(() {
                            if (selectedCategories.length ==
                                availableCategories.length) {
                              selectedCategories.clear();
                            } else {
                              selectedCategories =
                                  List.from(availableCategories);
                            }
                          });
                        },
                      ),
                    ],
                  ),
                ),

                // Category List
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.55,
                  ),
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: CupertinoListSection.insetGrouped(
                      margin: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                      backgroundColor: Colors.transparent,
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.surfaceDark
                            : const Color(0xFFF4F4F6),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      children: availableCategories.map((cat) {
                        final isSelected = selectedCategories.contains(cat);
                        return CupertinoListTile.notched(
                          backgroundColor: isDark
                              ? AppColors.surfaceDark
                              : const Color(0xFFF4F4F6),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setSheetState(() {
                              if (isSelected) {
                                selectedCategories.remove(cat);
                              } else {
                                selectedCategories.add(cat);
                              }
                            });
                          },
                          leading: Icon(
                            TransactionCategory.getIconForCategory(cat),
                            size: 20,
                            color: isSelected
                                ? accentColor
                                : (isDark ? Colors.white54 : Colors.black45),
                          ),
                          title: Text(
                            cat.trCategory,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color:
                                  isDark ? Colors.white : AppColors.textPrimary,
                            ),
                          ),
                          trailing: isSelected
                              ? Icon(
                                  CupertinoIcons.checkmark_alt,
                                  color: accentColor,
                                  size: 20,
                                )
                              : null,
                        );
                      }).toList(),
                    ),
                  ),
                ),

                // Export Buttons
                Padding(
                  padding: EdgeInsets.fromLTRB(
                      20, 4, 20, MediaQuery.of(context).padding.bottom + 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildExportButton(
                          label: 'PDF',
                          icon: CupertinoIcons.doc_text_fill,
                          iconColor: const Color(0xFFFF746C), // Pastel Red
                          iconBgColor:
                              const Color(0xFFFF746C).withOpacity(0.18),
                          isDark: isDark,
                          onPressed: selectedCategories.isEmpty
                              ? null
                              : () {
                                  HapticFeedback.mediumImpact();
                                  _processExport(
                                      ctx, txns, selectedCategories, true);
                                },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildExportButton(
                          label: 'CSV',
                          icon: CupertinoIcons.table,
                          iconColor: const Color(0xFF4ADE80), // Pastel Green
                          iconBgColor:
                              const Color(0xFF4ADE80).withOpacity(0.18),
                          isDark: isDark,
                          onPressed: selectedCategories.isEmpty
                              ? null
                              : () {
                                  HapticFeedback.mediumImpact();
                                  _processExport(
                                      ctx, txns, selectedCategories, false);
                                },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('report_export_error'.trParams({'error': '$e'})),
        ),
      );
    }
  }

  Widget _buildExportButton({
    required String label,
    required IconData icon,
    required Color iconColor,
    required Color iconBgColor,
    required bool isDark,
    VoidCallback? onPressed,
  }) {
    final isEnabled = onPressed != null;
    final cardBg = isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7);
    final borderCol = isDark
        ? Colors.white.withOpacity(0.08)
        : Colors.black.withOpacity(0.06);

    return CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 48,
        decoration: BoxDecoration(
          color: isEnabled
              ? cardBg
              : (isDark
                  ? Colors.white.withOpacity(0.04)
                  : Colors.black.withOpacity(0.03)),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isEnabled ? borderCol : Colors.transparent,
            width: 1,
          ),
          boxShadow: [
            if (isEnabled)
              BoxShadow(
                color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: isEnabled ? iconBgColor : iconBgColor.withOpacity(0.05),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                icon,
                color: isEnabled
                    ? iconColor
                    : (isDark ? Colors.white30 : Colors.black26),
                size: 15,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(
                color: isEnabled
                    ? (isDark ? Colors.white : AppColors.textPrimary)
                    : (isDark ? Colors.white38 : AppColors.textHint),
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _processExport(BuildContext ctx, List<TransactionModel> allTxns,
      List<String> selectedCategories, bool isPdf) {
    Navigator.pop(ctx);

    final filteredTxns =
        allTxns.where((t) => selectedCategories.contains(t.category)).toList();

    double totalIncome = 0;
    double totalExpense = 0;
    for (var txn in filteredTxns) {
      if (txn.isIncome) {
        totalIncome += txn.amount;
      } else if (txn.isExpense) {
        totalExpense += txn.amount;
      }
    }

    if (isPdf) {
      PdfService.generateAndPrintReport(
        transactions: filteredTxns,
        startDate: selectedDateRange.start,
        endDate: selectedDateRange.end,
        selectedCategories: selectedCategories,
        totalIncome: totalIncome,
        totalExpense: totalExpense,
      );
    } else {
      PdfService.generateAndExportCSV(
        transactions: filteredTxns,
        startDate: selectedDateRange.start,
        endDate: selectedDateRange.end,
      );
    }
  }
}

class _AIAdvisorSheet extends StatefulWidget {
  final String? apiKey;
  final String? apiPlatform;
  final List<String> allApiKeys;
  final Function(String, String) onSaveKey;
  final Function(String) onDeleteKey;
  final VoidCallback onRemoveKey;
  final DateTimeRange selectedDateRange;
  final String uid;
  final FirestoreService firestoreService;
  final List<String> walletIds;
  final List<WalletModel> wallets;

  const _AIAdvisorSheet({
    this.apiKey,
    this.apiPlatform,
    required this.allApiKeys,
    required this.onSaveKey,
    required this.onDeleteKey,
    required this.onRemoveKey,
    required this.selectedDateRange,
    required this.uid,
    required this.firestoreService,
    required this.walletIds,
    required this.wallets,
  });

  @override
  State<_AIAdvisorSheet> createState() => _AIAdvisorSheetState();
}

class _AIAdvisorSheetState extends State<_AIAdvisorSheet> {
  final TextEditingController _queryController = TextEditingController();
  final AIService _aiService = AIService();
  bool _isLoading = false;
  String? _localApiKey;
  String? _localApiPlatform;
  String? _currentSessionId;
  List<String> _localAllApiKeys = [];
  List<Map<String, dynamic>> _messages = [];
  List<Map<String, dynamic>> _allSessions = []; // List of session metadata
  final ScrollController _scrollController = ScrollController();
  final _uuid = const Uuid();
  final Map<String, String?> _apiStatus =
      {}; // key -> status ('ok', 'limit', 'error')
  int _aiCount = 0;
  int _aiLimit = 10;
  String? _nextReset;
  late final Stream<List<TransactionModel>> _healthScoreTxnStream;

  @override
  void initState() {
    super.initState();
    _healthScoreTxnStream =
        widget.firestoreService.getFilteredTransactionsStream(
      walletIds: widget.walletIds,
      startDate: widget.selectedDateRange.start,
      endDate: widget.selectedDateRange.end,
    );
    _localApiKey = widget.apiKey;
    _localApiPlatform = widget.apiPlatform;
    _localAllApiKeys = List.from(widget.allApiKeys);
    _loadSessionsList();

    // Pre-fetch integrated keys from Firestore
    AIService.getIntegratedApiKeysAsync().then((_) {
      AIService.getGroqApiKeysAsync().then((_) {
        if (mounted) setState(() {});
      });
    });
    _refreshQuota();
  }

  Widget _buildPlatformToggle({
    required String label,
    required bool isSelected,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeBg = isDark ? Colors.white : AppColors.textPrimary;
    final activeFg = isDark ? AppColors.textOnPastel : Colors.white;
    final inactiveBg = isDark ? AppColors.surfaceDark : const Color(0xFFF4F4F5);
    final inactiveFg =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: isSelected ? activeBg : inactiveBg,
          borderRadius: BorderRadius.circular(14),
          border:
              isSelected ? null : Border.all(color: borderColor, width: 0.8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: isSelected ? activeFg : inactiveFg,
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
                color: isSelected ? activeFg : inactiveFg,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _refreshQuota() async {
    final status = await AIService.getUserQuotaStatus();
    if (mounted) {
      setState(() {
        _aiCount = status['count'] ?? 0;
        _aiLimit = status['limit'] ?? 10;
        _nextReset = status['nextReset'];
      });
    }
  }

  @override
  void dispose() {
    _queryController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  String get _sessionsListPref => widget.uid.isNotEmpty
      ? 'ai_chat_sessions_${widget.uid}'
      : 'ai_chat_sessions';

  String _sessionHistoryPref(String sid) => widget.uid.isNotEmpty
      ? 'ai_chat_history_${widget.uid}_$sid'
      : 'ai_chat_history_$sid';

  @override
  void didUpdateWidget(_AIAdvisorSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.apiKey != oldWidget.apiKey) {
      setState(() {
        _localApiKey = widget.apiKey;
        _localApiPlatform = widget.apiPlatform;
      });
    }
    if (widget.allApiKeys != oldWidget.allApiKeys) {
      setState(() => _localAllApiKeys = List.from(widget.allApiKeys));
    }
  }

  Future<void> _loadSessionsList() async {
    final prefs = await SharedPreferences.getInstance();
    String? data = prefs.getString(_sessionsListPref);
    // Fallback migration from legacy unnamespaced key
    if (data == null && prefs.containsKey('ai_chat_sessions')) {
      data = prefs.getString('ai_chat_sessions');
      if (data != null) {
        await prefs.setString(_sessionsListPref, data);
      }
    }
    if (data != null && mounted) {
      setState(() {
        _allSessions = List<Map<String, dynamic>>.from(jsonDecode(data!));
      });
    }
  }

  Future<void> _saveSessionsList() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionsListPref, jsonEncode(_allSessions));
  }

  Future<void> _loadSession(String sessionId) async {
    final prefs = await SharedPreferences.getInstance();
    String? data = prefs.getString(_sessionHistoryPref(sessionId));
    if (data == null && prefs.containsKey('ai_chat_history_$sessionId')) {
      data = prefs.getString('ai_chat_history_$sessionId');
      if (data != null) {
        await prefs.setString(_sessionHistoryPref(sessionId), data);
      }
    }
    if (data != null && mounted) {
      setState(() {
        _currentSessionId = sessionId;
        _messages = List<Map<String, dynamic>>.from(jsonDecode(data!));
      });
      _scrollToBottom();
    }
  }

  Future<void> _saveCurrentSession() async {
    if (_currentSessionId == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _sessionHistoryPref(_currentSessionId!), jsonEncode(_messages));

    final sessionIndex =
        _allSessions.indexWhere((s) => s['id'] == _currentSessionId);
    final firstUserMsg = _messages.firstWhere((m) => !m['isAI'],
        orElse: () => {'text': 'Chat Baru'})['text'];
    final sessionMeta = {
      'id': _currentSessionId,
      'title': firstUserMsg.toString().length > 30
          ? '${firstUserMsg.toString().substring(0, 30)}...'
          : firstUserMsg,
      'lastUpdate': DateTime.now().toIso8601String(),
    };

    if (mounted) {
      setState(() {
        if (sessionIndex >= 0) {
          _allSessions[sessionIndex] = sessionMeta;
        } else {
          _allSessions.insert(0, sessionMeta);
        }
      });
    }
    _saveSessionsList();
  }

  void _createNewChat() {
    setState(() {
      _currentSessionId = _uuid.v4();
      _messages = [];
    });
  }

  Future<void> _deleteSession(String sessionId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionHistoryPref(sessionId));
    await prefs.remove('ai_chat_history_$sessionId');
    if (mounted) {
      setState(() {
        _allSessions.removeWhere((s) => s['id'] == sessionId);
        if (_currentSessionId == sessionId) {
          _currentSessionId = null;
          _messages = [];
        }
      });
    }
    _saveSessionsList();
  }

  void _showManageAPIDialog() {
    final controller = TextEditingController();
    bool isCheckingKey = false;
    bool obscureInput = true;
    String selectedPlatform = 'gemini';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(builder: (sheetCtx, setDialogState) {
          final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
          final isEn = ToneManager.isEnglish;
          final sheetBg = isDark ? const Color(0xFF121214) : Colors.white;
          final cardBg =
              isDark ? AppColors.surfaceDark : const Color(0xFFF4F4F5);
          final borderColor =
              isDark ? AppColors.borderDark : AppColors.borderLight;
          final textPrimary =
              isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
          final textSecondary =
              isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
          final mintAccent =
              isDark ? AppColors.pastelMint : const Color(0xFF059669);
          final bottomInset = MediaQuery.of(sheetCtx).viewInsets.bottom;

          String maskKey(String raw) {
            if (raw.length <= 12) {
              return '${raw.substring(0, math.min(4, raw.length))}••••';
            }
            return '${raw.substring(0, 8)}••••${raw.substring(raw.length - 4)}';
          }

          return Container(
            height: MediaQuery.of(sheetCtx).size.height * 0.84,
            padding: EdgeInsets.only(bottom: bottomInset),
            decoration: BoxDecoration(
              color: sheetBg,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: SafeArea(
              top: false,
              bottom: true,
              child: Column(
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(top: 12, bottom: 10),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF3F3F46)
                          : const Color(0xFFD4D4D8),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 16, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                ToneManager.t('dialog_api_title'),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 18,
                                  letterSpacing: -0.4,
                                  color: textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isEn
                                    ? 'Manage built-in AI or your personal BYOK keys'
                                    : 'Kelola kunci AI bawaan atau BYOK pribadi Anda',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(sheetCtx),
                          icon: Icon(CupertinoIcons.xmark,
                              size: 18, color: textSecondary),
                          style: IconButton.styleFrom(
                            backgroundColor: cardBg,
                            minimumSize: const Size(34, 34),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, thickness: 0.8, color: borderColor),
                  Expanded(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // BYOK Security Trust Banner
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color:
                                  mintAccent.withOpacity(isDark ? 0.10 : 0.08),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: mintAccent.withOpacity(0.25),
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 1),
                                  child: Icon(
                                    CupertinoIcons.lock_shield_fill,
                                    color: mintAccent,
                                    size: 18,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        isEn
                                            ? 'Encrypted BYOK (Bring Your Own Key)'
                                            : 'BYOK (Bring Your Own Key) Terenkripsi',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: mintAccent,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        isEn
                                            ? 'Your API Key is stored secretly & encrypted in your device\'s local Keystore / Keychain and is never sent to MyDuitGweh servers.'
                                            : 'API Key Anda disimpan secara rahasia & terenkripsi di penyimpanan lokal perangkat (Keystore / Keychain) dan tidak pernah dikirim ke server MyDuitGweh.',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          height: 1.4,
                                          color: textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),

                          // Platform Selector
                          Text(
                            isEn ? 'AI PROVIDER' : 'PENYEDIA AI',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                              color: textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: _buildPlatformToggle(
                                  label: 'Google Gemini',
                                  isSelected: selectedPlatform == 'gemini',
                                  icon: CupertinoIcons.sparkles,
                                  onTap: () => setDialogState(
                                      () => selectedPlatform = 'gemini'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _buildPlatformToggle(
                                  label: 'Groq Cloud',
                                  isSelected: selectedPlatform == 'groq',
                                  icon: CupertinoIcons.bolt_fill,
                                  onTap: () => setDialogState(
                                      () => selectedPlatform = 'groq'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),

                          // Add API Key Input
                          Text(
                            isEn ? 'ADD NEW API KEY' : 'TAMBAH API KEY BARU',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                              color: textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: controller,
                            obscureText: obscureInput,
                            style:
                                TextStyle(fontSize: 13.5, color: textPrimary),
                            decoration: InputDecoration(
                              hintText: selectedPlatform == 'gemini'
                                  ? 'AIzaSy...'
                                  : 'gsk_...',
                              hintStyle: TextStyle(
                                color: textSecondary.withOpacity(0.5),
                              ),
                              filled: true,
                              fillColor: cardBg,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 14),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide:
                                    BorderSide(color: borderColor, width: 0.8),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(
                                  color: isDark
                                      ? AppColors.pastelLime
                                      : AppColors.textPrimary,
                                  width: 1.4,
                                ),
                              ),
                              prefixIcon: Icon(CupertinoIcons.lock_fill,
                                  size: 16, color: textSecondary),
                              suffixIcon: IconButton(
                                onPressed: () => setDialogState(
                                    () => obscureInput = !obscureInput),
                                icon: Icon(
                                  obscureInput
                                      ? CupertinoIcons.eye
                                      : CupertinoIcons.eye_slash,
                                  size: 17,
                                  color: textSecondary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              SizedBox(
                                height: 46,
                                child: OutlinedButton.icon(
                                  onPressed: () async {
                                    final clipboardData =
                                        await Clipboard.getData(
                                            Clipboard.kTextPlain);
                                    if (clipboardData != null &&
                                        clipboardData.text != null) {
                                      controller.text =
                                          clipboardData.text!.trim();
                                    }
                                  },
                                  icon: Icon(CupertinoIcons.doc_on_clipboard,
                                      size: 15, color: textPrimary),
                                  label: Text(
                                    isEn ? 'Paste' : 'Tempel',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: textPrimary,
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16),
                                    side: BorderSide(
                                        color: borderColor, width: 1),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: SizedBox(
                                  height: 46,
                                  child: ElevatedButton(
                                    onPressed: isCheckingKey
                                        ? null
                                        : () async {
                                            final textKey =
                                                controller.text.trim();
                                            if (textKey.isEmpty) {
                                              UIHelper.showErrorSnackBar(
                                                sheetCtx,
                                                'Masukkan API Key terlebih dahulu',
                                              );
                                              return;
                                            }
                                            setDialogState(
                                                () => isCheckingKey = true);

                                            final isValid = await _aiService
                                                .checkPlatformQuota(
                                                    textKey, selectedPlatform);

                                            if (!sheetCtx.mounted) return;

                                            if (isValid) {
                                              await widget.onSaveKey(
                                                  textKey, selectedPlatform);
                                              setDialogState(() {
                                                _localApiKey = textKey;
                                                _localApiPlatform =
                                                    selectedPlatform;
                                                final newEntry =
                                                    '$textKey|$selectedPlatform';
                                                if (!_localAllApiKeys
                                                    .contains(newEntry)) {
                                                  _localAllApiKeys.insert(
                                                      0, newEntry);
                                                }
                                                _apiStatus[textKey] = 'ok';
                                                controller.clear();
                                                isCheckingKey = false;
                                              });
                                              setState(() {
                                                _localApiKey = _localApiKey;
                                              });
                                              if (sheetCtx.mounted) {
                                                UIHelper.showSuccessSnackBar(
                                                  sheetCtx,
                                                  ToneManager.t(
                                                      'snack_api_saved'),
                                                );
                                              }
                                            } else {
                                              setDialogState(
                                                  () => isCheckingKey = false);
                                              if (sheetCtx.mounted) {
                                                UIHelper.showErrorSnackBar(
                                                  sheetCtx,
                                                  'API Key $selectedPlatform tidak valid atau mencapai batas kuota.',
                                                );
                                              }
                                            }
                                          },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: isDark
                                          ? AppColors.pastelLime
                                          : AppColors.textPrimary,
                                      foregroundColor: isDark
                                          ? AppColors.textOnPastel
                                          : Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 16),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    child: isCheckingKey
                                        ? SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.2,
                                              color: isDark
                                                  ? AppColors.textOnPastel
                                                  : Colors.white,
                                            ),
                                          )
                                        : Text(
                                            isEn
                                                ? 'Verify & Save'
                                                : 'Verifikasi & Simpan',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13.5,
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 22),

                          // Shared / Integrated Keys
                          Text(
                            isEn ? 'BUILT-IN APP MODE' : 'MODE BAWAAN APLIKASI',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                              color: textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Builder(builder: (_) {
                            final keysCount =
                                _aiService.getIntegratedKeys().length;
                            final isActive =
                                _localApiKey == null || _localApiKey!.isEmpty;
                            return Material(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(14),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  widget.onRemoveKey();
                                  setDialogState(() {
                                    _localApiKey = "";
                                    _localApiPlatform = null;
                                  });
                                  setState(() {
                                    _localApiKey = "";
                                    _localApiPlatform = null;
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 13),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: isActive
                                          ? (isDark
                                              ? AppColors.pastelLime
                                              : AppColors.textPrimary)
                                          : borderColor,
                                      width: isActive ? 1.2 : 0.8,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        isActive
                                            ? CupertinoIcons
                                                .checkmark_circle_fill
                                            : CupertinoIcons.circle,
                                        size: 18,
                                        color: isActive
                                            ? (isDark
                                                ? AppColors.pastelLime
                                                : AppColors.textPrimary)
                                            : textSecondary,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              isEn
                                                  ? 'Integrated Keys ($keysCount shared keys)'
                                                  : 'Integrated Keys ($keysCount kunci bersama)',
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                                color: textPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              isEn
                                                  ? 'Shared daily quota with zero configuration'
                                                  : 'Kuota harian berbagi tanpa perlu konfigurasi',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),

                          if (_localAllApiKeys.isNotEmpty) ...[
                            const SizedBox(height: 20),
                            Text(
                              isEn
                                  ? 'SAVED PERSONAL KEYS (BYOK)'
                                  : 'KUNCI PRIBADI TERSIMPAN (BYOK)',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.9,
                                color: textSecondary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(16),
                                border:
                                    Border.all(color: borderColor, width: 0.8),
                              ),
                              child: Column(
                                children:
                                    List.generate(_localAllApiKeys.length, (i) {
                                  final entry = _localAllApiKeys[i];
                                  final parts = entry.split('|');
                                  final key = parts[0];
                                  final platform =
                                      parts.length > 1 ? parts[1] : 'gemini';
                                  final isActive = _localApiKey == key;

                                  return Column(
                                    children: [
                                      if (i > 0)
                                        Divider(
                                          height: 1,
                                          thickness: 0.8,
                                          indent: 44,
                                          endIndent: 14,
                                          color: borderColor,
                                        ),
                                      InkWell(
                                        onTap: () {
                                          widget.onSaveKey(key, platform);
                                          setDialogState(() {
                                            _localApiKey = key;
                                            _localApiPlatform = platform;
                                          });
                                          setState(() {
                                            _localApiKey = key;
                                            _localApiPlatform = platform;
                                          });
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 12),
                                          child: Row(
                                            children: [
                                              Icon(
                                                isActive
                                                    ? CupertinoIcons
                                                        .checkmark_circle_fill
                                                    : CupertinoIcons.circle,
                                                size: 18,
                                                color: isActive
                                                    ? (isDark
                                                        ? AppColors.pastelLime
                                                        : AppColors.textPrimary)
                                                    : textSecondary,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        Flexible(
                                                          child: Text(
                                                            maskKey(key),
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              fontWeight: isActive
                                                                  ? FontWeight
                                                                      .w700
                                                                  : FontWeight
                                                                      .w500,
                                                              fontSize: 13,
                                                              color:
                                                                  textPrimary,
                                                              fontFeatures: const [
                                                                FontFeature
                                                                    .tabularFigures()
                                                              ],
                                                            ),
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                            width: 6),
                                                        Container(
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                            horizontal: 6,
                                                            vertical: 2,
                                                          ),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: (platform ==
                                                                        'groq'
                                                                    ? AppColors
                                                                        .pastelAmber
                                                                    : AppColors
                                                                        .pastelLavender)
                                                                .withOpacity(
                                                                    isDark
                                                                        ? 0.16
                                                                        : 0.14),
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        6),
                                                          ),
                                                          child: Text(
                                                            platform
                                                                .toUpperCase(),
                                                            style: TextStyle(
                                                              fontSize: 9,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w800,
                                                              color: platform ==
                                                                      'groq'
                                                                  ? (isDark
                                                                      ? AppColors
                                                                          .pastelAmber
                                                                      : const Color(
                                                                          0xFFD97706))
                                                                  : (isDark
                                                                      ? AppColors
                                                                          .pastelLavender
                                                                      : const Color(
                                                                          0xFF5E54C8)),
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    if (isActive)
                                                      Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .only(top: 2),
                                                        child: Text(
                                                          ToneManager.t(
                                                              'dialog_api_active'),
                                                          style: TextStyle(
                                                            fontSize: 10.5,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            color: mintAccent,
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                              IconButton(
                                                icon: Icon(
                                                  CupertinoIcons.trash,
                                                  size: 17,
                                                  color: textSecondary,
                                                ),
                                                padding: EdgeInsets.zero,
                                                constraints:
                                                    const BoxConstraints(
                                                  minWidth: 32,
                                                  minHeight: 32,
                                                ),
                                                onPressed: () async {
                                                  final confirm = await UIHelper
                                                      .showConfirmDialog(
                                                    context: sheetCtx,
                                                    title: 'Hapus API Key?',
                                                    message:
                                                        'API Key akan dihapus permanen dari penyimpanan terenkripsi perangkat ini.',
                                                    confirmText: 'Hapus',
                                                  );
                                                  if (confirm != true) return;

                                                  await widget
                                                      .onDeleteKey(entry);
                                                  setDialogState(() {
                                                    if (_localApiKey == key) {
                                                      _localApiKey = null;
                                                    }
                                                    _apiStatus.remove(key);
                                                    _localAllApiKeys
                                                        .removeWhere(
                                                      (item) =>
                                                          item == entry ||
                                                          item
                                                                  .split('|')
                                                                  .first ==
                                                              key,
                                                    );
                                                  });
                                                  setState(() {
                                                    if (_localApiKey == key) {
                                                      _localApiKey = null;
                                                    }
                                                  });
                                                  if (sheetCtx.mounted) {
                                                    UIHelper
                                                        .showSuccessSnackBar(
                                                      sheetCtx,
                                                      ToneManager.t(
                                                          'snack_api_deleted'),
                                                    );
                                                  }
                                                },
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                }),
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          Center(
                            child: TextButton.icon(
                              onPressed: () {
                                Navigator.pop(sheetCtx);
                                _showAPITutorial();
                              },
                              icon: Icon(CupertinoIcons.question_circle,
                                  size: 15, color: textSecondary),
                              label: Text(
                                isEn
                                    ? 'Guide to getting an API Key (BYOK)'
                                    : 'Panduan mendapatkan API Key (BYOK)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: textSecondary,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        });
      },
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 400), controller.dispose);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = ToneManager.isEnglish;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final sheetBg = isDark ? const Color(0xFF121214) : Colors.white;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final surface = isDark ? AppColors.surfaceDark : const Color(0xFFF4F4F5);
    final lavenderAccent =
        isDark ? AppColors.pastelLavender : const Color(0xFF5E54C8);

    return Container(
      height: MediaQuery.of(context).size.height * 0.84,
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: true,
        bottom: true,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Column(
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF3F3F46)
                      : const Color(0xFFD4D4D8),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 14, 10),
                child: Row(
                  children: [
                    if (_localApiKey != null && _currentSessionId != null)
                      IconButton(
                        onPressed: () =>
                            setState(() => _currentSessionId = null),
                        icon: Icon(CupertinoIcons.back,
                            size: 19, color: textPrimary),
                        tooltip: isEn ? 'Back to Dashboard' : 'Kembali',
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 34, minHeight: 34),
                      ),
                    Icon(CupertinoIcons.sparkles,
                        size: 20, color: lavenderAccent),
                    const SizedBox(width: 10),
                    Text(
                      _currentSessionId == null
                          ? 'AI Dashboard'
                          : (isEn ? 'AI Chat' : 'Obrolan AI'),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        color: textPrimary,
                      ),
                    ),
                    const Spacer(),
                    if (_localApiKey != null) ...[
                      ValueListenableBuilder<String>(
                        valueListenable: AIService.statusNotifier,
                        builder: (context, status, child) {
                          Color dotColor;
                          String tooltipMsg;

                          if (status == 'exhausted') {
                            dotColor = isDark
                                ? AppColors.expense
                                : const Color(0xFFDC2626);
                            tooltipMsg = isEn
                                ? 'API quota exhausted'
                                : 'Semua kuota API habis';
                          } else if (status == 'limit') {
                            dotColor = isDark
                                ? AppColors.warning
                                : const Color(0xFFD97706);
                            tooltipMsg = isEn
                                ? 'Personal key rate-limited, using fallback'
                                : 'API pribadi limit, memakai cadangan';
                          } else {
                            dotColor = _localApiKey!.isEmpty
                                ? (isDark
                                    ? AppColors.pastelSky
                                    : const Color(0xFF0284C7))
                                : (isDark
                                    ? AppColors.income
                                    : const Color(0xFF059669));
                            tooltipMsg = _localApiKey!.isEmpty
                                ? (isEn
                                    ? 'Built-in AI Active'
                                    : 'AI Bawaan Aktif')
                                : (isEn
                                    ? 'Personal BYOK Active'
                                    : 'API Pribadi (BYOK) Aktif');
                          }

                          return Tooltip(
                            message: tooltipMsg,
                            child: Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: dotColor,
                              ),
                            ),
                          );
                        },
                      ),
                      IconButton(
                        onPressed: _showManageAPIDialog,
                        icon: Icon(CupertinoIcons.slider_horizontal_3,
                            size: 18, color: textSecondary),
                        tooltip: isEn ? 'Manage API Key' : 'Manajemen API Key',
                        style: IconButton.styleFrom(
                          backgroundColor: surface,
                          minimumSize: const Size(34, 34),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    IconButton(
                      onPressed: () => _showAiUsageGuidelines(context),
                      icon: Icon(CupertinoIcons.question_circle,
                          size: 18, color: textSecondary),
                      tooltip: isEn ? 'AI Guidelines & BYOK' : 'Panduan AI',
                      style: IconButton.styleFrom(
                        backgroundColor: surface,
                        minimumSize: const Size(34, 34),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, thickness: 0.8, color: borderColor),
              if (_localApiKey == null)
                Expanded(child: _buildKeySetup())
              else if (_currentSessionId == null)
                Expanded(child: _buildDashboard())
              else
                Expanded(child: _buildChatInterface()),
            ],
          ),
        ),
      ),
    );
  }

  void _showAiUsageGuidelines(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = ToneManager.isEnglish;
    final dialogBg = isDark ? const Color(0xFF18181B) : Colors.white;
    final cardBg =
        isDark ? AppColors.surfaceVariantDark : const Color(0xFFF4F4F5);
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final mintAccent = isDark ? AppColors.pastelMint : const Color(0xFF059669);

    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.55),
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: dialogBg,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: borderColor, width: 0.8),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(
                      color: Color(0xFF5E54C8),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      CupertinoIcons.sparkles,
                      color: AppColors.pastelLime,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEn
                              ? 'AI Usage Guidelines'
                              : 'Panduan Penggunaan AI',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isEn
                              ? 'Archen Financial Assistant'
                              : 'Asisten Keuangan Archen',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                isEn
                    ? 'Archen AI is specifically built to analyze your cashflow, monthly budgets, and spending habits in MyDuitGweh. Keep prompts focused on personal finance to preserve your daily quota.'
                    : 'Archen AI dirancang khusus untuk menganalisis cashflow, anggaran bulanan, dan pola pengeluaran Anda di MyDuitGweh. Fokuskan percakapan pada topik keuangan agar kuota harian tetap optimal.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderColor, width: 0.8),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        CupertinoIcons.lock_shield_fill,
                        size: 16,
                        color: mintAccent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isEn
                            ? 'BYOK (Bring Your Own Key): Personal API keys are stored encrypted in your device\'s local Keystore / Keychain and are never sent to MyDuitGweh servers.'
                            : 'BYOK (Bring Your Own Key): API Key pribadi disimpan secara rahasia dan terenkripsi di Keystore / Keychain perangkat ini, tidak pernah dikirim ke server MyDuitGweh.',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.45,
                          color: textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor:
                        isDark ? AppColors.pastelLime : AppColors.textPrimary,
                    foregroundColor:
                        isDark ? AppColors.textOnPastel : Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    isEn ? 'Got It' : 'Mengerti',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Center(
                child: TextButton(
                  onPressed: () {
                    Navigator.pop(dialogCtx);
                    _showAPITutorial();
                  },
                  child: Text(
                    isEn
                        ? 'How to get a free API Key (BYOK)'
                        : 'Panduan mendapatkan API Key (BYOK)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: textSecondary,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAPITutorial() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
        final isEn = ToneManager.isEnglish;
        final sheetBg = isDark ? const Color(0xFF121214) : Colors.white;
        final cardBg = isDark ? AppColors.surfaceDark : const Color(0xFFF4F4F5);
        final borderColor =
            isDark ? AppColors.borderDark : AppColors.borderLight;
        final textPrimary =
            isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
        final textSecondary =
            isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
        final mintAccent =
            isDark ? AppColors.pastelMint : const Color(0xFF059669);
        final lavenderAccent =
            isDark ? AppColors.pastelLavender : const Color(0xFF5E54C8);
        final amberAccent =
            isDark ? AppColors.pastelAmber : const Color(0xFFD97706);

        return Container(
          height: MediaQuery.of(sheetCtx).size.height * 0.82,
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(top: 12, bottom: 10),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF3F3F46)
                        : const Color(0xFFD4D4D8),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isEn
                                  ? 'API Key Guide (BYOK)'
                                  : 'Panduan API Key (BYOK)',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                                color: textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isEn
                                  ? 'Bring Your Own Key for higher quota & privacy'
                                  : 'Bring Your Own Key untuk kuota penuh & privasi maksimal',
                              style: TextStyle(
                                fontSize: 12,
                                color: textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(sheetCtx),
                        icon: Icon(CupertinoIcons.xmark,
                            size: 18, color: textSecondary),
                        style: IconButton.styleFrom(
                          backgroundColor: cardBg,
                          minimumSize: const Size(34, 34),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, thickness: 0.8, color: borderColor),
                Expanded(
                  child: ListView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                    children: [
                      // Security & Privacy Explanation
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: mintAccent.withOpacity(isDark ? 0.10 : 0.08),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: mintAccent.withOpacity(0.25),
                            width: 0.8,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(CupertinoIcons.lock_shield_fill,
                                    color: mintAccent, size: 18),
                                const SizedBox(width: 8),
                                Text(
                                  isEn
                                      ? 'BYOK Security & Privacy'
                                      : 'Keamanan & Privasi BYOK',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: mintAccent,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              isEn
                                  ? 'Your personal API Key is stored secretly and encrypted in your device\'s local storage (Android Keystore / iOS Keychain). AI requests are sent directly from your device to the provider and are never stored on MyDuitGweh servers.'
                                  : 'API Key pribadi Anda disimpan secara rahasia dan terenkripsi di penyimpanan lokal perangkat (Android Keystore / iOS Keychain). Permintaan AI dikirim langsung dari perangkat Anda ke penyedia AI tanpa melewati atau disimpan di server MyDuitGweh.',
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.5,
                                color: textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),

                      // Section 1: Google Gemini
                      Row(
                        children: [
                          Icon(CupertinoIcons.sparkles,
                              size: 15, color: lavenderAccent),
                          const SizedBox(width: 6),
                          Text(
                            isEn
                                ? 'GOOGLE GEMINI (RECOMMENDED)'
                                : 'GOOGLE GEMINI (DIREKOMENDASIKAN)',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: lavenderAccent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _buildStepItem(
                        step: '1',
                        title: isEn
                            ? 'Open Google AI Studio'
                            : 'Buka Google AI Studio',
                        desc: isEn
                            ? 'Visit aistudio.google.com in your browser and sign in with your Google account.'
                            : 'Kunjungi aistudio.google.com melalui browser, lalu masuk menggunakan akun Google Anda.',
                      ),
                      _buildStepItem(
                        step: '2',
                        title: isEn
                            ? 'Create a New API Key'
                            : 'Buka Menu Get API Key',
                        desc: isEn
                            ? 'Select "Get API key" on the left panel, then click "Create API key".'
                            : 'Pilih menu "Get API key" pada panel navigasi kiri, lalu tekan "Create API key".',
                      ),
                      _buildStepItem(
                        step: '3',
                        title: isEn
                            ? 'Paste & Verify in MyDuitGweh'
                            : 'Salin & Verifikasi di MyDuitGweh',
                        desc: isEn
                            ? 'Copy your key (starts with AIza...), open API Key Management here, select Google Gemini, and tap Verify & Save.'
                            : 'Salin kode API Key (diawali AIza...), buka Manajemen API di aplikasi ini, pilih Google Gemini, lalu klik Verifikasi & Simpan.',
                        isLast: true,
                      ),

                      const SizedBox(height: 8),
                      Divider(height: 1, thickness: 0.8, color: borderColor),
                      const SizedBox(height: 18),

                      // Section 2: Groq Cloud
                      Row(
                        children: [
                          Icon(CupertinoIcons.bolt_fill,
                              size: 15, color: amberAccent),
                          const SizedBox(width: 6),
                          Text(
                            isEn
                                ? 'ALTERNATIVE: GROQ CLOUD (FAST)'
                                : 'ALTERNATIF: GROQ CLOUD (SUPER CEPAT)',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: amberAccent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderColor, width: 0.8),
                        ),
                        child: Text(
                          isEn
                              ? '1. Visit console.groq.com and sign in.\n'
                                  '2. Go to API Keys -> Create API Key.\n'
                                  '3. Copy the key (starts with gsk_...), pick Groq Cloud in API Management, and save.'
                              : '1. Kunjungi console.groq.com dan masuk dengan akun Anda.\n'
                                  '2. Buka menu API Keys -> Create API Key.\n'
                                  '3. Salin kunci (diawali gsk_...), pilih tab Groq Cloud pada Manajemen API, lalu simpan.',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.55,
                            color: textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Best practices note
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderColor, width: 0.8),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Icon(CupertinoIcons.info_circle_fill,
                                  color: textSecondary, size: 17),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                isEn
                                    ? 'The Free Tier from Google Gemini or Groq is sufficient for personal finance tracking. Never share your API Key publicly; you can revoke it anytime from your provider dashboard.'
                                    : 'Paket Free Tier dari Google Gemini maupun Groq sudah cukup untuk penggunaan finansial pribadi. Jangan pernah membagikan API Key Anda ke publik dan Anda dapat mencabutnya kapan saja dari dashboard penyedia.',
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.45,
                                  color: textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            _showManageAPIDialog();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isDark
                                ? AppColors.pastelLime
                                : AppColors.textPrimary,
                            foregroundColor:
                                isDark ? AppColors.textOnPastel : Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            isEn
                                ? 'Open API Key Management'
                                : 'Buka Manajemen API Key',
                            style: const TextStyle(
                              fontSize: 14,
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
          ),
        );
      },
    );
  }

  Widget _buildStepItem({
    required String step,
    required String title,
    required String desc,
    bool isLast = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final badgeBg =
        isDark ? AppColors.surfaceVariantDark : const Color(0xFFE4E4E7);
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: badgeBg,
                  shape: BoxShape.circle,
                  border: Border.all(color: borderColor, width: 0.8),
                ),
                alignment: Alignment.center,
                child: Text(
                  step,
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 1.5,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    color: borderColor,
                  ),
                ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 12 : 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                      letterSpacing: -0.2,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    desc,
                    style: TextStyle(
                      color: textSecondary,
                      fontSize: 12.5,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKeySetup() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = ToneManager.isEnglish;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final lavenderAccent =
        isDark ? AppColors.pastelLavender : const Color(0xFF5E54C8);
    final mintAccent = isDark ? AppColors.pastelMint : const Color(0xFF059669);

    return Padding(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: Color(0xFF5E54C8),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              CupertinoIcons.sparkles,
              size: 25,
              color: AppColors.pastelLime,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            isEn ? 'Choose AI Advisor Mode' : 'Pilih Mode AI Advisor',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 20,
              letterSpacing: -0.5,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isEn
                ? 'Analyze transactions and get smart savings insights automatically.'
                : 'Analisa transaksi dan dapatkan rekomendasi hemat secara otomatis.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: textSecondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 26),
          _buildOptionCard(
            title:
                isEn ? 'Built-in AI (Integrated)' : 'AI Bawaan (Terintegrasi)',
            subtitle: isEn
                ? 'Use shared quota directly with zero setup.'
                : 'Langsung pakai kuota bersama tanpa setup API Key.',
            icon: CupertinoIcons.bolt_fill,
            color: lavenderAccent,
            isDark: isDark,
            onTap: () {
              setState(() => _localApiKey = "");
              widget.onSaveKey("", "gemini");
            },
          ),
          const SizedBox(height: 12),
          Text(
            isEn ? 'OR' : 'ATAU',
            style: TextStyle(
              fontSize: 10,
              color: textSecondary,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.8,
            ),
          ),
          const SizedBox(height: 12),
          _buildOptionCard(
            title: isEn ? 'Personal API Key (BYOK)' : 'API Key Sendiri (BYOK)',
            subtitle: isEn
                ? 'Stored encrypted locally (Keystore / Keychain).'
                : 'Terenkripsi lokal di perangkat (Keystore / Keychain).',
            icon: CupertinoIcons.lock_shield_fill,
            color: mintAccent,
            isDark: isDark,
            onTap: _showManageAPIDialog,
          ),
          const SizedBox(height: 16),
          TextButton.icon(
            onPressed: _showAPITutorial,
            icon: Icon(CupertinoIcons.question_circle,
                size: 15, color: textSecondary),
            label: Text(
              isEn
                  ? 'How to get a free API Key (BYOK)'
                  : 'Panduan mendapatkan API Key gratis (BYOK)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.underline,
                color: textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = ToneManager.isEnglish;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
      children: [
        _buildHealthScoreCard(),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _buildQuotaPreviewCard()),
              const SizedBox(width: 12),
              Expanded(child: _buildNewChatQuickCard()),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Text(
              isEn ? 'CONVERSATION HISTORY' : 'RIWAYAT PERCAKAPAN',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
                color: textSecondary,
              ),
            ),
            const Spacer(),
            if (_allSessions.isNotEmpty)
              TextButton(
                onPressed: _showClearAllConfirm,
                style: TextButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  isEn ? 'Clear All' : 'Hapus Semua',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: isDark ? AppColors.expense : const Color(0xFFDC2626),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        _allSessions.isEmpty
            ? _buildEmptySessions()
            : Container(
                decoration: BoxDecoration(
                  color: isDark ? AppColors.surfaceDark : AppColors.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color:
                        isDark ? AppColors.borderDark : AppColors.borderLight,
                    width: 0.8,
                  ),
                ),
                child: Column(
                  children: List.generate(_allSessions.length, (i) {
                    return Column(
                      children: [
                        if (i > 0)
                          Divider(
                            height: 1,
                            thickness: 0.8,
                            indent: 48,
                            endIndent: 14,
                            color: isDark
                                ? AppColors.borderDark
                                : AppColors.borderLight,
                          ),
                        _buildSessionItem(_allSessions[i]),
                      ],
                    );
                  }),
                ),
              ),
      ],
    );
  }

  Widget _buildHealthScoreCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = ToneManager.isEnglish;
    final surface = isDark ? AppColors.surfaceDark : AppColors.surface;
    final innerSurface = isDark
        ? AppColors.surfaceVariantDark.withOpacity(0.55)
        : const Color(0xFFF4F4F5);
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return StreamBuilder<List<TransactionModel>>(
        stream: _healthScoreTxnStream,
        builder: (context, snapshot) {
          double income = 0;
          double expense = 0;
          if (snapshot.hasData) {
            for (var txn in snapshot.data!) {
              if (txn.isIncome) {
                income += txn.amount;
              } else if (txn.isExpense) {
                expense += txn.amount;
              }
            }
          }

          double score = 100;
          String status = isEn ? 'Excellent' : 'Sangat Sehat';
          String initialAnalysis = isEn
              ? 'Analyzing your financial health...'
              : 'Menghitung kesehatan keuangan Anda...';

          if (income > 0) {
            double savingsRate = (income - expense) / income;
            score = (savingsRate * 100).clamp(0, 100);

            if (score > 80) {
              status = isEn ? 'Excellent' : 'Sangat Sehat';
            } else if (score > 50) {
              status = isEn ? 'Good' : 'Cukup Sehat';
            } else if (score > 20) {
              status = isEn ? 'Caution' : 'Waspada';
            } else {
              status = isEn ? 'Critical' : 'Kritis';
            }
          } else if (expense > 0) {
            score = 0;
            status = isEn ? 'Critical' : 'Kritis';
          }

          final Color scoreAccent;
          if (score > 80) {
            scoreAccent = isDark ? AppColors.income : const Color(0xFF059669);
          } else if (score > 50) {
            scoreAccent =
                isDark ? AppColors.pastelSky : const Color(0xFF0284C7);
          } else if (score > 20) {
            scoreAccent = isDark ? AppColors.warning : const Color(0xFFD97706);
          } else {
            scoreAccent = isDark ? AppColors.expense : const Color(0xFFDC2626);
          }

          return Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: borderColor, width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: scoreAccent.withOpacity(isDark ? 0.14 : 0.12),
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(CupertinoIcons.shield_fill,
                              color: scoreAccent, size: 12),
                          const SizedBox(width: 5),
                          Text(
                            isEn ? 'AI Health Score' : 'Skor Kesehatan AI',
                            style: TextStyle(
                              color: scoreAccent,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FutureBuilder<SharedPreferences>(
                      future: SharedPreferences.getInstance(),
                      builder: (context, prefsSnapshot) {
                        String lastUpdateStr = '--:--';
                        if (prefsSnapshot.hasData) {
                          final storedTime = prefsSnapshot.data!.getString(
                                'advisor_last_update_${isEn ? 'en' : 'id'}',
                              ) ??
                              prefsSnapshot.data!
                                  .getString('advisor_last_update');
                          if (storedTime != null) {
                            lastUpdateStr = DateFormat('HH:mm')
                                .format(DateTime.parse(storedTime));
                          }
                        }
                        return Text(
                          '${isEn ? 'Updated' : 'Update'} $lastUpdateStr',
                          style: TextStyle(
                            color: textSecondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              score.toStringAsFixed(0),
                              style: TextStyle(
                                color: textPrimary,
                                fontSize: 44,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -1.5,
                                height: 1.0,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '/100',
                              style: TextStyle(
                                color: textSecondary,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          status,
                          style: TextStyle(
                            color: scoreAccent,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scoreAccent.withOpacity(isDark ? 0.14 : 0.10),
                        border: Border.all(
                          color: scoreAccent.withOpacity(0.28),
                          width: 1.5,
                        ),
                      ),
                      child: AnimatedHeartbeat(
                        score: score,
                        icon: score > 50
                            ? CupertinoIcons.heart_fill
                            : CupertinoIcons.exclamationmark_triangle_fill,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                FutureBuilder<String>(
                  future: (snapshot.hasData && snapshot.data!.isNotEmpty)
                      ? DebtService()
                          .getUserDebts(widget.uid)
                          .first
                          .then((debts) {
                          return AIService.getAdvisorAnalysis(
                            transactions: snapshot.data!,
                            wallets: widget.wallets,
                            debts: debts,
                            dateRange: widget.selectedDateRange,
                            score: score,
                            status: status,
                            tone: ToneManager.notifier.value,
                          );
                        })
                      : Future.value(initialAnalysis),
                  builder: (context, analysisSnapshot) {
                    String cleanedData = (analysisSnapshot.data ?? '').trim();
                    final prefixPattern =
                        RegExp(r'^\**Archen.*?:?\**\s*', caseSensitive: false);
                    cleanedData = cleanedData.replaceFirst(prefixPattern, '');

                    String displayStr = (analysisSnapshot.data != null &&
                            analysisSnapshot.data != initialAnalysis &&
                            cleanedData.isNotEmpty)
                        ? cleanedData
                        : initialAnalysis;
                    String? drainingWarning;
                    if (displayStr.contains('(Archen Lagi draining')) {
                      final parts = displayStr.split('(Archen Lagi draining');
                      displayStr = parts[0].trim();
                      if (parts.length > 1) {
                        drainingWarning =
                            'Cooldown ${parts[1].replaceAll(')', '').trim()}';
                      }
                    }

                    return Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: innerSurface,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MarkdownBody(
                            data: displayStr,
                            styleSheet: MarkdownStyleSheet(
                              p: TextStyle(
                                color: textSecondary,
                                fontSize: 12.5,
                                height: 1.45,
                              ),
                              strong: TextStyle(
                                color: textPrimary,
                                fontSize: 12.5,
                                height: 1.45,
                                fontWeight: FontWeight.w700,
                              ),
                              listBullet: TextStyle(
                                color: textSecondary,
                                fontSize: 12.5,
                              ),
                              code: TextStyle(
                                backgroundColor: Colors.transparent,
                                color: textPrimary,
                                fontSize: 11.5,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                          if (drainingWarning != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: InkWell(
                                onTap: () => UIHelper.showInfoSnackBar(
                                    context, drainingWarning!),
                                borderRadius: BorderRadius.circular(100),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: AppColors.warning.withOpacity(0.14),
                                    borderRadius: BorderRadius.circular(100),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(CupertinoIcons.clock_fill,
                                          color: isDark
                                              ? AppColors.warning
                                              : const Color(0xFFD97706),
                                          size: 12),
                                      const SizedBox(width: 5),
                                      Text(
                                        isEn
                                            ? 'Status: Cooldown'
                                            : 'Status: Jeda Kuota',
                                        style: TextStyle(
                                          color: isDark
                                              ? AppColors.warning
                                              : const Color(0xFFD97706),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          );
        });
  }

  Widget _buildQuotaPreviewCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = ToneManager.isEnglish;
    final int remaining = (_aiLimit - _aiCount).clamp(0, _aiLimit);
    final double progress = (_aiCount / _aiLimit).clamp(0.0, 1.0);
    final bool isHigh = progress > 0.8;
    final surface = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final accent = isHigh
        ? (isDark ? AppColors.expense : const Color(0xFFDC2626))
        : (isDark ? AppColors.pastelAmber : const Color(0xFFD97706));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(CupertinoIcons.bolt_fill, size: 15, color: accent),
              const SizedBox(width: 6),
              Text(
                isEn ? 'AI Quota' : 'Kuota AI',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '$remaining',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.6,
                  color: isHigh ? accent : textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 2),
              Text(
                '/$_aiLimit',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(100),
            child: LinearProgressIndicator(
              value: progress,
              backgroundColor: isDark
                  ? AppColors.surfaceVariantDark
                  : const Color(0xFFE4E4E7),
              valueColor: AlwaysStoppedAnimation<Color>(accent),
              minHeight: 5,
            ),
          ),
          if (_nextReset != null) ...[
            const SizedBox(height: 8),
            Text(
              isEn ? 'Resets in $_nextReset' : 'Reset dlm $_nextReset',
              style: TextStyle(
                fontSize: 10,
                color: textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNewChatQuickCard() {
    final isEn = ToneManager.isEnglish;

    return InkWell(
      onTap: _createNewChat,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF5E54C8),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(
                color: AppColors.pastelLime,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                CupertinoIcons.chat_bubble_text_fill,
                color: AppColors.textOnPastel,
                size: 16,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              isEn ? 'Ask Archen' : 'Tanya Archen',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14.5,
                letterSpacing: -0.2,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              isEn ? 'Start new chat' : 'Mulai obrolan baru',
              style: TextStyle(
                color: Colors.white.withOpacity(0.84),
                fontSize: 11.5,
              ),
            ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'AI Assist',
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.white.withOpacity(0.75),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Icon(
                  CupertinoIcons.arrow_right,
                  color: Colors.white,
                  size: 14,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptySessions() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = ToneManager.isEnglish;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? AppColors.borderDark : AppColors.borderLight,
          width: 0.8,
        ),
      ),
      alignment: Alignment.center,
      child: Column(
        children: [
          Icon(CupertinoIcons.chat_bubble_2,
              size: 28, color: textSecondary.withOpacity(0.6)),
          const SizedBox(height: 10),
          Text(
            isEn
                ? 'No conversation history yet'
                : 'Belum ada riwayat percakapan',
            style: TextStyle(
              color: textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionItem(Map<String, dynamic> session) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return InkWell(
      onTap: () => _loadSession(session['id']),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(
              CupertinoIcons.chat_bubble_text,
              size: 19,
              color: textSecondary,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    session['title'],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      letterSpacing: -0.2,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    DateFormat('dd MMM, HH:mm')
                        .format(DateTime.parse(session['lastUpdate'])),
                    style: TextStyle(
                      fontSize: 11,
                      color: textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: Icon(CupertinoIcons.trash, size: 17, color: textSecondary),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              onPressed: () => _showDeleteConfirm(session['id']),
            ),
          ],
        ),
      ),
    );
  }

  void _showDeleteConfirm(String sessionId) async {
    final confirm = await UIHelper.showConfirmDialog(
      context: context,
      title: ToneManager.t('dialog_del_chat_title'),
      message: ToneManager.t('dialog_del_chat_msg'),
    );
    if (confirm == true) {
      _deleteSession(sessionId);
    }
  }

  void _showClearAllConfirm() async {
    final confirm = await UIHelper.showConfirmDialog(
      context: context,
      title: ToneManager.t('dialog_del_all_chat_title'),
      message: ToneManager.t('dialog_del_all_chat_msg'),
    );
    if (confirm == true) {
      final prefs = await SharedPreferences.getInstance();
      for (var session in _allSessions) {
        await prefs.remove(_sessionHistoryPref(session['id']));
        await prefs.remove('ai_chat_history_${session['id']}');
      }
      if (mounted) {
        setState(() {
          _allSessions.clear();
          if (_currentSessionId != null) {
            _currentSessionId = null;
            _messages = [];
          }
        });
      }
      _saveSessionsList();
    }
  }

  Widget _buildOptionCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    bool isDark = false,
  }) {
    final surface = isDark ? AppColors.surfaceDark : AppColors.surface;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: borderColor, width: 0.8),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withOpacity(isDark ? 0.14 : 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      letterSpacing: -0.2,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(CupertinoIcons.chevron_right, size: 15, color: textSecondary),
          ],
        ),
      ),
    );
  }

  Widget _buildChatInterface() {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            controller: _scrollController,
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_messages.isEmpty && !_isLoading)
                  _buildSuggestions()
                else ...[
                  ..._messages.map((m) => _buildMessageBubble(
                        m['isAI'] ? 'Archen AI' : 'common_you'.tr,
                        m['text'],
                        isAI: m['isAI'],
                      )),
                ],
                if (_isLoading) _buildLoadingBubble(),
              ],
            ),
          ),
        ),
        _buildInputArea(),
      ],
    );
  }

  Widget _buildSuggestions() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final textSecondary =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final suggestions = [
      'ai_suggest_1'.tr,
      'ai_suggest_2'.tr,
      'ai_suggest_3'.tr,
      'ai_suggest_4'.tr,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'ai_suggest_title'.tr,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: textSecondary,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: suggestions
              .map((s) => ActionChip(
                    label: Text(
                      s,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: textPrimary,
                      ),
                    ),
                    onPressed: () => _handleQuery(s),
                    backgroundColor: isDark
                        ? AppColors.surfaceDark
                        : const Color(0xFFF4F4F5),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: borderColor, width: 0.8),
                    ),
                  ))
              .toList(),
        ),
      ],
    );
  }

  Widget _buildMessageBubble(String sender, String text, {required bool isAI}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Align(
      alignment: isAI ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.78,
        ),
        decoration: BoxDecoration(
          color: isAI
              ? (isDark ? AppColors.surfaceDark : const Color(0xFFF4F4F5))
              : (isDark ? const Color(0xFF27272A) : AppColors.textPrimary),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isAI ? 4 : 18),
            bottomRight: Radius.circular(isAI ? 18 : 4),
          ),
          border: Border.all(
            color: isAI
                ? (isDark ? AppColors.borderDark : AppColors.borderLight)
                : (isDark
                    ? Colors.white.withOpacity(0.10)
                    : Colors.transparent),
            width: 0.8,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(sender,
                style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: isAI
                        ? (isDark
                            ? AppColors.textSecondaryDark
                            : AppColors.textSecondary)
                        : Colors.white60)),
            const SizedBox(height: 6),
            if (isAI)
              MarkdownBody(
                data: text,
                onTapLink: (text, href, title) {
                  if (href != null) {
                    final uri = Uri.tryParse(href);
                    // Validasi skema URL: hanya izinkan http dan https untuk keamanan
                    if (uri != null &&
                        (uri.scheme == 'http' || uri.scheme == 'https')) {
                      debugPrint('Safe markdown link tapped: $href');
                    }
                  }
                },
                styleSheet: MarkdownStyleSheet(
                  p: TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      color: isDark
                          ? Colors.white.withOpacity(0.92)
                          : AppColors.textPrimary),
                  strong: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: isDark
                          ? AppColors.pastelLime
                          : AppColors.textPrimary),
                  listBullet: TextStyle(
                      fontSize: 14,
                      color: isDark
                          ? AppColors.pastelLime
                          : AppColors.textPrimary),
                  code: TextStyle(
                    backgroundColor: Colors.transparent,
                    color: isDark ? AppColors.pastelSky : AppColors.textPrimary,
                    fontSize: 13,
                    fontFamily: 'monospace',
                  ),
                  codeblockDecoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  blockquoteDecoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              )
            else
              Text(text,
                  style: const TextStyle(
                      fontSize: 14, height: 1.45, color: Colors.white)),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingBubble() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.all(16),
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? AppColors.surfaceVariantDark
              : AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }

  Widget _buildInputArea() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final pillBg = isDark ? const Color(0xFF18181B) : const Color(0xFFF4F4F5);
    final sendBg = isDark ? AppColors.pastelLime : AppColors.textPrimary;
    final sendFg = isDark ? AppColors.textOnPastel : Colors.white;

    return Container(
      padding: EdgeInsets.fromLTRB(
          16, 10, 16, bottomInset > 0 ? bottomInset + 8 : 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0E0E10) : Colors.white,
        border: Border(
          top: BorderSide(color: borderColor, width: 0.7),
        ),
      ),
      child: ValueListenableBuilder<AppTone>(
        valueListenable: ToneManager.notifier,
        builder: (context, tone, _) {
          return Container(
            padding: const EdgeInsets.fromLTRB(8, 5, 6, 5),
            decoration: BoxDecoration(
              color: pillBg,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: borderColor, width: 0.9),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                GestureDetector(
                  onTap: () => UIHelper.showToneSelector(context),
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    height: 34,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withOpacity(0.06)
                          : Colors.black.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: Text(
                      tone == AppTone.english ? 'EN' : 'ID',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                        color: isDark
                            ? AppColors.textPrimaryDark
                            : AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _queryController,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.35,
                      color: isDark
                          ? AppColors.textPrimaryDark
                          : AppColors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: 'ai_chat_input_hint'.tr,
                      hintStyle: TextStyle(
                        fontSize: 14,
                        color: isDark
                            ? AppColors.textSecondaryDark.withOpacity(0.75)
                            : AppColors.textHint,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 8,
                      ),
                    ),
                    onSubmitted: _handleQuery,
                  ),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () => _handleQuery(_queryController.text),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: sendBg,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      CupertinoIcons.arrow_up,
                      color: sendFg,
                      size: 17,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _handleQuery(String text) async {
    if (text.trim().isEmpty) return;

    setState(() {
      _messages.add({'text': text, 'isAI': false});
      _isLoading = true;
      _queryController.clear();
    });

    _scrollToBottom();

    try {
      // 1. Ambil data wallet, transaksi & hutang untuk konteks AI
      final wallets =
          await widget.firestoreService.getWalletsStream(widget.uid).first;
      final walletIds = wallets.map((w) => w.id).toList();
      final txns = await widget.firestoreService
          .getFilteredTransactionsStream(
              walletIds: walletIds,
              startDate: widget.selectedDateRange.start,
              endDate: widget.selectedDateRange.end)
          .first;
      final debts = await DebtService().getUserDebts(widget.uid).first;

      // 2. Siapkan history chat
      final history = _messages.take(_messages.length - 1).map((m) {
        if (m['isAI'] == true) {
          return Content.model([TextPart(m['text'])]);
        } else {
          return Content.text(m['text']);
        }
      }).toList();

      // 3. Panggil AI Service
      final response = await _aiService.getFinancialAdvice(
        apiKey: _localApiKey,
        apiPlatform: _localApiPlatform,
        transactions: txns,
        wallets: widget.wallets,
        debts: debts,
        userQuery: text,
        dateRange: widget.selectedDateRange,
        tone: ToneManager.notifier.value,
        history: history,
      );

      if (mounted) {
        setState(() {
          // Clean the response from any prefixes the AI might have added
          String cleanedResponse = response.trim();
          final prefixPattern =
              RegExp(r'^\**Archen.*?:?\**\s*', caseSensitive: false);
          cleanedResponse = cleanedResponse.replaceFirst(prefixPattern, '');

          _messages.add({'text': cleanedResponse, 'isAI': true});
          _isLoading = false;
        });
        _saveCurrentSession();
        _scrollToBottom();

        // 4. Refresh quota setelah berhasil chat
        _refreshQuota();
      }
    } catch (e) {
      debugPrint('AI Query Error: $e');
      if (mounted) {
        setState(() {
          _messages.add({
            'text': 'ai_chat_error'.tr,
            'isAI': true,
          });
          _isLoading = false;
        });
      }
    }
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }
}

class _StaggeredReveal extends StatefulWidget {
  final Widget child;
  final int index;

  const _StaggeredReveal({
    required this.child,
    required this.index,
  });

  @override
  State<_StaggeredReveal> createState() => _StaggeredRevealState();
}

class _StaggeredRevealState extends State<_StaggeredReveal>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    ));

    // Cap delay so cards below the fold reveal promptly when scrolled into view
    final cappedIndex = math.min(widget.index, 4);
    Future.delayed(Duration(milliseconds: 45 * cappedIndex), () {
      if (mounted) {
        _controller.forward();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RepaintBoundary(
      child: FadeTransition(
        opacity: _fadeAnimation,
        child: SlideTransition(
          position: _slideAnimation,
          child: widget.child,
        ),
      ),
    );
  }
}

class _BouncingScaleButton extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _BouncingScaleButton({
    required this.child,
    required this.onTap,
  });

  @override
  State<_BouncingScaleButton> createState() => _BouncingScaleButtonState();
}

class _BouncingScaleButtonState extends State<_BouncingScaleButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _isPressed = true),
      onTapUp: (_) => setState(() => _isPressed = false),
      onTapCancel: () => setState(() => _isPressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _isPressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
