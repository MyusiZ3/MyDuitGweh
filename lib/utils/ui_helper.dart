import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'dart:ui' as ui;
import '../utils/app_theme.dart';
import '../utils/tone_dictionary.dart';
import '../utils/navigator_key.dart';
import '../services/performance_service.dart';

class UIHelper {
  static OverlayEntry? _connectivityOverlayEntry;

  static void showSuccessSnackBar(BuildContext context, String message) {
    _showTopToast(context, message, AppColors.income,
        CupertinoIcons.check_mark_circled_solid);
  }

  static void showErrorSnackBar(BuildContext context, String message) {
    _showTopToast(context, message, AppColors.expense, CupertinoIcons.info);
  }

  static void showInfoSnackBar(BuildContext context, String message) {
    _showTopToast(context, message, Colors.blueGrey, CupertinoIcons.info);
  }

  static void showGlobalInfoToast(String message,
      {Color color = Colors.blueGrey,
      IconData icon = CupertinoIcons.shield_fill}) {
    final ctx = navigatorKey.currentContext;
    if (ctx != null) {
      _showTopToast(ctx, message, color, icon);
    } else if (navigatorKey.currentState?.overlay != null) {
      _showTopToast(navigatorKey.currentContext ?? ctx!, message, color, icon);
    }
  }

  static void _showTopToast(
      BuildContext context, String message, Color color, IconData icon) {
    try {
      OverlayState? overlay;
      if (context.mounted) {
        overlay = Overlay.maybeOf(context);
      }
      overlay ??= navigatorKey.currentState?.overlay;

      if (overlay == null) {
        debugPrint(
            '--- UIHelper: Overlay is NULL. Cannot show toast: $message');
        return;
      }

      HapticFeedback.lightImpact();

      late OverlayEntry overlayEntry;

      overlayEntry = OverlayEntry(
        builder: (context) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final toastBg =
              isDark ? const Color(0xCC1C1C1E) : const Color(0xEEF8F9FA);
          final textColor = isDark ? Colors.white : const Color(0xFF18181B);
          final borderColor = isDark
              ? Colors.white.withOpacity(0.14)
              : Colors.black.withOpacity(0.08);

          return Positioned(
            top: MediaQuery.of(context).padding.top + 18,
            left: 20,
            right: 20,
            child: Material(
              color: Colors.transparent,
              child: TweenAnimationBuilder<double>(
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutBack,
                tween: Tween(begin: 0.0, end: 1.0),
                builder: (context, value, child) {
                  return Transform.translate(
                    offset: Offset(0, -40 * (1 - value)),
                    child: Transform.scale(
                      scale: 0.92 + (0.08 * value),
                      child: Opacity(
                        opacity: value.clamp(0.0, 1.0),
                        child: child,
                      ),
                    ),
                  );
                },
                child: Align(
                  alignment: Alignment.topCenter,
                  child: GestureDetector(
                    onTap: () {
                      if (overlayEntry.mounted) {
                        overlayEntry.remove();
                      }
                    },
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(100),
                      child: PerformanceService.isBlurEnabled
                          ? BackdropFilter(
                              filter:
                                  ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 6),
                                decoration: BoxDecoration(
                                  color: toastBg,
                                  borderRadius: BorderRadius.circular(100),
                                  border: Border.all(
                                      color: borderColor, width: 1.0),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black
                                          .withOpacity(isDark ? 0.35 : 0.08),
                                      blurRadius: 16,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: color.withOpacity(0.15),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(icon, color: color, size: 14),
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        message,
                                        style: TextStyle(
                                          color: textColor,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                ),
                              ),
                            )
                          : Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 6),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF1C1C22)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(100),
                                border:
                                    Border.all(color: borderColor, width: 1.0),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black
                                        .withOpacity(isDark ? 0.25 : 0.06),
                                    blurRadius: 8,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: color.withOpacity(0.15),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(icon, color: color, size: 14),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      message,
                                      style: TextStyle(
                                        color: textColor,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                ],
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );

      overlay.insert(overlayEntry);
      Future.delayed(const Duration(seconds: 3), () {
        if (overlayEntry.mounted) {
          overlayEntry.remove();
        }
      });
    } catch (e) {
      debugPrint('--- UIHelper: Error showing toast: $e');
    }
  }

  static void showNoInternetOverlay() {
    final context = navigatorKey.currentContext;
    if (context == null || _connectivityOverlayEntry != null) return;

    final overlay = Overlay.of(context);
    _connectivityOverlayEntry = OverlayEntry(
      builder: (context) => Positioned(
        bottom: MediaQuery.of(context).padding.bottom + 16,
        left: 20,
        right: 20,
        child: Material(
          color: Colors.transparent,
          child: TweenAnimationBuilder<double>(
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeOutBack,
            tween: Tween(begin: 0.0, end: 1.0),
            builder: (context, value, child) {
              return Transform.translate(
                offset: Offset(0, 100 * (1 - value)),
                child: Opacity(
                  opacity: value.clamp(0.0, 1.0),
                  child: child,
                ),
              );
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: BoxDecoration(
                color: const Color(0xF2D32F2F), // 0.95 opacity red
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0x33FFFFFF), width: 1),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x4D000000),
                    blurRadius: 10,
                    offset: Offset(0, 5),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: const BoxDecoration(
                      color: Colors.white24,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(CupertinoIcons.wifi_exclamationmark,
                        color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          ToneManager.t('offline_mode_title'),
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                          ),
                        ),
                        Text(
                          ToneManager.t('offline_mode_msg'),
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    overlay.insert(_connectivityOverlayEntry!);
  }

  static void hideNoInternetOverlay() {
    if (_connectivityOverlayEntry != null) {
      _connectivityOverlayEntry?.remove();
      _connectivityOverlayEntry = null;

      // Show success toast when back online
      final context = navigatorKey.currentContext;
      if (context != null) {
        showSuccessSnackBar(context, ToneManager.t('online_mode_msg'));
      }
    }
  }

  static Future<bool?> showConfirmDialog({
    required BuildContext context,
    required String title,
    required String message,
    String? confirmText,
    String? cancelText,
    bool isDangerous = true,
  }) {
    return showCupertinoDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (context) => CupertinoAlertDialog(
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.4,
          ),
        ),
        content: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            message,
            style: const TextStyle(
              fontSize: 13,
              height: 1.35,
              letterSpacing: -0.2,
            ),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.pop(context, false);
            },
            child: Text(
              cancelText ?? ToneManager.t('dialog_no'),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w400,
                color: Color(0xFF60A5FA),
              ),
            ),
          ),
          CupertinoDialogAction(
            isDestructiveAction: isDangerous,
            onPressed: () {
              HapticFeedback.lightImpact();
              Navigator.pop(context, true);
            },
            child: Text(
              confirmText ?? ToneManager.t('dialog_yes'),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: isDangerous
                    ? const Color(0xFFFF746C)
                    : const Color(0xFF60A5FA),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Future<T?> showPremiumDialog<T>({
    required BuildContext context,
    required Widget child,
    bool barrierDismissible = true,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1C1C22) : Colors.white;
    final borderColor = isDark
        ? Colors.white.withOpacity(0.08)
        : Colors.black.withOpacity(0.06);

    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierLabel: '',
      barrierColor: Colors.black.withOpacity(isDark ? 0.6 : 0.4),
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (context, anim1, anim2) => Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 28),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: PerformanceService.isBlurEnabled
                ? BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                    child: Container(
                      padding: const EdgeInsets.all(28),
                      decoration: BoxDecoration(
                        color: cardBg.withOpacity(isDark ? 0.94 : 0.96),
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(color: borderColor, width: 1),
                        boxShadow: [
                          BoxShadow(
                            color:
                                Colors.black.withOpacity(isDark ? 0.35 : 0.1),
                            blurRadius: 24,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: child,
                      ),
                    ),
                  )
                : Container(
                    padding: const EdgeInsets.all(28),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: borderColor, width: 1),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(isDark ? 0.25 : 0.08),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: child,
                    ),
                  ),
          ),
        ),
      ),
      transitionBuilder: (context, anim1, anim2, child) => ScaleTransition(
        scale: CurvedAnimation(parent: anim1, curve: Curves.easeOutBack),
        child: FadeTransition(opacity: anim1, child: child),
      ),
    );
  }

  static Future<void> showInfoDialog(
      BuildContext context, String title, String message) {
    return showCupertinoDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (context) => CupertinoAlertDialog(
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.4,
          ),
        ),
        content: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            message,
            style: const TextStyle(
              fontSize: 13,
              height: 1.35,
              letterSpacing: -0.2,
            ),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.pop(context);
            },
            child: Text(
              ToneManager.t('info_button'),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Color(0xFF007AFF),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static void showLoadingDialog(BuildContext context, {String? message}) {
    final effectiveMessage = message ?? ToneManager.t('loading_msg');
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1C1C22) : Colors.white;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Center(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: PerformanceService.isBlurEnabled
              ? BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 32, vertical: 24),
                    decoration: BoxDecoration(
                      color: cardBg.withOpacity(isDark ? 0.92 : 0.95),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: isDark
                            ? Colors.white.withOpacity(0.08)
                            : Colors.black.withOpacity(0.06),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(isDark ? 0.35 : 0.1),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CupertinoActivityIndicator(radius: 16),
                        const SizedBox(height: 16),
                        Text(
                          effectiveMessage,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: isDark
                                ? Colors.white70
                                : const Color(0xFF3F3F46),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withOpacity(0.08)
                          : Colors.black.withOpacity(0.06),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(isDark ? 0.25 : 0.08),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CupertinoActivityIndicator(radius: 16),
                      const SizedBox(height: 16),
                      Text(
                        effectiveMessage,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color:
                              isDark ? Colors.white70 : const Color(0xFF3F3F46),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  static Future<void> showAiMaintenanceDialog(BuildContext context) {
    return showPremiumDialog(
        context: context,
        child: Builder(builder: (dialogContext) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: AppColors.expense.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const Icon(CupertinoIcons.hammer_fill,
                      color: AppColors.expense, size: 40),
                ],
              ),
              const SizedBox(height: 24),
              Text(ToneManager.t('ai_maint_title'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1)),
              const SizedBox(height: 12),
              Text(ToneManager.t('ai_maint_msg'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: Theme.of(context).hintColor,
                      fontSize: 14,
                      height: 1.6,
                      fontWeight: FontWeight.w500)),
              const SizedBox(height: 32),
              InkWell(
                onTap: () =>
                    Navigator.of(dialogContext, rootNavigator: true).pop(),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    color: AppColors.expense,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                          color: AppColors.expense.withOpacity(0.3),
                          blurRadius: 15,
                          offset: const Offset(0, 5)),
                    ],
                  ),
                  child: Center(
                    child: Text(ToneManager.t('ai_maint_button'),
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 14)),
                  ),
                ),
              ),
            ],
          );
        }));
  }

  static void showToneSelector(BuildContext context) {
    showPremiumBottomSheet(
      context: context,
      child: ValueListenableBuilder<AppTone>(
        valueListenable: ToneManager.notifier,
        builder: (context, currentTone, child) {
          final isDark = Theme.of(context).brightness == Brightness.dark;

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 36,
                height: 5,
                decoration: BoxDecoration(
                  color: Theme.of(context).dividerColor.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(2.5),
                ),
              ),
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          ToneManager.t('tone_selector_title'),
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -1.0,
                            color:
                                Theme.of(context).textTheme.titleLarge?.color,
                          ),
                        ),
                        Material(
                          color: isDark
                              ? Colors.white.withOpacity(0.08)
                              : Colors.black.withOpacity(0.05),
                          shape: const CircleBorder(),
                          child: InkWell(
                            onTap: () => Navigator.pop(context),
                            customBorder: const CircleBorder(),
                            child: const Padding(
                              padding: EdgeInsets.all(8.0),
                              child: Icon(CupertinoIcons.xmark, size: 20),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      ToneManager.t('tone_selector_subtitle'),
                      style: TextStyle(
                        fontSize: 14,
                        color: Theme.of(context).hintColor,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withOpacity(0.08)
                          : Colors.black.withOpacity(0.06),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    children: ToneManager.supportedLanguages
                        .asMap()
                        .entries
                        .map((entry) {
                      final index = entry.key;
                      final t = entry.value;
                      final isSelected = currentTone == t;
                      final activeColor = _getToneColor(t);
                      final isLast =
                          index == ToneManager.supportedLanguages.length - 1;

                      return Column(
                        children: [
                          Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: () async {
                                await ToneManager.setTone(t);
                                await Future.delayed(
                                    const Duration(milliseconds: 150));
                                if (context.mounted) {
                                  Navigator.pop(context);
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 14),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: activeColor.withOpacity(0.18),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Icon(
                                        _getToneIcon(t),
                                        color: activeColor,
                                        size: 18,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _getToneTitle(t),
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 15,
                                              letterSpacing: -0.2,
                                              color: isSelected
                                                  ? (isDark
                                                      ? Colors.white
                                                      : Colors.black)
                                                  : Theme.of(context)
                                                      .textTheme
                                                      .bodyLarge
                                                      ?.color,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            _getToneDescription(t),
                                            style: TextStyle(
                                              fontSize: 12,
                                              color:
                                                  Theme.of(context).hintColor,
                                              fontWeight: FontWeight.w400,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (isSelected) ...[
                                      const SizedBox(width: 8),
                                      const Icon(
                                        CupertinoIcons.checkmark,
                                        color: Color(0xFF60A5FA),
                                        size: 20,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (!isLast)
                            Divider(
                              height: 1,
                              thickness: 0.8,
                              indent: 64,
                              color: isDark
                                  ? Colors.white.withOpacity(0.08)
                                  : Colors.black.withOpacity(0.06),
                            ),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              ),
              const SizedBox(height: 28),
            ],
          );
        },
      ),
    );
  }

  static String _getToneTitle(AppTone tone) {
    switch (tone) {
      case AppTone.english:
        return 'English';
      case AppTone.normal:
      case AppTone.genZ:
      case AppTone.milenial:
      case AppTone.boomer:
      case AppTone.pasangan:
        return 'Bahasa Indonesia';
    }
  }

  static IconData _getToneIcon(AppTone tone) {
    switch (tone) {
      case AppTone.english:
        return CupertinoIcons.globe;
      case AppTone.normal:
      case AppTone.genZ:
      case AppTone.milenial:
      case AppTone.boomer:
      case AppTone.pasangan:
        return CupertinoIcons.globe;
    }
  }

  static Color _getToneColor(AppTone tone) {
    switch (tone) {
      case AppTone.english:
        return const Color(0xFF9EF5CF);
      case AppTone.normal:
      case AppTone.genZ:
      case AppTone.milenial:
      case AppTone.boomer:
      case AppTone.pasangan:
        return const Color(0xFF60A5FA);
    }
  }

  static Future<T?> showPremiumBottomSheet<T>({
    required BuildContext context,
    required Widget child,
    bool isScrollControlled = true,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: isScrollControlled,
      elevation: 0,
      showDragHandle: false,
      builder: (ctx) {
        final useBlur = PerformanceService.isBlurEnabled;
        final sheetContent = SafeArea(
          bottom: false,
          child: Container(
            margin: EdgeInsets.fromLTRB(
                16, 0, 16, MediaQuery.of(ctx).padding.bottom + 16),
            decoration: BoxDecoration(
              color: useBlur
                  ? Theme.of(ctx).cardColor.withOpacity(0.8)
                  : Theme.of(ctx).cardColor,
              borderRadius: BorderRadius.circular(32),
              border: Border.all(
                  color: Theme.of(ctx)
                      .dividerColor
                      .withOpacity(useBlur ? 0.1 : 0.08),
                  width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(useBlur ? 0.12 : 0.08),
                  blurRadius: useBlur ? 32 : 12,
                  offset: const Offset(0, 6),
                )
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: child,
            ),
          ),
        );

        if (!useBlur) return sheetContent;

        return BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: sheetContent,
        );
      },
    );
  }

  static String _getToneDescription(AppTone tone) {
    switch (tone) {
      case AppTone.english:
        return 'Use English across the app';
      case AppTone.normal:
      case AppTone.genZ:
      case AppTone.milenial:
      case AppTone.boomer:
      case AppTone.pasangan:
        return 'Gunakan Bahasa Indonesia di seluruh aplikasi';
    }
  }
}
