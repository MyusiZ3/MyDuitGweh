import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../utils/app_theme.dart';
import '../services/performance_service.dart';
import '../services/receipt_ocr_service.dart';
import 'home_screen.dart';
import 'wallet_screen.dart';
import 'add_transaction_screen.dart';
import 'colab_screen.dart';
import 'report_screen.dart';
import 'receipt_scanner_screen.dart';
import 'receipt_review_screen.dart';
import '../l10n/app_strings.dart';
import '../utils/ui_helper.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/notification_permission_floating_card.dart';
import '../utils/tone_dictionary.dart';

class MainNav extends StatefulWidget {
  const MainNav({super.key});

  static MainNavState? of(BuildContext context) =>
      context.findAncestorStateOfType<MainNavState>();

  @override
  State<MainNav> createState() => MainNavState();
}

class MainNavState extends State<MainNav> with SingleTickerProviderStateMixin {
  static const MethodChannel _shareChannel =
      MethodChannel('com.myduitgweh/share_intent');

  int _currentIndex = 0;
  int _prevIndex = 0;
  late final AnimationController _pillMorphController;

  @override
  void initState() {
    super.initState();
    _pillMorphController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
      value: 1.0,
      animationBehavior: AnimationBehavior.preserve,
    );
    _initShareIntentListener();
  }

  void _initShareIntentListener() {
    _shareChannel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedImages') {
        final raw = call.arguments;
        if (raw is List) {
          final files = raw
              .whereType<String>()
              .where((p) => p.isNotEmpty)
              .map((p) => XFile(p))
              .toList();
          if (files.isNotEmpty && mounted) {
            _processReceiptImages(files, useAi: true);
          }
        }
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final raw = await _shareChannel.invokeMethod('getInitialSharedImages');
        if (raw is List) {
          final files = raw
              .whereType<String>()
              .where((p) => p.isNotEmpty)
              .map((p) => XFile(p))
              .toList();
          if (files.isNotEmpty && mounted) {
            _processReceiptImages(files, useAi: true);
          }
        }
      } catch (e) {
        debugPrint('ShareIntent init error: $e');
      }
    });
  }

  @override
  void dispose() {
    _shareChannel.setMethodCallHandler(null);
    _pillMorphController.dispose();
    super.dispose();
  }

  // Keys to communicate with Screens
  final GlobalKey<WalletScreenState> _walletKey =
      GlobalKey<WalletScreenState>();
  final GlobalKey<ColabScreenState> _colabKey = GlobalKey<ColabScreenState>();

  void startOCRScan() {
    _startOCRScan();
  }

  void setTab(int index) {
    if (index < 0 || index >= _screenBuilders.length) return;
    final isFirstActivation = !_activatedIndices.contains(index);
    _triggerNavTransition(index, isFirstActivation: isFirstActivation);
    setState(() {
      _activatedIndices.add(index);
      _currentIndex = index;
    });
  }

  void _triggerNavTransition(int newIndex, {bool isFirstActivation = false}) {
    if (newIndex == _currentIndex) return;
    _prevIndex = _currentIndex;
    final useFluid = PerformanceService.isBlurEnabled;
    if (kDebugMode) {
      debugPrint(
        '[NavMorph] $_prevIndex -> $newIndex | mode=${PerformanceService.currentMode.name} | fluid=$useFluid',
      );
    }
    if (useFluid) {
      _pillMorphController.forward(from: 0.0);
      if (isFirstActivation) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _currentIndex == newIndex) {
            _pillMorphController.forward(from: 0.0);
          }
        });
      }
    } else {
      _pillMorphController.value = 1.0;
    }
  }

  final Set<int> _activatedIndices = {0};

  late final List<WidgetBuilder> _screenBuilders = [
    (ctx) => const HomeScreen(),
    (ctx) => WalletScreen(key: _walletKey),
    (ctx) => ColabScreen(key: _colabKey),
    (ctx) => const ReportScreen(),
  ];

  void _onTabTapped(int index) {
    if (index < 0 || index >= _screenBuilders.length) return;

    // Reset screen search if we are leaving them
    if (_currentIndex == 1 && index != 1) {
      _walletKey.currentState?.resetSearch();
    }
    if (_currentIndex == 2 && index != 2) {
      _colabKey.currentState?.resetSearch();
    }

    final isFirstActivation = !_activatedIndices.contains(index);
    _triggerNavTransition(index, isFirstActivation: isFirstActivation);
    setState(() {
      _activatedIndices.add(index);
      _currentIndex = index;
    });
  }

  void showAddTransaction() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const AddTransactionScreen(),
    );
  }

  static const List<_NavItemData> _navItems = [
    _NavItemData(
      label: 'Home',
      activeIcon: Icons.home_rounded,
      inactiveIcon: Icons.home_rounded,
    ),
    _NavItemData(
      label: 'Wallet',
      activeIcon: Icons.wallet_rounded,
      inactiveIcon: Icons.wallet_outlined,
    ),
    _NavItemData(
      label: 'Collab',
      activeIcon: CupertinoIcons.person_2_fill,
      inactiveIcon: CupertinoIcons.person_2_fill,
    ),
    _NavItemData(
      label: 'Report',
      activeIcon: Icons.bar_chart_rounded,
      inactiveIcon: Icons.bar_chart_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isKeyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;

    return Stack(
      children: [
        Scaffold(
          resizeToAvoidBottomInset: false,
          extendBody: true, // Content flows behind the floating navbar
          body: Stack(
            children: [
              IndexedStack(
                index: _currentIndex,
                children: List.generate(
                  _screenBuilders.length,
                  (index) => _activatedIndices.contains(index)
                      ? _screenBuilders[index](context)
                      : const SizedBox.shrink(),
                ),
              ),

              // Bottom Gradient Fade (Modern Polish)
              if (!isKeyboardOpen)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  height: 150,
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Theme.of(context)
                                .scaffoldBackgroundColor
                                .withOpacity(0.0),
                            Theme.of(context)
                                .scaffoldBackgroundColor
                                .withOpacity(0.8),
                            Theme.of(context).scaffoldBackgroundColor,
                          ],
                          stops: const [0.0, 0.6, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          bottomNavigationBar: isKeyboardOpen
              ? const SizedBox.shrink()
              : SafeArea(
                  bottom: true,
                  child: RepaintBoundary(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          height: 58,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 5),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xF218181B), // 0.95 opacity solid
                            borderRadius: BorderRadius.circular(40),
                            border: Border.all(
                              color:
                                  const Color(0x1FFFFFFF), // 0.12 opacity white
                              width: 1,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x59000000), // 0.35 opacity black
                                blurRadius: 10,
                                offset: Offset(0, 6),
                              ),
                            ],
                          ),
                          child: ValueListenableBuilder<bool>(
                            valueListenable:
                                PerformanceService.isBlurEnabledNotifier,
                            builder: (context, isQualityEnabled, _) {
                              return _buildNavBarContent(
                                  context, isQualityEnabled);
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
        // Overlays everything including BottomNavigationBar
        const NotificationPermissionFloatingCard(),
      ],
    );
  }

  Widget _buildNavBarContent(BuildContext context, bool isQualityEnabled) {
    final useFluidMorph = isQualityEnabled;

    if (!useFluidMorph) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(
          _navItems.length,
          (index) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: _buildNavItem(index, drawOwnActivePill: true),
          ),
        ),
      );
    }

    // Total inner width is constant: 1 active (106+4) + 3 inactive (3*(40+4)) = 242px
    const double totalInnerWidth = 242.0;
    const double pillWidth = 106.0;
    const double pillHeight = 40.0;
    const double stepWidth = 44.0;

    return SizedBox(
      width: totalInnerWidth,
      height: 46,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          // 1. Subtle dark circular wells for inactive items
          Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(
              _navItems.length,
              (index) {
                final isActive = _currentIndex == index;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeInOutCubic,
                    width: isActive ? pillWidth : 40,
                    height: pillHeight,
                    decoration: BoxDecoration(
                      color: isActive
                          ? Colors.transparent
                          : const Color(0xFF27272A),
                      borderRadius: BorderRadius.circular(30),
                    ),
                  ),
                );
              },
            ),
          ),

          // 2. True Fluid Liquid / Metaball Morph White Pill
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _pillMorphController,
                builder: (context, _) {
                  return CustomPaint(
                    painter: _FluidLiquidPillPainter(
                      progress: _pillMorphController.value,
                      fromIndex: _prevIndex,
                      toIndex: _currentIndex,
                      pillWidth: pillWidth,
                      pillHeight: pillHeight,
                      stepWidth: stepWidth,
                      totalWidth: totalInnerWidth,
                    ),
                  );
                },
              ),
            ),
          ),

          // 3. Interactive Icon + Label Layer synced with liquid arrival
          AnimatedBuilder(
            animation: _pillMorphController,
            builder: (context, _) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(
                  _navItems.length,
                  (index) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: _buildNavItem(
                      index,
                      drawOwnActivePill: false,
                      morphProgress: _pillMorphController.value,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem(
    int index, {
    required bool drawOwnActivePill,
    double morphProgress = 1.0,
  }) {
    final item = _navItems[index];
    final isActive = _currentIndex == index;

    // Smoothly blend icon color & label opacity as the liquid pill arrives
    final double activeReveal = drawOwnActivePill
        ? (isActive ? 1.0 : 0.0)
        : isActive
            ? Curves.easeOutCubic.transform(
                ((morphProgress - 0.18) / 0.65).clamp(0.0, 1.0),
              )
            : (index == _prevIndex
                ? (1.0 - (morphProgress / 0.35).clamp(0.0, 1.0))
                : 0.0);

    final iconColor = Color.lerp(
      const Color(0xFFA1A1AA),
      const Color(0xFF09090B),
      activeReveal,
    )!;

    Widget iconWidget;
    if (index == 0) {
      iconWidget = CustomHomeIcon(
        size: 22,
        color: iconColor,
      );
    } else {
      iconWidget = Icon(
        isActive ? item.activeIcon : item.inactiveIcon,
        size: 22,
        color: iconColor,
      );
    }

    return GestureDetector(
      onTap: () => _onTabTapped(index),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: Duration(milliseconds: drawOwnActivePill ? 240 : 420),
        curve: Curves.easeInOutCubic,
        width: isActive ? 106 : 40,
        height: 40,
        decoration: drawOwnActivePill
            ? BoxDecoration(
                color: isActive ? Colors.white : const Color(0xFF27272A),
                borderRadius: BorderRadius.circular(30),
              )
            : null,
        child: Center(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              iconWidget,
              if (isActive) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Opacity(
                    opacity: activeReveal.clamp(0.0, 1.0),
                    child: Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF09090B),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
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

  Future<void> _startOCRScan() async {
    // Navigate to our custom scanner lens
    final dynamic result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ReceiptScannerScreen()),
    );

    if (result == null) return;

    final List<XFile> imageFiles = [];
    bool useAi = true;

    if (result is Map) {
      final rawImages = result['images'];
      if (rawImages is List) {
        for (final f in rawImages) {
          if (f is XFile) imageFiles.add(f);
        }
      }
      final singleImage = result['image'];
      if (singleImage is XFile) {
        imageFiles.add(singleImage);
      }
      useAi = result['useAi'] ?? true;
    } else if (result is XFile) {
      imageFiles.add(result);
    }

    if (imageFiles.isEmpty) return;
    await _processReceiptImages(imageFiles, useAi: useAi);
  }

  Future<void> _processReceiptImages(
    List<XFile> imageFiles, {
    bool useAi = true,
  }) async {
    if (imageFiles.isEmpty || !mounted) return;

    // Load AI Config (SecureStorage first, SharedPreferences fallback)
    final prefs = await SharedPreferences.getInstance();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    const secureStorage = FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true),
    );
    String? secureApiKey;
    try {
      if (uid != null) {
        secureApiKey = await secureStorage.read(key: 'user_ai_api_key_$uid');
      }
      secureApiKey ??= await secureStorage.read(key: 'user_ai_api_key');
    } catch (_) {}

    final String? customApiKey =
        (secureApiKey != null && secureApiKey.isNotEmpty)
            ? secureApiKey
            : ((uid != null
                    ? (prefs.getString('user_ai_api_key_$uid') ??
                        prefs.getString('${uid}_user_ai_api_key'))
                    : null) ??
                prefs.getString('user_ai_api_key'));
    final String? apiPlatform = (uid != null
            ? (prefs.getString('user_ai_api_platform_$uid') ??
                prefs.getString('${uid}_user_ai_api_platform'))
            : null) ??
        prefs.getString('user_ai_api_platform');

    // We can reuse the AddTransactionScreen logic or call OCR here
    // Let's show a loading state
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => Center(
        child: Material(
          // Ensure styles from the theme carry through
          color: Colors.transparent,
          child: Container(
            width: 280,
            padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(28),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(
                      Theme.of(context).brightness == Brightness.dark
                          ? 0.4
                          : 0.12),
                  blurRadius: 30,
                  offset: const Offset(0, 15),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 44,
                  height: 44,
                  child: CircularProgressIndicator(
                    strokeWidth: 3.5,
                    valueColor:
                        AlwaysStoppedAnimation<Color>(AppColors.primary),
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  ToneManager.t('scan_loading_title'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: Theme.of(context).textTheme.titleLarge?.color,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  ToneManager.t('scan_loading_msg'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    color: Theme.of(context).textTheme.bodySmall?.color,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final ocrService = ReceiptOCRService();
    try {
      final List<ReceiptData> validReceipts = [];
      for (final file in imageFiles) {
        final data = await ocrService.scanReceiptFromFile(
          file,
          useAi: useAi,
          customApiKey: customApiKey,
          apiPlatform: apiPlatform,
        );
        if (data != null &&
            ((data.amount != null && data.amount! > 0) ||
                data.items.isNotEmpty)) {
          validReceipts.add(data);
        }
      }

      if (!mounted) return;
      Navigator.pop(context); // close loader

      if (validReceipts.isEmpty) {
        UIHelper.showInfoDialog(
          context,
          'review_not_detected_title'.tr,
          'review_not_detected_msg'.tr,
        );
        return;
      }

      // Open Itemized Receipt Review Screen
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ReceiptReviewScreen(receipts: validReceipts),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.pop(context); // close loader
      UIHelper.showErrorSnackBar(context, 'Error: $e');
    } finally {
      ocrService.dispose();
    }
  }
}

class _NavItemData {
  final String label;
  final IconData activeIcon;
  final IconData inactiveIcon;

  const _NavItemData({
    required this.label,
    required this.activeIcon,
    required this.inactiveIcon,
  });
}

class CustomHomeIcon extends StatelessWidget {
  final double size;
  final Color color;

  const CustomHomeIcon({
    super.key,
    this.size = 22,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _HomeIconPainter(color: color),
      ),
    );
  }
}

class _HomeIconPainter extends CustomPainter {
  final Color color;

  _HomeIconPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final w = size.width;
    final h = size.height;

    final path = Path();
    // Rounded top roof peak
    path.moveTo(w * 0.40, h * 0.13);
    path.quadraticBezierTo(w * 0.50, h * 0.04, w * 0.60, h * 0.13);

    // Right roof slope & rounded eave
    path.lineTo(w * 0.90, h * 0.38);
    path.quadraticBezierTo(w * 0.96, h * 0.43, w * 0.96, h * 0.50);

    // Right wall & rounded bottom right corner
    path.lineTo(w * 0.96, h * 0.88);
    path.quadraticBezierTo(w * 0.96, h * 0.95, w * 0.88, h * 0.95);

    // Bottom right to door
    path.lineTo(w * 0.63, h * 0.95);

    // Shorter door cutout
    path.lineTo(w * 0.63, h * 0.65);
    path.arcToPoint(
      Offset(w * 0.37, h * 0.65),
      radius: Radius.circular(w * 0.13),
      clockwise: false,
    );
    path.lineTo(w * 0.37, h * 0.95);

    // Bottom left corner & wall
    path.lineTo(w * 0.12, h * 0.95);
    path.quadraticBezierTo(w * 0.04, h * 0.95, w * 0.04, h * 0.88);

    // Left wall & rounded left eave
    path.lineTo(w * 0.04, h * 0.50);
    path.quadraticBezierTo(w * 0.04, h * 0.43, w * 0.10, h * 0.38);

    path.close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _HomeIconPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Draws a fluid liquid-morphing white pill using asymmetric leading/trailing
/// curves and a smooth cubic-bezier metaball waist pinch mid-flight.
class _FluidLiquidPillPainter extends CustomPainter {
  final double progress;
  final int fromIndex;
  final int toIndex;
  final double pillWidth;
  final double pillHeight;
  final double stepWidth;
  final double totalWidth;

  const _FluidLiquidPillPainter({
    required this.progress,
    required this.fromIndex,
    required this.toIndex,
    required this.pillWidth,
    required this.pillHeight,
    required this.stepWidth,
    required this.totalWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.clamp(0.0, 1.0);
    final fromLeft = fromIndex * stepWidth + 2.0;
    final fromRight = fromLeft + pillWidth;
    final toLeft = toIndex * stepWidth + 2.0;
    final toRight = toLeft + pillWidth;

    double currentLeft;
    double currentRight;

    if (fromIndex == toIndex || t >= 1.0) {
      currentLeft = toLeft;
      currentRight = toRight;
    } else {
      // Leading edge shoots ahead smoothly; trailing edge holds back like
      // liquid surface tension before flowing & snapping into destination.
      final leadRaw = (t / 0.62).clamp(0.0, 1.0);
      final leadT = Curves.easeOutCubic.transform(leadRaw);
      final trailRaw = ((t - 0.22) / 0.78).clamp(0.0, 1.0);
      final trailT = Curves.easeInOutCubicEmphasized.transform(trailRaw);

      if (toIndex > fromIndex) {
        currentRight = ui.lerpDouble(fromRight, toRight, leadT)!;
        currentLeft = ui.lerpDouble(fromLeft, toLeft, trailT)!;
      } else {
        currentLeft = ui.lerpDouble(fromLeft, toLeft, leadT)!;
        currentRight = ui.lerpDouble(fromRight, toRight, trailT)!;
      }

      currentLeft = currentLeft.clamp(2.0, totalWidth - pillWidth - 2.0);
      currentRight =
          currentRight.clamp(currentLeft + pillHeight, totalWidth - 2.0);
    }

    final width = currentRight - currentLeft;
    final stretchExtra = (width - pillWidth).clamp(0.0, totalWidth);
    final morphWave = math.sin(t * math.pi);

    // Organic metaball waist pinch proportional to liquid stretch
    final pinchFactor =
        ((stretchExtra / 52.0) + morphWave * 0.30).clamp(0.0, 1.0);
    final pinch = (fromIndex == toIndex || t >= 1.0) ? 0.0 : pinchFactor * 11.0;

    final top = (size.height - pillHeight) / 2.0;
    final bottom = top + pillHeight;
    final centerY = size.height / 2.0;
    final r = pillHeight / 2.0;

    final lx = currentLeft + r;
    final rx = currentRight - r;
    final mx = (lx + rx) / 2.0;
    final halfSpan = math.max(0.0, (rx - lx) / 2.0);

    final path = Path()..moveTo(lx, top);

    // Top edge: G1-smooth cubic S-curves forming a liquid waist pinch
    path.cubicTo(
      lx + halfSpan * 0.45,
      top,
      mx - halfSpan * 0.45,
      top + pinch,
      mx,
      top + pinch,
    );
    path.cubicTo(
      mx + halfSpan * 0.45,
      top + pinch,
      rx - halfSpan * 0.45,
      top,
      rx,
      top,
    );

    // Right semicircular cap
    path.arcTo(
      Rect.fromCircle(center: Offset(rx, centerY), radius: r),
      -math.pi / 2,
      math.pi,
      false,
    );

    // Bottom edge: mirrored liquid waist pinch
    path.cubicTo(
      rx - halfSpan * 0.45,
      bottom,
      mx + halfSpan * 0.45,
      bottom - pinch,
      mx,
      bottom - pinch,
    );
    path.cubicTo(
      mx - halfSpan * 0.45,
      bottom - pinch,
      lx + halfSpan * 0.45,
      bottom,
      lx,
      bottom,
    );

    // Left semicircular cap
    path.arcTo(
      Rect.fromCircle(center: Offset(lx, centerY), radius: r),
      math.pi / 2,
      math.pi,
      false,
    );
    path.close();

    // Soft white ambient glow that intensifies while morphing
    final glowPaint = Paint()
      ..color = Colors.white.withOpacity(0.16 + morphWave * 0.24)
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        6.0 + morphWave * 6.0,
      );
    canvas.drawPath(path, glowPaint);

    // Crisp liquid white fill
    final fillPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    canvas.drawPath(path, fillPaint);
  }

  @override
  bool shouldRepaint(covariant _FluidLiquidPillPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.fromIndex != fromIndex ||
        oldDelegate.toIndex != toIndex;
  }
}
