import 'dart:io';
import 'dart:ui';
import 'package:camera/camera.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../l10n/app_strings.dart';
import '../utils/app_theme.dart';
import '../utils/ui_helper.dart';
import '../services/performance_service.dart';

class ReceiptScannerScreen extends StatefulWidget {
  const ReceiptScannerScreen({super.key});

  @override
  State<ReceiptScannerScreen> createState() => _ReceiptScannerScreenState();
}

class _ReceiptScannerScreenState extends State<ReceiptScannerScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  bool _isInitializing = true;
  bool _isFlashOn = false;
  bool _isProcessing = false;

  bool _useAiAnalysis = true;
  bool _hasApiKey = false;
  bool _isBatchMode = false;
  final List<XFile> _batchImages = [];

  late AnimationController _animationController;
  late Animation<double> _scanLineAnimation;

  Widget _maybeBlur({
    required Widget child,
    double sigma = 12,
    BorderRadius? borderRadius,
  }) {
    if (!PerformanceService.isBlurEnabled) return child;
    return ClipRRect(
      borderRadius: borderRadius ?? BorderRadius.zero,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: child,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadApiConfig();
    _initializeCamera();

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);

    _scanLineAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
  }

  Future<void> _initializeCamera() async {
    try {
      await Future.delayed(const Duration(milliseconds: 300));

      _cameras = await availableCameras();
      if (_cameras.isEmpty) throw 'scan_no_camera'.tr;

      _controller = CameraController(
        _cameras.first,
        ResolutionPreset.ultraHigh,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

      await _controller!.initialize();
      try {
        await _controller!.setFlashMode(FlashMode.off);
        await _controller!.setFocusMode(FocusMode.auto);
      } catch (e) {
        debugPrint('Focus Mode Error: $e');
      }

      if (mounted) setState(() => _isInitializing = false);
    } catch (e) {
      debugPrint('Camera Error: $e');
      if (mounted) {
        String msg = e.toString();
        if (msg.contains('channel-error')) {
          msg = 'scan_cam_disconnected'.tr;
        }
        UIHelper.showErrorSnackBar(context, msg);
        Navigator.pop(context);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    _animationController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final CameraController? cameraController = _controller;
    if (cameraController == null || !cameraController.value.isInitialized) {
      return;
    }

    if (state == AppLifecycleState.inactive) {
      cameraController.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _initializeCamera();
    }
  }

  Future<void> _loadApiConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = FirebaseAuth.instance.currentUser?.uid;

    String? secureKey;
    try {
      if (uid != null) {
        secureKey = await _secureStorage.read(key: 'user_ai_api_key_$uid');
      }
      secureKey ??= await _secureStorage.read(key: 'user_ai_api_key');
    } catch (_) {}

    final fallbackKey = (uid != null
            ? (prefs.getString('user_ai_api_key_$uid') ??
                prefs.getString('${uid}_user_ai_api_key'))
            : null) ??
        prefs.getString('user_ai_api_key');

    final activeKey = (secureKey != null && secureKey.isNotEmpty)
        ? secureKey
        : fallbackKey;

    if (mounted) {
      setState(() {
        _hasApiKey = activeKey != null && activeKey.isNotEmpty;
        _useAiAnalysis = prefs.getBool('receipt_scanner_use_ai_mode') ?? true;
      });
    }
  }

  Future<void> _takePicture() async {
    if (_controller == null ||
        !_controller!.value.isInitialized ||
        _controller!.value.isTakingPicture ||
        _isProcessing) {
      return;
    }

    try {
      setState(() => _isProcessing = true);
      HapticFeedback.mediumImpact();

      final image = await _controller!.takePicture();
      if (!mounted) return;

      if (_isBatchMode) {
        setState(() {
          _batchImages.add(image);
          _isProcessing = false;
        });
      } else {
        Navigator.pop(context, {
          'images': [image],
          'useAi': _useAiAnalysis,
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isProcessing = false);
        UIHelper.showErrorSnackBar(
          context,
          'scan_capture_err'.trParams({'error': '$e'}),
        );
      }
    }
  }

  void _toggleFlash() async {
    if (_controller == null) return;
    try {
      HapticFeedback.selectionClick();
      _isFlashOn = !_isFlashOn;
      await _controller!
          .setFlashMode(_isFlashOn ? FlashMode.torch : FlashMode.off);
      setState(() {});
    } catch (e) {
      debugPrint('Flash Error: $e');
    }
  }

  Future<void> _pickFromGallery() async {
    if (_isProcessing) return;
    try {
      HapticFeedback.selectionClick();
      final ImagePicker picker = ImagePicker();
      final List<XFile> images = await picker.pickMultiImage(
        maxWidth: 1400,
        maxHeight: 1400,
        imageQuality: 85,
      );

      if (images.isNotEmpty && mounted) {
        if (_isBatchMode) {
          setState(() => _batchImages.addAll(images));
        } else {
          Navigator.pop(context, {
            'images': images,
            'useAi': _useAiAnalysis,
          });
        }
      }
    } catch (e) {
      if (mounted) {
        UIHelper.showErrorSnackBar(
          context,
          'scan_gallery_err'.trParams({'error': '$e'}),
        );
      }
    }
  }

  void _finishBatch() {
    if (_batchImages.isEmpty) return;
    HapticFeedback.mediumImpact();
    Navigator.pop(context, {
      'images': List<XFile>.from(_batchImages),
      'useAi': _useAiAnalysis,
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isInitializing) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: CupertinoActivityIndicator(
            radius: 13,
            color: Colors.white,
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Camera Preview with Tap-to-Focus
          GestureDetector(
            onTapDown: (TapDownDetails details) async {
              if (_controller == null || !_controller!.value.isInitialized) {
                return;
              }
              final screenSize = MediaQuery.of(context).size;
              final x = details.localPosition.dx / screenSize.width;
              final y = details.localPosition.dy / screenSize.height;
              try {
                await _controller!.setFocusPoint(Offset(x, y));
                await _controller!.setFocusMode(FocusMode.auto);
              } catch (e) {
                debugPrint('Tap to Focus Error: $e');
              }
            },
            child: _buildCameraPreview(),
          ),

          // 2. Minimalist Scanner Overlay
          _buildScannerOverlay(context),

          // 3. Top Header Bar
          _buildTopBar(context),

          // 4. Bottom Controls Bar
          _buildControls(context),

          // 5. Processing Overlay
          if (_isProcessing)
            Container(
              color: Colors.black.withOpacity(0.65),
              child: Center(
                child: _maybeBlur(
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 26, vertical: 22),
                    decoration: BoxDecoration(
                      color: PerformanceService.isBlurEnabled
                          ? const Color(0xCC141416)
                          : const Color(0xFF141416),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.white.withOpacity(0.14),
                        width: 0.9,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CupertinoActivityIndicator(
                          radius: 13,
                          color: AppColors.pastelLime,
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'scan_processing'.tr,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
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

  Widget _buildCameraPreview() {
    if (_controller == null || !_controller!.value.isInitialized) {
      return Container(color: Colors.black);
    }

    final size = MediaQuery.of(context).size;

    return SizedBox(
      width: size.width,
      height: size.height,
      child: ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: _controller!.value.previewSize!.height,
            height: _controller!.value.previewSize!.width,
            child: CameraPreview(_controller!),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;

    return Positioned(
      top: topPadding + 14,
      left: 20,
      right: 20,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _buildCircleAction(
            icon: _isFlashOn
                ? CupertinoIcons.bolt_fill
                : CupertinoIcons.bolt_slash,
            onTap: _toggleFlash,
            color: _isFlashOn
                ? AppColors.pastelLime
                : Colors.black.withOpacity(0.45),
            iconColor: _isFlashOn ? AppColors.textOnPastel : Colors.white,
            tooltip: 'scan_flash'.tr,
          ),
          _maybeBlur(
            borderRadius: BorderRadius.circular(100),
            child: GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _isBatchMode = !_isBatchMode);
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: _isBatchMode
                      ? AppColors.pastelLime
                      : (PerformanceService.isBlurEnabled
                          ? Colors.black.withOpacity(0.38)
                          : Colors.black.withOpacity(0.72)),
                  borderRadius: BorderRadius.circular(100),
                  border: Border.all(
                    color: _isBatchMode
                        ? Colors.transparent
                        : Colors.white.withOpacity(0.12),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _isBatchMode
                          ? CupertinoIcons.square_stack_3d_up_fill
                          : CupertinoIcons.doc_text_viewfinder,
                      size: 14,
                      color:
                          _isBatchMode ? AppColors.textOnPastel : Colors.white,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _isBatchMode ? 'scan_batch_mode'.tr : 'scan_title'.tr,
                      style: TextStyle(
                        color: _isBatchMode
                            ? AppColors.textOnPastel
                            : Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _buildCircleAction(
            icon: CupertinoIcons.xmark,
            onTap: () => Navigator.pop(context),
            color: Colors.black.withOpacity(0.45),
            iconColor: Colors.white,
            tooltip: 'common_close'.tr,
          ),
        ],
      ),
    );
  }

  Widget _buildScannerOverlay(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final rectWidth = size.width * 0.78;
    final rectHeight = size.height * 0.45;
    final accentColor = _useAiAnalysis ? AppColors.pastelLime : Colors.white;

    return Stack(
      children: [
        // Dark Mask + Clean Corner Brackets
        CustomPaint(
          painter: ScannerMaskPainter(bracketColor: accentColor),
          size: Size.infinite,
        ),

        // Subtle Sweeping Scan Line
        AnimatedBuilder(
          animation: _scanLineAnimation,
          builder: (context, child) {
            final rectLeft = (size.width - rectWidth) / 2;
            final rectTop = (size.height - rectHeight) / 2 - 42;

            return Positioned(
              top: rectTop + 10 + ((rectHeight - 20) * _scanLineAnimation.value),
              left: rectLeft + 14,
              right: rectLeft + 14,
              child: Container(
                height: 1.6,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(2),
                  gradient: LinearGradient(
                    colors: [
                      accentColor.withOpacity(0),
                      accentColor.withOpacity(0.85),
                      accentColor.withOpacity(0),
                    ],
                  ),
                ),
              ),
            );
          },
        ),

        // Quiet Minimal Hint Text
        Positioned(
          top: (size.height / 2) + (rectHeight / 2) - 22,
          left: 24,
          right: 24,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.55),
                borderRadius: BorderRadius.circular(100),
                border: Border.all(
                  color: Colors.white.withOpacity(0.10),
                  width: 0.7,
                ),
              ),
              child: Text(
                'scan_hint'.tr,
                style: TextStyle(
                  color: Colors.white.withOpacity(0.88),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -0.1,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildControls(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: EdgeInsets.only(
          top: 28,
          bottom: bottomInset > 0 ? bottomInset + 22 : 34,
          left: 24,
          right: 24,
        ),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.black.withOpacity(0.78),
            ],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_batchImages.isNotEmpty) ...[
              SizedBox(
                height: 54,
                child: Row(
                  children: [
                    Expanded(
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _batchImages.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (ctx, i) {
                          return Stack(
                            clipBehavior: Clip.none,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.file(
                                  File(_batchImages[i].path),
                                  width: 46,
                                  height: 54,
                                  fit: BoxFit.cover,
                                  cacheWidth: 100,
                                ),
                              ),
                              Positioned(
                                top: -4,
                                right: -4,
                                child: GestureDetector(
                                  onTap: () =>
                                      setState(() => _batchImages.removeAt(i)),
                                  child: Container(
                                    width: 18,
                                    height: 18,
                                    decoration: const BoxDecoration(
                                      color: Colors.black87,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      CupertinoIcons.xmark,
                                      size: 11,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    GestureDetector(
                      onTap: _finishBatch,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: AppColors.pastelLime,
                          borderRadius: BorderRadius.circular(100),
                        ),
                        child: Text(
                          'scan_batch_done'
                              .trParams({'count': '${_batchImages.length}'}),
                          style: const TextStyle(
                            color: AppColors.textOnPastel,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Left: Minimalist AI Mode Pill
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _BouncingScaleButton(
                      onTap: _showAiSourcePicker,
                      child: _maybeBlur(
                        borderRadius: BorderRadius.circular(100),
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: PerformanceService.isBlurEnabled
                                ? Colors.black.withOpacity(0.42)
                                : const Color(0xFF18181B),
                            borderRadius: BorderRadius.circular(100),
                            border: Border.all(
                              color: _useAiAnalysis
                                  ? AppColors.pastelLime.withOpacity(0.45)
                                  : Colors.white.withOpacity(0.14),
                              width: 0.9,
                            ),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: _useAiAnalysis
                                        ? AppColors.pastelLime
                                        : Colors.white38,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  _useAiAnalysis
                                      ? 'scan_ai_on'.tr
                                      : 'scan_ai_off'.tr,
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: _useAiAnalysis
                                        ? Colors.white
                                        : Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                const SizedBox(width: 12),

                // Center: Minimalist Pro Camera Shutter
                _BouncingScaleButton(
                  onTap: _takePicture,
                  child: Container(
                    width: 74,
                    height: 74,
                    padding: const EdgeInsets.all(4.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withOpacity(0.92),
                        width: 3,
                      ),
                    ),
                    child: Container(
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),

                const SizedBox(width: 12),

                // Right: Gallery Button
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _buildCircleAction(
                      icon: CupertinoIcons.photo,
                      onTap: _pickFromGallery,
                      color: Colors.black.withOpacity(0.45),
                      iconColor: Colors.white,
                      tooltip: 'scan_gallery'.tr,
                      size: 46,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _toggleAiMode(bool enable) async {
    HapticFeedback.selectionClick();
    setState(() {
      _useAiAnalysis = enable;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('receipt_scanner_use_ai_mode', enable);
  }

  void _showAiSourcePicker() {
    HapticFeedback.selectionClick();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final sheetBg = isDark ? const Color(0xFF141416) : Colors.white;
        final cardBg =
            isDark ? const Color(0xFF1C1C1F) : const Color(0xFFF4F4F5);
        final borderColor =
            isDark ? AppColors.borderDark : AppColors.borderLight;
        final textPrimary =
            isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
        final textSecondary =
            isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

        Widget buildOption({
          required IconData icon,
          required String title,
          required String subtitle,
          required bool isSelected,
          required VoidCallback onTap,
        }) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: isSelected
                  ? (isDark ? const Color(0xFF27272A) : const Color(0xFFE4E4E7))
                  : cardBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: isSelected
                      ? (isDark ? Colors.white : AppColors.textPrimary)
                      : borderColor,
                  width: isSelected ? 1.3 : 0.8,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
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
                      const SizedBox(width: 8),
                      Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isSelected
                              ? (isDark ? Colors.white : AppColors.textPrimary)
                              : Colors.transparent,
                          border: Border.all(
                            color: isSelected
                                ? Colors.transparent
                                : textSecondary,
                            width: 1.4,
                          ),
                        ),
                        child: isSelected
                            ? Icon(
                                CupertinoIcons.checkmark_alt,
                                size: 13,
                                color: isDark
                                    ? AppColors.textOnPastel
                                    : Colors.white,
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

        return Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: borderColor)),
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
                    'scan_ai_sheet_title'.tr,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  buildOption(
                    icon: _hasApiKey
                        ? CupertinoIcons.lock_fill
                        : CupertinoIcons.sparkles,
                    title: _hasApiKey
                        ? 'scan_ai_custom'.tr
                        : 'scan_ai_system'.tr,
                    subtitle: _hasApiKey
                        ? 'scan_ai_custom_sub'.tr
                        : 'scan_ai_system_sub'.tr,
                    isSelected: _useAiAnalysis,
                    onTap: () {
                      Navigator.pop(ctx);
                      _toggleAiMode(true);
                    },
                  ),
                  buildOption(
                    icon: CupertinoIcons.doc_text_viewfinder,
                    title: 'scan_ai_basic'.tr,
                    subtitle: 'scan_ai_basic_sub'.tr,
                    isSelected: !_useAiAnalysis,
                    onTap: () {
                      Navigator.pop(ctx);
                      _toggleAiMode(false);
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCircleAction({
    required IconData icon,
    required VoidCallback onTap,
    required Color color,
    Color iconColor = Colors.white,
    String? tooltip,
    double size = 44,
  }) {
    return _BouncingScaleButton(
      onTap: onTap,
      child: Tooltip(
        message: tooltip ?? '',
        child: _maybeBlur(
          borderRadius: BorderRadius.circular(size),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withOpacity(0.14),
                width: 0.8,
              ),
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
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
        scale: _isPressed ? 0.93 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

class ScannerMaskPainter extends CustomPainter {
  final Color bracketColor;

  ScannerMaskPainter({required this.bracketColor});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.black.withOpacity(0.62);

    final rectWidth = size.width * 0.78;
    final rectHeight = size.height * 0.45;
    final rectLeft = (size.width - rectWidth) / 2;
    final rectTop = (size.height - rectHeight) / 2 - 42;

    final scanRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(rectLeft, rectTop, rectWidth, rectHeight),
      const Radius.circular(22),
    );

    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Rect.fromLTWH(0, 0, size.width, size.height)),
        Path()..addRRect(scanRect),
      ),
      paint,
    );

    final borderPaint = Paint()
      ..color = bracketColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round;

    const cornerLength = 30.0;
    const radius = 22.0;
    final path = Path();

    // Top Left
    path.moveTo(rectLeft, rectTop + cornerLength);
    path.lineTo(rectLeft, rectTop + radius);
    path.quadraticBezierTo(rectLeft, rectTop, rectLeft + radius, rectTop);
    path.lineTo(rectLeft + cornerLength, rectTop);

    // Top Right
    path.moveTo(rectLeft + rectWidth - cornerLength, rectTop);
    path.lineTo(rectLeft + rectWidth - radius, rectTop);
    path.quadraticBezierTo(
        rectLeft + rectWidth, rectTop, rectLeft + rectWidth, rectTop + radius);
    path.lineTo(rectLeft + rectWidth, rectTop + cornerLength);

    // Bottom Right
    path.moveTo(rectLeft + rectWidth, rectTop + rectHeight - cornerLength);
    path.lineTo(rectLeft + rectWidth, rectTop + rectHeight - radius);
    path.quadraticBezierTo(rectLeft + rectWidth, rectTop + rectHeight,
        rectLeft + rectWidth - radius, rectTop + rectHeight);
    path.lineTo(rectLeft + rectWidth - cornerLength, rectTop + rectHeight);

    // Bottom Left
    path.moveTo(rectLeft + cornerLength, rectTop + rectHeight);
    path.lineTo(rectLeft + radius, rectTop + rectHeight);
    path.quadraticBezierTo(rectLeft, rectTop + rectHeight, rectLeft,
        rectTop + rectHeight - radius);
    path.lineTo(rectLeft, rectTop + rectHeight - cornerLength);

    canvas.drawPath(path, borderPaint);
  }

  @override
  bool shouldRepaint(covariant ScannerMaskPainter oldDelegate) =>
      oldDelegate.bracketColor != bracketColor;
}
