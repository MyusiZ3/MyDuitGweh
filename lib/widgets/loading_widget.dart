import 'package:flutter/material.dart';

class LoadingWidget extends StatefulWidget {
  final double size;
  const LoadingWidget({super.key, this.size = 24});

  @override
  State<LoadingWidget> createState() => _LoadingWidgetState();
}

class _LoadingWidgetState extends State<LoadingWidget>
    with TickerProviderStateMixin {
  late AnimationController _dotsController;
  late AnimationController _pulseController;
  late Animation<double> _pulseOpacity;
  late Animation<double> _pulseScale;

  @override
  void initState() {
    super.initState();
    // Dots wave loop
    _dotsController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();

    // Relaxed gentle pulse for element_logo
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);

    _pulseOpacity = Tween<double>(begin: 0.25, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _pulseScale = Tween<double>(begin: 0.96, end: 1.04).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _dotsController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dotColor = isDark ? Colors.white : const Color(0xFF18181B);

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Logo with pulsing element_logo accent
          SizedBox(
            width: 84,
            height: 84,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Image.asset(
                  'assets/images/logo_loading.png',
                  width: 84,
                  height: 84,
                  cacheWidth: 168,
                  cacheHeight: 168,
                  fit: BoxFit.contain,
                ),
                ScaleTransition(
                  scale: _pulseScale,
                  child: FadeTransition(
                    opacity: _pulseOpacity,
                    child: Image.asset(
                      'assets/images/element_logo_aligned.png',
                      width: 84,
                      height: 84,
                      cacheWidth: 168,
                      cacheHeight: 168,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) => Image.asset(
                        'assets/images/element_logo.png',
                        width: 84,
                        height: 84,
                        cacheWidth: 168,
                        cacheHeight: 168,
                        fit: BoxFit.contain,
                        errorBuilder: (c, e, s) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          // Monochrome Loading Dots
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(3, (index) {
              return _Dot(
                controller: _dotsController,
                delay: index * 0.2,
                color: dotColor,
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  final AnimationController controller;
  final double delay;
  final Color color;

  const _Dot(
      {required this.controller, required this.delay, required this.color});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          height: 7,
          width: 7,
          decoration: BoxDecoration(
            color: color.withOpacity(0.25 +
                (0.75 * (1.0 - (controller.value - delay).abs().clamp(0, 1)))),
            shape: BoxShape.circle,
          ),
        );
      },
    );
  }
}
