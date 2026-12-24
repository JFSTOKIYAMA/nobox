import 'package:flutter/material.dart';

/// Controller opsional untuk menggerakkan [SwipeToDismissWrapper] secara langsung
/// tanpa mendaftarkan GestureRecognizer tambahan yang dapat berebut arena dengan pinch-to-zoom.
class SwipeToDismissController extends ChangeNotifier {
  double _dragOffsetY = 0.0;
  bool _isDragging = false;
  VoidCallback? _onDismiss;

  double get dragOffsetY => _dragOffsetY;
  bool get isDragging => _isDragging;

  void startDrag() {
    if (!_isDragging) {
      _isDragging = true;
      notifyListeners();
    }
  }

  void updateDrag(double deltaY) {
    _isDragging = true;
    final next = (_dragOffsetY + deltaY).clamp(0.0, 600.0);
    if (next != _dragOffsetY) {
      _dragOffsetY = next;
      notifyListeners();
    }
  }

  void endDrag(double velocityY) {
    if (!_isDragging && _dragOffsetY == 0.0) return;
    if (_dragOffsetY > 90 || velocityY > 400) {
      _isDragging = false;
      _onDismiss?.call();
    } else {
      reset();
    }
  }

  void reset() {
    if (_dragOffsetY != 0.0 || _isDragging) {
      _dragOffsetY = 0.0;
      _isDragging = false;
      notifyListeners();
    }
  }
}

/// Pembungkus gestur geser ke bawah (swipe down) untuk menutup tampilan media
/// (foto atau video) dan langsung kembali ke layar obrolan.
class SwipeToDismissWrapper extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final VoidCallback? onDismiss;
  final ValueChanged<bool>? onDragStateChanged;
  final Color backgroundColor;
  final SwipeToDismissController? controller;

  const SwipeToDismissWrapper({
    super.key,
    required this.child,
    this.enabled = true,
    this.onDismiss,
    this.onDragStateChanged,
    this.backgroundColor = Colors.black,
    this.controller,
  });

  @override
  State<SwipeToDismissWrapper> createState() => _SwipeToDismissWrapperState();
}

class _SwipeToDismissWrapperState extends State<SwipeToDismissWrapper> {
  double _dragOffsetY = 0.0;
  bool _isDragging = false;
  int _activePointers = 0;

  @override
  void initState() {
    super.initState();
    widget.controller?._onDismiss = _handleDismiss;
    widget.controller?.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant SwipeToDismissWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_onControllerChanged);
      if (oldWidget.controller?._onDismiss == _handleDismiss) {
        oldWidget.controller?._onDismiss = null;
      }
      widget.controller?._onDismiss = _handleDismiss;
      widget.controller?.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onControllerChanged);
    if (widget.controller?._onDismiss == _handleDismiss) {
      widget.controller?._onDismiss = null;
    }
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted || widget.controller == null) return;
    final ctrl = widget.controller!;
    if (_dragOffsetY != ctrl.dragOffsetY || _isDragging != ctrl.isDragging) {
      setState(() {
        _dragOffsetY = ctrl.dragOffsetY;
      });
      _setDragging(ctrl.isDragging);
    }
  }

  void _setDragging(bool dragging) {
    if (_isDragging != dragging) {
      _isDragging = dragging;
      widget.onDragStateChanged?.call(dragging);
    }
  }

  void _resetDrag() {
    if (!mounted) return;
    if (_dragOffsetY != 0.0 || _isDragging) {
      setState(() {
        _dragOffsetY = 0.0;
      });
      _setDragging(false);
    }
  }

  void _handleDismiss() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (widget.onDismiss != null) {
      widget.onDismiss!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final double bgOpacity =
        (1.0 - (_dragOffsetY / 350.0)).clamp(0.25, 1.0);
    final double scale =
        (1.0 - (_dragOffsetY / 1600.0)).clamp(0.88, 1.0);

    final content = Container(
      color: widget.backgroundColor.withValues(alpha: bgOpacity),
      child: AnimatedContainer(
        duration: _isDragging
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        transform: Matrix4.identity()
          ..translateByDouble(0.0, _dragOffsetY, 0.0, 1.0)
          ..scaleByDouble(scale, scale, 1.0, 1.0),
        transformAlignment: Alignment.center,
        child: widget.child,
      ),
    );

    // Jika memakai controller eksternal, jangan pasang GestureDetector vertikal
    // agar gestur pinch 2 jari pada InteractiveViewer merespons instan tanpa perebutan arena.
    if (widget.controller != null) {
      return content;
    }

    final bool canDrag = widget.enabled && _activePointers < 2;

    return Listener(
      onPointerDown: (_) {
        _activePointers++;
        if (_activePointers >= 2 && _isDragging) {
          _resetDrag();
        }
      },
      onPointerUp: (_) {
        if (_activePointers > 0) _activePointers--;
      },
      onPointerCancel: (_) {
        if (_activePointers > 0) _activePointers--;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragStart: canDrag
            ? (_) {
                if (_activePointers >= 2) return;
                _setDragging(true);
              }
            : null,
        onVerticalDragUpdate: canDrag
            ? (details) {
                if (!_isDragging || _activePointers >= 2) return;
                final next = (_dragOffsetY + details.delta.dy).clamp(0.0, 600.0);
                if (next != _dragOffsetY) {
                  setState(() {
                    _dragOffsetY = next;
                  });
                }
              }
            : null,
        onVerticalDragEnd: canDrag
            ? (details) {
                if (!_isDragging) return;
                final velocity = details.primaryVelocity ?? 0.0;
                if (_dragOffsetY > 90 || velocity > 400) {
                  _handleDismiss();
                } else {
                  _resetDrag();
                }
              }
            : null,
        onVerticalDragCancel: _resetDrag,
        child: content,
      ),
    );
  }
}
