import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/survey_config_model.dart';
import '../models/wallet_model.dart';
import '../services/auth_service.dart';
import '../services/auto_transaction_service.dart';
import '../services/firestore_service.dart';
import '../services/notif_listener_bridge.dart';
import '../services/notif_recognition_service.dart';
import '../services/notification_service.dart';
import '../services/performance_service.dart';
import '../services/security_service.dart';
import '../utils/currency_formatter.dart';
import '../utils/theme_manager.dart';
import '../utils/tone_dictionary.dart';
import '../l10n/app_strings.dart';
import '../utils/ui_helper.dart';
import '../widgets/bottom_sheets/experience_survey_sheet.dart';
import 'about_screen.dart';
import 'admin/admin_tools_screen.dart';
import 'edit_profile_screen.dart';
import 'help_screen.dart';
import 'home_screen.dart';

class ProfileScreen extends StatefulWidget {
  final bool isAdmin;
  final bool isSuperAdmin;
  final SurveyConfigModel? initialSurveyConfig;

  const ProfileScreen({
    super.key,
    required this.isAdmin,
    required this.isSuperAdmin,
    this.initialSurveyConfig,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  // AppliQ Neo-Pastel & Neutral Zinc Design Tokens (WCAG AA verified)
  static const Color _pastelLime = Color(0xFFECFF8E);
  static const Color _pastelLavender = Color(0xFFBFAEF8);
  static const Color _pastelSky = Color(0xFF8EEFFE);
  static const Color _pastelMint = Color(0xFF9EF5CF);
  static const Color _pastelAmber = Color(0xFFFED888);
  static const Color _textOnPastel = Color(0xFF0D0C0F);

  static const Color _darkSurface = Color(0xFF18181B);
  static const Color _darkSurfaceRaised = Color(0xFF27272A);
  static const Color _darkBorder = Color(0xFF2E2E33);
  static const Color _lightSurface = Colors.white;
  static const Color _lightBorder = Color(0xFFE4E4E7);

  static const Color _textPrimaryDark = Color(0xFFFAFAFA); // 16.97:1 on #18181B
  static const Color _textSecondaryDark = Color(0xFFA1A1AA); // 6.91:1 on #18181B
  static const Color _textPrimaryLight = Color(0xFF09090B); // 19.90:1 on #FFFFFF
  static const Color _textSecondaryLight = Color(0xFF71717A); // 4.83:1 on #FFFFFF

  final AuthService _authService = AuthService();
  final SecurityService _securityService = SecurityService();
  final NotificationService _notificationService = NotificationService();

  bool _isBiometricEnabled = false;
  bool _isNotificationEnabled = false;
  bool _autoBankEnabled = true;
  AutoRecordMode _autoBankMode = AutoRecordMode.auto;
  double _monthlyBudget = 0.0;
  TimeOfDay _reminderTime = const TimeOfDay(hour: 20, minute: 0);
  bool _isCheckingSurvey = false;
  bool _isSurveyOpen = false;

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final isBio = await _securityService.isBiometricEnabled(uid: _uid);
    final autoBankOn =
        _uid.isNotEmpty ? await AutoTransactionService.isEnabled(_uid) : true;
    final autoBankMode = _uid.isNotEmpty
        ? await AutoTransactionService.getMode(_uid)
        : AutoRecordMode.auto;
    if (!mounted) return;
    setState(() {
      _isBiometricEnabled = isBio;
      _autoBankEnabled = autoBankOn;
      _autoBankMode = autoBankMode;
      _isNotificationEnabled = prefs.getBool('use_notifications') ?? false;
      _monthlyBudget = (_uid.isNotEmpty
              ? prefs.getDouble('${_uid}_monthly_budget')
              : null) ??
          prefs.getDouble('monthly_budget') ??
          0.0;
      final savedHour = prefs.getInt('reminder_hour') ?? 20;
      final savedMinute = prefs.getInt('reminder_minute') ?? 0;
      _reminderTime = TimeOfDay(hour: savedHour, minute: savedMinute);
    });
  }

  void _triggerHaptic() {
    HapticFeedback.selectionClick();
  }

  String _getThemeModeLabel(ThemeMode mode) {
    final isEn = ToneManager.isEnglish;
    switch (mode) {
      case ThemeMode.light:
        return isEn ? 'Light' : 'Terang';
      case ThemeMode.dark:
        return isEn ? 'Dark' : 'Gelap';
      case ThemeMode.system:
        return isEn ? 'System' : 'Sistem';
    }
  }

  String _getAutoBankLabel() {
    if (!_autoBankEnabled) return 'auto_bank_off'.tr;
    return _autoBankMode == AutoRecordMode.manual
        ? 'auto_bank_mode_manual'.tr
        : 'auto_bank_mode_auto'.tr;
  }

  Future<void> _showAutoBankSheet() async {
    _triggerHaptic();
    if (_uid.isEmpty) return;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF121214) : Colors.white;
    final cardBg = isDark ? const Color(0xFF202024) : const Color(0xFFF4F4F5);
    final borderColor = isDark ? _darkBorder : _lightBorder;
    final textPrimary = isDark ? _textPrimaryDark : _textPrimaryLight;
    final textSecondary = isDark ? _textSecondaryDark : _textSecondaryLight;

    bool enabled = await AutoTransactionService.isEnabled(_uid);
    AutoRecordMode mode = await AutoTransactionService.getMode(_uid);
    Map<String, String> mapping =
        await AutoTransactionService.getWalletMapping(_uid);
    final bool hasNotifAccess = await NotifListenerBridge.isAccessGranted();
    final wallets = await FirestoreService().getWalletsStream(_uid).first;
    final personalWallets = wallets.where((w) => !w.isDebt).toList();

    if (!mounted) return;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheetCtx).size.height * 0.85,
              ),
              decoration: BoxDecoration(
                color: sheetBg,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildSheetDragHandle(isDark),
                          const SizedBox(height: 12),
                          _buildSheetHeader(
                            context: sheetCtx,
                            title: 'auto_bank_title'.tr,
                            subtitle: '',
                            isDark: isDark,
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Master Toggle
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(14),
                                border:
                                    Border.all(color: borderColor, width: 0.8),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'auto_bank_toggle_label'.tr,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      color: textPrimary,
                                    ),
                                  ),
                                  _buildCustomSwitch(
                                    value: enabled,
                                    isDark: isDark,
                                    onChanged: (val) async {
                                      _triggerHaptic();
                                      await AutoTransactionService.setEnabled(
                                          _uid, val);
                                      setSheetState(() => enabled = val);
                                      if (mounted) {
                                        setState(() => _autoBankEnabled = val);
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),

                            if (!hasNotifAccess) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  color: _pastelAmber
                                      .withOpacity(isDark ? 0.12 : 0.18),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: _pastelAmber.withOpacity(0.35),
                                    width: 0.8,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'auto_bank_perm_needed'.tr,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: isDark
                                              ? _pastelAmber
                                              : const Color(0xFF92400E),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    GestureDetector(
                                      onTap: () =>
                                          NotifListenerBridge.openSettings(),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? _pastelAmber
                                              : const Color(0xFF92400E),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          'auto_bank_open_settings'.tr,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: isDark
                                                ? _textOnPastel
                                                : Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            const SizedBox(height: 16),
                            Text(
                              'auto_bank_mode_section'.tr,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.7,
                                color: textSecondary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _buildSelectableOptionCard(
                              isDark: isDark,
                              cardBg: cardBg,
                              borderColor: borderColor,
                              icon: CupertinoIcons.bolt_fill,
                              title: 'auto_bank_mode_auto'.tr,
                              subtitle: 'auto_bank_auto_sub'.tr,
                              isSelected: mode == AutoRecordMode.auto,
                              onTap: () async {
                                _triggerHaptic();
                                await AutoTransactionService.setMode(
                                    _uid, AutoRecordMode.auto);
                                setSheetState(() => mode = AutoRecordMode.auto);
                                if (mounted) {
                                  setState(() =>
                                      _autoBankMode = AutoRecordMode.auto);
                                }
                              },
                            ),
                            _buildSelectableOptionCard(
                              isDark: isDark,
                              cardBg: cardBg,
                              borderColor: borderColor,
                              icon: CupertinoIcons.checkmark_shield,
                              title: 'auto_bank_mode_manual'.tr,
                              subtitle: 'auto_bank_manual_sub'.tr,
                              isSelected: mode == AutoRecordMode.manual,
                              onTap: () async {
                                _triggerHaptic();
                                await AutoTransactionService.setMode(
                                    _uid, AutoRecordMode.manual);
                                setSheetState(
                                    () => mode = AutoRecordMode.manual);
                                if (mounted) {
                                  setState(() =>
                                      _autoBankMode = AutoRecordMode.manual);
                                }
                              },
                            ),

                            const SizedBox(height: 12),
                            Text(
                              'auto_bank_mapping_section'.tr,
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
                                color: cardBg,
                                borderRadius: BorderRadius.circular(14),
                                border:
                                    Border.all(color: borderColor, width: 0.8),
                              ),
                              child: Column(
                                children: NotifRecognitionService
                                    .supportedBankNames
                                    .asMap()
                                    .entries
                                    .map((entry) {
                                  final idx = entry.key;
                                  final bank = entry.value;
                                  final mappedId = mapping[bank];
                                  final mappedWallet = personalWallets
                                      .where((w) => w.id == mappedId)
                                      .firstOrNull;
                                  return Column(
                                    children: [
                                      if (idx > 0)
                                        Divider(
                                            height: 1,
                                            indent: 14,
                                            endIndent: 14,
                                            color: borderColor),
                                      InkWell(
                                        onTap: () => _pickWalletForBank(
                                          sheetCtx,
                                          bank,
                                          mappedId,
                                          personalWallets,
                                          (newId) async {
                                            await AutoTransactionService
                                                .setWalletForBank(
                                                    _uid, bank, newId);
                                            mapping =
                                                await AutoTransactionService
                                                    .getWalletMapping(_uid);
                                            setSheetState(() {});
                                          },
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 12),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  bank,
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w600,
                                                    color: textPrimary,
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                mappedWallet?.walletName ??
                                                    'auto_bank_default_wallet'
                                                        .tr,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  color: mappedWallet != null
                                                      ? (isDark
                                                          ? _pastelLime
                                                          : textPrimary)
                                                      : textSecondary,
                                                  fontWeight:
                                                      mappedWallet != null
                                                          ? FontWeight.w700
                                                          : FontWeight.w500,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Icon(
                                                CupertinoIcons.chevron_right,
                                                size: 13,
                                                color: textSecondary,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                }).toList(),
                              ),
                            ),

                            const SizedBox(height: 14),
                            Text(
                              'auto_bank_share_tip'.tr,
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.45,
                                color: textSecondary,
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
          },
        );
      },
    );
  }

  void _pickWalletForBank(
    BuildContext parentCtx,
    String bankName,
    String? currentWalletId,
    List<WalletModel> wallets,
    Future<void> Function(String? walletId) onPicked,
  ) {
    final isDark = Theme.of(parentCtx).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF141416) : Colors.white;
    final fieldBg = isDark ? const Color(0xFF1C1C1F) : const Color(0xFFF4F4F5);
    final border = isDark ? _darkBorder : _lightBorder;
    final textPrimary = isDark ? _textPrimaryDark : _textPrimaryLight;
    final textSecondary = isDark ? _textSecondaryDark : _textSecondaryLight;
    String query = '';

    showModalBottomSheet<void>(
      context: parentCtx,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sbCtx, setPickerState) {
            final filtered = wallets
                .where((w) =>
                    w.walletName.toLowerCase().contains(query.toLowerCase()))
                .toList();

            return Container(
              height: MediaQuery.of(sbCtx).size.height * 0.65,
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(sbCtx).viewInsets.bottom,
              ),
              decoration: BoxDecoration(
                color: sheetBg,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(top: BorderSide(color: border)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildSheetDragHandle(isDark),
                          const SizedBox(height: 12),
                          Text(
                            bankName,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Container(
                            height: 42,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: fieldBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: border, width: 0.8),
                            ),
                            child: Row(
                              children: [
                                Icon(CupertinoIcons.search,
                                    size: 16, color: textSecondary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    onChanged: (val) =>
                                        setPickerState(() => query = val),
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: textPrimary,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: 'wallet_pick_search'.tr,
                                      hintStyle: TextStyle(
                                        fontSize: 13.5,
                                        color: textSecondary,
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
                    ),
                    Expanded(
                      child: ListView(
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                        children: [
                          if (query.isEmpty)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                CupertinoIcons.sparkles,
                                size: 19,
                                color: currentWalletId == null
                                    ? (isDark ? _pastelLime : textPrimary)
                                    : textSecondary,
                              ),
                              title: Text(
                                'auto_bank_default_wallet'.tr,
                                style: TextStyle(
                                  fontWeight: currentWalletId == null
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: textPrimary,
                                ),
                              ),
                              trailing: currentWalletId == null
                                  ? Icon(CupertinoIcons.checkmark_alt,
                                      color: isDark ? _pastelLime : textPrimary)
                                  : null,
                              onTap: () async {
                                await onPicked(null);
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                            ),
                          if (filtered.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 32),
                              child: Center(
                                child: Text(
                                  'wallet_pick_not_found'.tr,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: textSecondary,
                                  ),
                                ),
                              ),
                            )
                          else
                            ...filtered.map((w) {
                              final isSelected = w.id == currentWalletId;
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  CupertinoIcons.creditcard,
                                  size: 19,
                                  color: isSelected
                                      ? (isDark ? _pastelLime : textPrimary)
                                      : textSecondary,
                                ),
                                title: Text(
                                  w.walletName,
                                  style: TextStyle(
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: textPrimary,
                                  ),
                                ),
                                subtitle: Text(
                                  CurrencyFormatter.formatCurrency(w.balance),
                                  style: TextStyle(
                                      fontSize: 12, color: textSecondary),
                                ),
                                trailing: isSelected
                                    ? Icon(CupertinoIcons.checkmark_alt,
                                        color:
                                            isDark ? _pastelLime : textPrimary)
                                    : null,
                                onTap: () async {
                                  await onPicked(w.id);
                                  if (ctx.mounted) Navigator.pop(ctx);
                                },
                              );
                            }),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _getShortPerformanceLabel() {
    final isEn = ToneManager.isEnglish;
    switch (PerformanceService.currentMode) {
      case GraphicMode.auto:
        return isEn ? 'Auto' : 'Otomatis';
      case GraphicMode.quality:
        return isEn ? 'Full Effects' : 'Efek Penuh';
      case GraphicMode.performance:
        return isEn ? 'Lite' : 'Ringan';
    }
  }

  void _showLanguageSelectorSheet() {
    _triggerHaptic();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF121214) : Colors.white;
    final cardBg = isDark ? const Color(0xFF202024) : const Color(0xFFF4F4F5);
    final borderColor = isDark ? _darkBorder : _lightBorder;

    final options = [
      (tone: AppTone.normal, title: 'Bahasa Indonesia', badge: 'ID'),
      (tone: AppTone.english, title: 'English', badge: 'EN'),
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: ValueListenableBuilder<AppTone>(
                valueListenable: ToneManager.notifier,
                builder: (context, currentTone, _) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildSheetDragHandle(isDark),
                      const SizedBox(height: 12),
                      _buildSheetHeader(
                        context: ctx,
                        title: 'pref_language'.tr,
                        subtitle: '',
                        isDark: isDark,
                      ),
                      const SizedBox(height: 14),
                      ...options.map((opt) {
                        final isSelected = opt.tone == AppTone.english
                            ? currentTone == AppTone.english
                            : currentTone != AppTone.english;
                        return _buildSelectableOptionCard(
                          isDark: isDark,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          icon: CupertinoIcons.globe,
                          title: opt.title,
                          badge: opt.badge,
                          isSelected: isSelected,
                          onTap: () async {
                            _triggerHaptic();
                            await ToneManager.setTone(opt.tone);
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                        );
                      }),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _toggleBiometric(bool targetValue) async {
    _triggerHaptic();
    final canAuth = await _securityService.isBiometricAvailable();
    if (!canAuth) {
      if (mounted) {
        UIHelper.showInfoSnackBar(
          context,
          'toast_biometric_unavailable'.tr,
        );
      }
      return;
    }
    if (!mounted) return;
    final authSuccess = await _securityService.authenticate(context);
    if (authSuccess) {
      await _securityService.setBiometricEnabled(targetValue, uid: _uid);
      if (mounted) {
        setState(() => _isBiometricEnabled = targetValue);
      }
    }
  }

  Future<void> _handleDailyReminderToggle(bool targetValue) async {
    _triggerHaptic();
    final prefs = await SharedPreferences.getInstance();

    if (targetValue) {
      if (!mounted) return;
      final pickedTime = await _showTimePickerSheet(_reminderTime);
      if (pickedTime == null) return;

      final oldState = _isNotificationEnabled;
      final oldTime = _reminderTime;

      if (mounted) {
        setState(() {
          _isNotificationEnabled = true;
          _reminderTime = pickedTime;
        });
      }

      try {
        await prefs.setBool('use_notifications', true);
        await prefs.setInt('reminder_hour', pickedTime.hour);
        await prefs.setInt('reminder_minute', pickedTime.minute);
        await _notificationService.init();
        await _notificationService.scheduleDailyReminder(
          hour: pickedTime.hour,
          minute: pickedTime.minute,
          showConfirmation: true,
        );
      } catch (e) {
        if (mounted) {
          setState(() {
            _isNotificationEnabled = oldState;
            _reminderTime = oldTime;
          });
          UIHelper.showErrorSnackBar(
            context,
            'toast_reminder_schedule_failed'.trParams({'error': '$e'}),
          );
        }
      }
    } else {
      if (mounted) {
        setState(() => _isNotificationEnabled = false);
      }
      try {
        await prefs.setBool('use_notifications', false);
        await _notificationService.cancelAll();
        if (mounted) {
          UIHelper.showInfoSnackBar(context, 'toast_reminder_disabled'.tr);
        }
      } catch (e) {
        debugPrint('Daily reminder cancel error: $e');
      }
    }
  }

  Future<void> _changeReminderTimeOnly() async {
    if (!_isNotificationEnabled) {
      await _handleDailyReminderToggle(true);
      return;
    }
    _triggerHaptic();
    final pickedTime = await _showTimePickerSheet(_reminderTime);
    if (pickedTime == null || !mounted) return;

    final prefs = await SharedPreferences.getInstance();
    setState(() => _reminderTime = pickedTime);
    await prefs.setInt('reminder_hour', pickedTime.hour);
    await prefs.setInt('reminder_minute', pickedTime.minute);
    await _notificationService.init();
    await _notificationService.scheduleDailyReminder(
      hour: pickedTime.hour,
      minute: pickedTime.minute,
      showConfirmation: true,
    );
  }

  Future<TimeOfDay?> _showTimePickerSheet(TimeOfDay initialTime) async {
    TimeOfDay tempTime = initialTime;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF121214) : Colors.white;
    final cardBg = isDark ? const Color(0xFF202024) : const Color(0xFFF4F4F5);
    final borderColor = isDark ? _darkBorder : _lightBorder;

    return showModalBottomSheet<TimeOfDay>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSheetDragHandle(isDark),
                  const SizedBox(height: 12),
                  _buildSheetHeader(
                    context: ctx,
                    title: 'pref_reminder_time'.tr,
                    subtitle: '',
                    isDark: isDark,
                  ),
                  const SizedBox(height: 16),
                  Container(
                    height: 180,
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: borderColor, width: 0.8),
                    ),
                    child: CupertinoDatePicker(
                      mode: CupertinoDatePickerMode.time,
                      initialDateTime: DateTime(
                        2026,
                        1,
                        1,
                        initialTime.hour,
                        initialTime.minute,
                      ),
                      use24hFormat: true,
                      onDateTimeChanged: (DateTime newDateTime) {
                        tempTime = TimeOfDay(
                          hour: newDateTime.hour,
                          minute: newDateTime.minute,
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(ctx),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: isDark
                                  ? _textPrimaryDark
                                  : _textPrimaryLight,
                              side: BorderSide(color: borderColor, width: 1),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              'common_cancel'.tr,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: ElevatedButton(
                            onPressed: () => Navigator.pop(ctx, tempTime),
                            style: ElevatedButton.styleFrom(
                              backgroundColor:
                                  isDark ? _pastelLime : _darkSurface,
                              foregroundColor:
                                  isDark ? _textOnPastel : Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              'common_save'.tr,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showBudgetSheet() {
    _triggerHaptic();
    final controller = TextEditingController(
      text: _monthlyBudget > 0 ? _monthlyBudget.toInt().toString() : '',
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF121214) : Colors.white;
    final cardBg = isDark ? const Color(0xFF202024) : const Color(0xFFF4F4F5);
    final borderColor = isDark ? _darkBorder : _lightBorder;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: sheetBg,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSheetDragHandle(isDark),
                    const SizedBox(height: 12),
                    _buildSheetHeader(
                      context: ctx,
                      title: ToneManager.t('budget_title'),
                      subtitle: ToneManager.t('budget_subtitle'),
                      isDark: isDark,
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Nominal Target Bulanan',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? _textSecondaryDark
                            : _textSecondaryLight,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: borderColor, width: 1),
                      ),
                      child: TextField(
                        controller: controller,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        autofocus: true,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color:
                              isDark ? _textPrimaryDark : _textPrimaryLight,
                        ),
                        decoration: InputDecoration(
                          prefixText: 'Rp ',
                          prefixStyle: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: isDark
                                ? _pastelLime
                                : _textPrimaryLight,
                          ),
                          hintText: 'Contoh: 2000000',
                          hintStyle: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: isDark
                                ? _textSecondaryDark
                                : _textSecondaryLight,
                          ),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(ctx),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: isDark
                                    ? _textPrimaryDark
                                    : _textPrimaryLight,
                                side: BorderSide(color: borderColor, width: 1),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: const Text(
                                'Batal',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: ElevatedButton(
                              onPressed: () async {
                                final budget =
                                    double.tryParse(controller.text.trim()) ??
                                        0.0;
                                final prefs =
                                    await SharedPreferences.getInstance();
                                await prefs.setDouble(
                                  '${_uid}_monthly_budget',
                                  budget,
                                );
                                HomeScreen.monthlyBudgetNotifier.value = budget;
                                if (mounted) {
                                  setState(() => _monthlyBudget = budget);
                                }
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor:
                                    isDark ? _pastelLime : _darkSurface,
                                foregroundColor:
                                    isDark ? _textOnPastel : Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: const Text(
                                'Simpan',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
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
      },
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 400), controller.dispose);
    });
  }

  void _showThemeSelectorSheet() {
    _triggerHaptic();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF121214) : Colors.white;
    final cardBg = isDark ? const Color(0xFF202024) : const Color(0xFFF4F4F5);
    final borderColor = isDark ? _darkBorder : _lightBorder;

    final options = [
      (
        mode: ThemeMode.system,
        title: 'pref_theme_system'.tr,
        icon: CupertinoIcons.circle_lefthalf_fill,
      ),
      (
        mode: ThemeMode.light,
        title: 'pref_theme_light'.tr,
        icon: CupertinoIcons.sun_max_fill,
      ),
      (
        mode: ThemeMode.dark,
        title: 'pref_theme_dark'.tr,
        icon: CupertinoIcons.moon_fill,
      ),
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: ValueListenableBuilder<ThemeMode>(
                valueListenable: ThemeManager.notifier,
                builder: (context, currentMode, _) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildSheetDragHandle(isDark),
                      const SizedBox(height: 12),
                      _buildSheetHeader(
                        context: ctx,
                        title: 'pref_appearance'.tr,
                        subtitle: '',
                        isDark: isDark,
                      ),
                      const SizedBox(height: 14),
                      ...options.map((opt) {
                        final isSelected = currentMode == opt.mode;
                        return _buildSelectableOptionCard(
                          isDark: isDark,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          icon: opt.icon,
                          title: opt.title,
                          isSelected: isSelected,
                          onTap: () async {
                            _triggerHaptic();
                            await ThemeManager.setThemeMode(opt.mode);
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                        );
                      }),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  void _showPerformanceSelectorSheet() {
    _triggerHaptic();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF121214) : Colors.white;
    final cardBg = isDark ? const Color(0xFF202024) : const Color(0xFFF4F4F5);
    final borderColor = isDark ? _darkBorder : _lightBorder;

    final chipInfo =
        '${PerformanceService.detectedChipName}${PerformanceService.totalRamMb > 0 ? ' • ${(PerformanceService.totalRamMb / 1024).toStringAsFixed(1)} GB RAM' : ''}';

    final options = [
      (
        mode: GraphicMode.auto,
        title: 'pref_gfx_auto'.tr,
        subtitle: PerformanceService.isLowMidEndDetected
            ? 'pref_gfx_auto_lite'.tr
            : 'pref_gfx_auto_full'.tr,
        icon: CupertinoIcons.gauge,
        badge: 'pref_gfx_recommended'.tr,
      ),
      (
        mode: GraphicMode.quality,
        title: 'pref_gfx_full'.tr,
        subtitle: 'pref_gfx_full_sub'.tr,
        icon: CupertinoIcons.layers_alt,
        badge: null,
      ),
      (
        mode: GraphicMode.performance,
        title: 'pref_gfx_lite'.tr,
        subtitle: 'pref_gfx_lite_sub'.tr,
        icon: CupertinoIcons.bolt_fill,
        badge: null,
      ),
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return Container(
              decoration: BoxDecoration(
                color: sheetBg,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildSheetDragHandle(isDark),
                      const SizedBox(height: 12),
                      _buildSheetHeader(
                        context: sheetCtx,
                        title: 'pref_graphics'.tr,
                        subtitle: chipInfo,
                        isDark: isDark,
                      ),
                      const SizedBox(height: 14),
                      ...options.map((opt) {
                        final isSelected =
                            PerformanceService.currentMode == opt.mode;
                        return _buildSelectableOptionCard(
                          isDark: isDark,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          icon: opt.icon,
                          title: opt.title,
                          subtitle: opt.subtitle,
                          badge: opt.badge,
                          isSelected: isSelected,
                          onTap: () async {
                            _triggerHaptic();
                            await PerformanceService.setGraphicMode(opt.mode);
                            if (sheetCtx.mounted) setSheetState(() {});
                            if (mounted) setState(() {});
                            if (sheetCtx.mounted) Navigator.pop(sheetCtx);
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
      },
    );
  }

  Future<void> _checkAndShowSurvey() async {
    _triggerHaptic();
    if (_isCheckingSurvey || _isSurveyOpen) return;

    _isCheckingSurvey = true;
    bool isLoadingDialogOpen = false;

    if (mounted) {
      isLoadingDialogOpen = true;
      UIHelper.showLoadingDialog(context, message: 'Memeriksa kriteria...');
    }

    try {
      final results = await Future.wait([
        widget.initialSurveyConfig != null
            ? Future.value(widget.initialSurveyConfig)
            : FirebaseFirestore.instance
                .collection('app_config')
                .doc('survey')
                .get()
                .then((doc) => doc.exists
                    ? SurveyConfigModel.fromJson(doc.data()!)
                    : null),
        FirebaseFirestore.instance.collection('users').doc(_uid).get(),
        FirebaseFirestore.instance
            .collection('transactions')
            .where('createdBy', isEqualTo: _uid)
            .count()
            .get(),
      ]);

      final config = results[0] as SurveyConfigModel?;
      final userDoc = results[1] as DocumentSnapshot;
      final txCountResult = results[2] as AggregateQuerySnapshot;

      if (mounted && isLoadingDialogOpen) {
        isLoadingDialogOpen = false;
        Navigator.of(context, rootNavigator: true).pop();
      }

      if (config == null || !config.isAvailable) {
        if (mounted) {
          UIHelper.showInfoDialog(
            context,
            'Survei Ditutup',
            'Survei saat ini sedang ditutup. Nantikan jadwal berikutnya.',
          );
        }
        return;
      }

      if (!userDoc.exists) return;
      final userData = userDoc.data() as Map<String, dynamic>;
      final bool alreadyDone = userData['surveyDone'] ?? false;

      if (alreadyDone) {
        if (mounted) {
          UIHelper.showInfoDialog(
            context,
            'Sudah Berpartisipasi',
            'Kamu sudah mengisi survei ini sebelumnya. Terima kasih atas masukannya.',
          );
        }
        return;
      }

      final DateTime createdAt =
          (userData['createdAt'] as Timestamp?)?.toDate() ??
              FirebaseAuth.instance.currentUser?.metadata.creationTime ??
              DateTime.now();
      final accountAgeDays =
          (DateTime.now().difference(createdAt).inHours / 24).ceil();
      final minAge = config.minAccountAgeDays;

      if (accountAgeDays < minAge) {
        if (mounted) {
          UIHelper.showInfoDialog(
            context,
            'Belum Memenuhi Syarat',
            'Akun perlu aktif minimal $minAge hari untuk mengisi survei (usia akun saat ini: $accountAgeDays hari).',
          );
        }
        return;
      }

      final txCount = txCountResult.count ?? 0;
      final minTx = config.minTransactions;

      if (txCount < minTx) {
        if (mounted) {
          UIHelper.showInfoDialog(
            context,
            'Belum Memenuhi Syarat',
            'Diperlukan minimal $minTx transaksi tercatat untuk mengisi survei (saat ini: $txCount transaksi).',
          );
        }
        return;
      }

      if (mounted && !_isSurveyOpen) {
        _isSurveyOpen = true;
        await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => const ExperienceSurveySheet(),
        );
        _isSurveyOpen = false;
      }
    } catch (e) {
      if (mounted) {
        if (isLoadingDialogOpen) {
          isLoadingDialogOpen = false;
          Navigator.of(context, rootNavigator: true).pop();
        }
        UIHelper.showErrorSnackBar(
          context,
          'toast_survey_load_failed'.trParams({'error': '$e'}),
        );
      }
    } finally {
      _isCheckingSurvey = false;
    }
  }

  Future<void> _handleSignOut() async {
    _triggerHaptic();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(ToneManager.t('dialog_logout_title')),
        content: Text(ToneManager.t('dialog_logout_msg')),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              ToneManager.t('dialog_no'),
              style: TextStyle(
                color: isDark ? Colors.white70 : _darkSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ToneManager.t('dialog_yes')),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      if (mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      await _authService.signOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? _darkSurface : _lightSurface;
    final borderColor = isDark ? _darkBorder : _lightBorder;
    final textPrimary = isDark ? _textPrimaryDark : _textPrimaryLight;
    final textSecondary = isDark ? _textSecondaryDark : _textSecondaryLight;
    final user = FirebaseAuth.instance.currentUser;

    return ValueListenableBuilder<AppTone>(
      valueListenable: ToneManager.notifier,
      builder: (context, activeTone, _) {
        final isEn = activeTone == AppTone.english;
        return Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          appBar: AppBar(
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            leadingWidth: 60,
            leading: Navigator.canPop(context)
                ? Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Center(
                      child: Semantics(
                        button: true,
                        label: 'Kembali',
                        child: InkWell(
                          onTap: () {
                            _triggerHaptic();
                            Navigator.pop(context);
                          },
                          customBorder: const CircleBorder(),
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Center(
                              child: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? _darkSurfaceRaised
                                      : const Color(0xFFF4F4F5),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  CupertinoIcons.arrow_left,
                                  size: 18,
                                  color: isDark
                                      ? Colors.white
                                      : _darkSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : null,
            centerTitle: true,
            title: Text(
              isEn ? 'Profile' : 'Profil',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: textPrimary,
              ),
            ),
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Profile Header Card (Clickable -> Edit Profile, AppliQ Style)
                  Material(
                    color: cardBg,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(color: borderColor, width: 0.8),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () async {
                        _triggerHaptic();
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const EditProfileScreen(),
                          ),
                        );
                        if (mounted) setState(() {});
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            _buildAvatar(user, isDark),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 8,
                                    runSpacing: 4,
                                    children: [
                                      Text(
                                        (user?.displayName?.trim().isNotEmpty ==
                                                true)
                                            ? user!.displayName!.trim()
                                            : 'Pengguna',
                                        style: TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -0.3,
                                          color: textPrimary,
                                        ),
                                      ),
                                      if (widget.isAdmin)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? _darkSurfaceRaised
                                                : const Color(0xFFF4F4F5),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                              color: borderColor,
                                              width: 0.8,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                widget.isSuperAdmin
                                                    ? CupertinoIcons.star_fill
                                                    : CupertinoIcons
                                                        .shield_lefthalf_fill,
                                                size: 10,
                                                color: isDark
                                                    ? (widget.isSuperAdmin
                                                        ? _pastelAmber
                                                        : _pastelSky)
                                                    : const Color(0xFF3F3F46),
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                widget.isSuperAdmin
                                                    ? 'Owner'
                                                    : 'Admin',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: isDark
                                                      ? (widget.isSuperAdmin
                                                          ? _pastelAmber
                                                          : _pastelSky)
                                                      : const Color(0xFF3F3F46),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    (user?.email?.isNotEmpty == true)
                                        ? user!.email!
                                        : 'Kelola profil & akun',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              CupertinoIcons.chevron_right,
                              size: 15,
                              color: textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // 2. Admin Controls Card (Only for Admin / Owner)
                  if (widget.isAdmin) ...[
                    const SizedBox(height: 12),
                    _buildSectionCard(
                      cardBg: cardBg,
                      borderColor: borderColor,
                      children: [
                        _buildTile(
                          icon: CupertinoIcons.slider_horizontal_3,
                          iconColor: _pastelAmber,
                          title: 'Admin Control Tools',
                          caption: 'Maintenance & Broadcast',
                          isDark: isDark,
                          showChevron: true,
                          onTap: () {
                            _triggerHaptic();
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const AdminToolsScreen(),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 12),

                  // 3. Grouped Settings Section 1: Preferences & Finance
                  _buildSectionCard(
                    cardBg: cardBg,
                    borderColor: borderColor,
                    children: [
                      _buildTile(
                        icon: CupertinoIcons.lock_shield,
                        iconColor: _pastelMint,
                        title: isEn ? 'Biometric Lock' : 'Kunci Sidik Jari/Wajah',
                        isDark: isDark,
                        onTap: () => _toggleBiometric(!_isBiometricEnabled),
                        trailing: _buildCustomSwitch(
                          value: _isBiometricEnabled,
                          isDark: isDark,
                          onChanged: _toggleBiometric,
                        ),
                      ),
                      _buildDivider(borderColor),
                      _buildTile(
                        icon: CupertinoIcons.chart_pie,
                        iconColor: _pastelLime,
                        title: isEn ? 'Monthly Budget' : 'Target Budget Bulanan',
                        trailingText: _monthlyBudget > 0
                            ? CurrencyFormatter.formatCurrency(_monthlyBudget)
                            : (isEn ? 'Not set' : 'Belum diatur'),
                        isDark: isDark,
                        showChevron: true,
                        onTap: _showBudgetSheet,
                      ),
                      _buildDivider(borderColor),
                      _buildTile(
                        icon: CupertinoIcons.bell_fill,
                        iconColor: _pastelSky,
                        title: isEn ? 'Daily Reminder' : 'Pengingat Harian',
                        caption: _isNotificationEnabled
                            ? (isEn
                                ? 'Every day at ${_reminderTime.format(context)} (tap to edit)'
                                : 'Setiap pukul ${_reminderTime.format(context)} (ketuk ubah jam)')
                            : null,
                        isDark: isDark,
                        onTap: _changeReminderTimeOnly,
                        trailing: _buildCustomSwitch(
                          value: _isNotificationEnabled,
                          isDark: isDark,
                          onChanged: _handleDailyReminderToggle,
                        ),
                      ),
                      _buildDivider(borderColor),
                      _buildTile(
                        icon: CupertinoIcons.bolt_horizontal_circle,
                        iconColor: _pastelSky,
                        title: 'auto_bank_title'.tr,
                        trailingText: _getAutoBankLabel(),
                        isDark: isDark,
                        showChevron: true,
                        onTap: _showAutoBankSheet,
                      ),
                      _buildDivider(borderColor),
                      ValueListenableBuilder<ThemeMode>(
                        valueListenable: ThemeManager.notifier,
                        builder: (context, themeMode, _) {
                          return _buildTile(
                            icon: CupertinoIcons.moon,
                            iconColor: _pastelAmber,
                            title: isEn ? 'Appearance' : 'Tampilan',
                            trailingText: _getThemeModeLabel(themeMode),
                            isDark: isDark,
                            showChevron: true,
                            onTap: _showThemeSelectorSheet,
                          );
                        },
                      ),
                      _buildDivider(borderColor),
                      _buildTile(
                        icon: CupertinoIcons.gauge,
                        iconColor: _pastelLavender,
                        title: isEn
                            ? 'Graphics & Performance'
                            : 'Grafis & Performa',
                        trailingText: _getShortPerformanceLabel(),
                        isDark: isDark,
                        showChevron: true,
                        onTap: _showPerformanceSelectorSheet,
                      ),
                      _buildDivider(borderColor),
                      _buildTile(
                        icon: CupertinoIcons.globe,
                        iconColor: _pastelMint,
                        title: isEn ? 'Language' : 'Bahasa',
                        trailingText: isEn ? 'English' : 'Indonesia',
                        isDark: isDark,
                        showChevron: true,
                        onTap: _showLanguageSelectorSheet,
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  // 4. Grouped Settings Section 2: Support & Info
                  _buildSectionCard(
                    cardBg: cardBg,
                    borderColor: borderColor,
                    children: [
                      _buildTile(
                        icon: CupertinoIcons.question_circle,
                        iconColor: _pastelLavender,
                        title: isEn ? 'Help' : 'Bantuan',
                        isDark: isDark,
                        showChevron: true,
                        onTap: () {
                          _triggerHaptic();
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const HelpScreen(),
                            ),
                          );
                        },
                      ),
                      _buildDivider(borderColor),
                      _buildTile(
                        icon: CupertinoIcons.doc_text,
                        iconColor: _pastelSky,
                        title: isEn ? 'Feedback Survey' : 'Survei Kepuasan',
                        isDark: isDark,
                        showChevron: true,
                        onTap: _checkAndShowSurvey,
                      ),
                      _buildDivider(borderColor),
                      _buildTile(
                        icon: CupertinoIcons.info_circle,
                        iconColor: _pastelLime,
                        title: isEn ? 'About App' : 'Tentang Aplikasi',
                        isDark: isDark,
                        showChevron: true,
                        onTap: () {
                          _triggerHaptic();
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const AboutScreen(),
                            ),
                          );
                        },
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  // 5. Log Out Pill Button (AppliQ Style)
                  Material(
                    color: isDark ? _darkSurfaceRaised : _darkSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(100),
                      side: BorderSide(
                        color: isDark ? _darkBorder : Colors.transparent,
                        width: 0.8,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _handleSignOut,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 50),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 14,
                            horizontal: 20,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                CupertinoIcons.square_arrow_right,
                                color: isDark
                                    ? const Color(0xFFF87171)
                                    : const Color(0xFFEF4444),
                                size: 17,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  ToneManager.t('profile_logout'),
                                  style: TextStyle(
                                    color: isDark
                                        ? const Color(0xFFF87171)
                                        : const Color(0xFFEF4444),
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14.5,
                                    letterSpacing: -0.2,
                                  ),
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
            ),
          ),
        );
      },
    );
  }

  Widget _buildAvatar(User? user, bool isDark) {
    final photoUrl = user?.photoURL;
    final name = user?.displayName?.trim() ?? '';
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'U';

    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isDark ? _darkSurfaceRaised : const Color(0xFFF4F4F5),
        border: Border.all(
          color: isDark ? _darkBorder : _lightBorder,
          width: 0.8,
        ),
      ),
      child: ClipOval(
        child: (photoUrl != null && photoUrl.isNotEmpty)
            ? Image(
                image: ResizeImage(NetworkImage(photoUrl), width: 144),
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Center(
                  child: Text(
                    initial,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: isDark ? _textPrimaryDark : _textPrimaryLight,
                    ),
                  ),
                ),
              )
            : Center(
                child: Text(
                  initial,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: isDark ? _textPrimaryDark : _textPrimaryLight,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildSectionCard({
    required Color cardBg,
    required Color borderColor,
    required List<Widget> children,
  }) {
    return Material(
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: borderColor, width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }

  Widget _buildTile({
    required IconData icon,
    required String title,
    required bool isDark,
    Color? iconColor,
    String? caption,
    String? trailingText,
    Widget? trailing,
    bool showChevron = false,
    VoidCallback? onTap,
  }) {
    final textPrimary = isDark ? _textPrimaryDark : _textPrimaryLight;
    final textSecondary = isDark ? _textSecondaryDark : _textSecondaryLight;
    final effectiveIconColor =
        isDark ? (iconColor ?? _textSecondaryDark) : _textSecondaryLight;

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: effectiveIconColor,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: textPrimary,
                      ),
                    ),
                    if (caption != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        caption,
                        style: TextStyle(
                          fontSize: 12,
                          color: textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailingText != null) ...[
                const SizedBox(width: 12),
                Text(
                  trailingText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: textSecondary,
                  ),
                ),
                if (showChevron) const SizedBox(width: 6),
              ],
              if (trailing != null) trailing,
              if (showChevron)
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

  Widget _buildCustomSwitch({
    required bool value,
    required bool isDark,
    required ValueChanged<bool> onChanged,
  }) {
    return Transform.scale(
      scale: 0.85,
      child: CupertinoSwitch(
        value: value,
        activeTrackColor: isDark ? _pastelLime : _darkSurface,
        inactiveTrackColor:
            isDark ? const Color(0xFF65656E) : const Color(0xFF8E8E93),
        thumbColor: isDark
            ? (value ? _textOnPastel : Colors.white)
            : Colors.white,
        onChanged: onChanged,
      ),
    );
  }

  Widget _buildDivider(Color color) {
    return Divider(height: 1, thickness: 0.8, indent: 50, color: color);
  }

  Widget _buildSheetDragHandle(bool isDark) {
    return Center(
      child: Container(
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF3F3F46) : const Color(0xFFD4D4D8),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

  Widget _buildSheetHeader({
    required BuildContext context,
    required String title,
    required String subtitle,
    required bool isDark,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: isDark ? _textPrimaryDark : _textPrimaryLight,
                ),
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isDark ? _textSecondaryDark : _textSecondaryLight,
                  ),
                ),
              ],
            ],
          ),
        ),
        IconButton(
          tooltip: 'common_close'.tr,
          icon: const Icon(CupertinoIcons.xmark_circle_fill, size: 22),
          color: isDark ? _textSecondaryDark : _textSecondaryLight,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }

  Widget _buildSelectableOptionCard({
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required IconData icon,
    required String title,
    String? subtitle,
    required bool isSelected,
    required VoidCallback onTap,
    String? badge,
  }) {
    final textPrimary = isDark ? _textPrimaryDark : _textPrimaryLight;
    final textSecondary = isDark ? _textSecondaryDark : _textSecondaryLight;
    final hasSub = subtitle != null && subtitle.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: isSelected
            ? (isDark ? _darkSurfaceRaised : const Color(0xFFE4E4E7))
            : cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: isSelected
                ? (isDark ? Colors.white : _darkSurface)
                : borderColor,
            width: isSelected ? 1.3 : 0.8,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 14,
              vertical: hasSub ? 12 : 14,
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 19,
                  color: isSelected ? textPrimary : textSecondary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: textPrimary,
                            ),
                          ),
                          if (badge != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF3F3F46)
                                    : const Color(0xFFD4D4D8),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                badge,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: textPrimary,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (hasSub) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected
                        ? (isDark ? Colors.white : _darkSurface)
                        : Colors.transparent,
                    border: Border.all(
                      color: isSelected ? Colors.transparent : textSecondary,
                      width: 1.4,
                    ),
                  ),
                  child: isSelected
                      ? Icon(
                          CupertinoIcons.checkmark_alt,
                          size: 13,
                          color: isDark ? _darkSurface : Colors.white,
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
