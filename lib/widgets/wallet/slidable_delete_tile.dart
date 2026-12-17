import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import '../../utils/app_theme.dart';

class SlidableDeleteTile extends StatefulWidget {
  final Widget child;
  final VoidCallback onDelete;
  final VoidCallback? onEdit;

  const SlidableDeleteTile({
    super.key,
    required this.child,
    required this.onDelete,
    this.onEdit,
  });

  @override
  State<SlidableDeleteTile> createState() => _SlidableDeleteTileState();
}

class _SlidableDeleteTileState extends State<SlidableDeleteTile>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  double _dragOffset = 0.0;
  bool _hasHapticked = false;

  double get _maxDragDistance => widget.onEdit != null ? 112.0 : 64.0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _animation = Tween<double>(begin: 0.0, end: 0.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _open() {
    if (!_hasHapticked) {
      HapticFeedback.lightImpact();
      _hasHapticked = true;
    }
    setState(() {
      _animation =
          Tween<double>(begin: _dragOffset, end: -_maxDragDistance).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
      );
    });
    _controller.forward(from: 0.0).then((_) {
      if (mounted) {
        setState(() => _dragOffset = -_maxDragDistance);
      }
    });
  }

  void _close() {
    _hasHapticked = false;
    setState(() {
      _animation = Tween<double>(begin: _dragOffset, end: 0.0).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
      );
    });
    _controller.forward(from: 0.0).then((_) {
      if (mounted) {
        setState(() => _dragOffset = 0.0);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final showActions = _dragOffset < 0 || _controller.isAnimating;
    final cardBgColor = isDark ? AppColors.surfaceDark : AppColors.surface;
    final editBtnBg =
        isDark ? AppColors.surfaceVariantDark : const Color(0xFF18181B);
    final editBtnIcon = isDark ? AppColors.textPrimaryDark : Colors.white;
    final deleteBtnBg = isDark ? AppColors.expense : const Color(0xFFEF4444);

    return ClipRect(
      child: Stack(
        children: [
          // Action Buttons Layer (revealed on the right)
          if (showActions)
            Positioned.fill(
              child: Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.onEdit != null) ...[
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            _close();
                            widget.onEdit!();
                          },
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: editBtnBg,
                              shape: BoxShape.circle,
                              border: isDark
                                  ? Border.all(
                                      color: AppColors.borderDark,
                                      width: 0.8,
                                    )
                                  : null,
                            ),
                            child: Icon(
                              CupertinoIcons.pencil,
                              color: editBtnIcon,
                              size: 17,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          _close();
                          widget.onDelete();
                        },
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: deleteBtnBg,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            CupertinoIcons.trash_fill,
                            color: Colors.white,
                            size: 17,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // Sliding Front Card
          AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final offset =
                  _controller.isAnimating ? _animation.value : _dragOffset;
              return Transform.translate(
                offset: Offset(offset, 0),
                child: Container(
                  color: offset < 0 ? cardBgColor : Colors.transparent,
                  child: child,
                ),
              );
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: (details) {
                setState(() {
                  _dragOffset += details.delta.dx;
                  if (_dragOffset > 0) {
                    _dragOffset = 0;
                  } else if (_dragOffset < -_maxDragDistance) {
                    // Damping resistance when dragging past max distance
                    final overflow = -_dragOffset - _maxDragDistance;
                    _dragOffset = -_maxDragDistance - (overflow * 0.25);
                  }

                  if (_dragOffset < -14 && !_hasHapticked) {
                    HapticFeedback.selectionClick();
                    _hasHapticked = true;
                  }
                });
              },
              onHorizontalDragEnd: (details) {
                final velocity = details.primaryVelocity ?? 0.0;
                // Responsive trigger threshold: open on light swipe (-14px) or quick drag (-80px/s velocity)
                if (_dragOffset < -14 || velocity < -80) {
                  _open();
                } else {
                  _close();
                }
              },
              onTap: () {
                if (_dragOffset < 0) {
                  _close();
                }
              },
              child: widget.child,
            ),
          ),
        ],
      ),
    );
  }
}
