import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/dampchat_theme.dart';

/// How far a resize grip reaches outside the dialog's edge, and inside it.
/// Mostly outside, so it doesn't steal clicks from a scrollbar at the edge.
const _gripOutside = 6.0;
const _gripInside = 3.0;

/// Corner grips are this big, so they're easy to find.
const _cornerGrip = 16.0;

/// Gap kept between the dialog and the window's edges.
const _windowMargin = 24.0;

/// A centred dialog whose edges and corners can be dragged to resize it,
/// for desktop pointers. It stays centred, so dragging one edge grows both
/// sides and the dragged edge follows the pointer. Double-clicking an edge
/// or corner goes back to [defaultSize]. [onResized] gets the new size when
/// a drag (or reset) ends, to remember it.
class ResizableDialog extends StatefulWidget {
  final Size initialSize;
  final Size defaultSize;
  final Size minSize;
  final ValueChanged<Size>? onResized;
  final Color? backgroundColor;
  final Widget child;

  const ResizableDialog({
    required this.initialSize,
    required this.child,
    this.defaultSize = const Size(400, 460),
    this.minSize = const Size(280, 240),
    this.onResized,
    this.backgroundColor,
    super.key,
  });

  @override
  State<ResizableDialog> createState() => _ResizableDialogState();
}

class _ResizableDialogState extends State<ResizableDialog> {
  late Size _size = widget.initialSize;

  /// The edge or corner being dragged or hovered, to highlight it.
  Alignment? _active;
  bool _dragging = false;

  Size _clamp(Size s, Size max) => Size(
    s.width.clamp(widget.minSize.width, max.width),
    s.height.clamp(widget.minSize.height, max.height),
  );

  void _resize(Alignment side, Offset delta, Size max) {
    // Centred, so the far side moves too: twice the pointer's movement.
    setState(
      () => _size = _clamp(
        Size(
          _size.width + side.x * delta.dx * 2,
          _size.height + side.y * delta.dy * 2,
        ),
        max,
      ),
    );
  }

  void _endDrag(Size max) {
    setState(() => _dragging = false);
    widget.onResized?.call(_clamp(_size, max));
  }

  void _reset(Size max) {
    setState(() => _size = _clamp(widget.defaultSize, max));
    widget.onResized?.call(_size);
  }

  MouseCursor _cursor(Alignment a) {
    if (a.x != 0 && a.y != 0) {
      return a.x == a.y
          ? SystemMouseCursors.resizeUpLeftDownRight
          : SystemMouseCursors.resizeUpRightDownLeft;
    }
    return a.x != 0
        ? SystemMouseCursors.resizeLeftRight
        : SystemMouseCursors.resizeUpDown;
  }

  Widget _grip(Alignment side, Size max) {
    final corner = side.x != 0 && side.y != 0;
    final thick = _gripOutside + _gripInside;
    final reach = corner ? _cornerGrip : thick;
    double? along(double a) => a == 0 ? null : (a < 0 ? 0 : null);
    double? alongEnd(double a) => a == 0 ? null : (a > 0 ? 0 : null);
    return Positioned(
      left: side.x == 0 ? _cornerGrip : along(side.x),
      right: side.x == 0 ? _cornerGrip : alongEnd(side.x),
      top: side.y == 0 ? _cornerGrip : along(side.y),
      bottom: side.y == 0 ? _cornerGrip : alongEnd(side.y),
      width: side.x == 0 ? null : reach,
      height: side.y == 0 ? null : reach,
      child: MouseRegion(
        key: ValueKey('resize-grip-${side.x}-${side.y}'),
        cursor: _cursor(side),
        onEnter: (_) => setState(() => _active = side),
        onExit: (_) {
          if (!_dragging) setState(() => _active = null);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Count the movement before the drag is recognised too, so the
          // edge stays under the pointer.
          dragStartBehavior: DragStartBehavior.down,
          onPanStart: (_) => setState(() {
            _dragging = true;
            _active = side;
          }),
          onPanUpdate: (d) => _resize(side, d.delta, max),
          onPanEnd: (_) => _endDrag(max),
          onPanCancel: () => _endDrag(max),
          onDoubleTap: () => _reset(max),
        ),
      ),
    );
  }

  ShapeBorder? _outlined(ShapeBorder? shape, DampColors c) {
    final side = BorderSide(color: c.accent, width: 2);
    if (shape is OutlinedBorder) return shape.copyWith(side: side);
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(28),
      side: side,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final max = Size(
          (constraints.maxWidth - _windowMargin * 2).clamp(
            widget.minSize.width,
            double.infinity,
          ),
          (constraints.maxHeight - _windowMargin * 2).clamp(
            widget.minSize.height,
            double.infinity,
          ),
        );
        // A smaller window than last time: shrink to fit, but keep the
        // remembered size for when the window is big again.
        final size = _clamp(_size, max);
        final active = _active;
        return Center(
          child: SizedBox(
            width: size.width + _gripOutside * 2,
            height: size.height + _gripOutside * 2,
            child: Stack(
              children: [
                Positioned.fill(
                  left: _gripOutside,
                  top: _gripOutside,
                  right: _gripOutside,
                  bottom: _gripOutside,
                  child: Dialog(
                    insetPadding: EdgeInsets.zero,
                    backgroundColor: widget.backgroundColor,
                    clipBehavior: Clip.antiAlias,
                    // The theme's dialog shape, outlined while an edge is
                    // hovered or dragged so it's clear it can be resized.
                    shape: active == null
                        ? null
                        : _outlined(Theme.of(context).dialogTheme.shape, c),
                    child: SizedBox.expand(child: widget.child),
                  ),
                ),
                for (final side in const [
                  Alignment.centerLeft,
                  Alignment.centerRight,
                  Alignment.topCenter,
                  Alignment.bottomCenter,
                  Alignment.topLeft,
                  Alignment.topRight,
                  Alignment.bottomLeft,
                  Alignment.bottomRight,
                ])
                  _grip(side, max),
              ],
            ),
          ),
        );
      },
    );
  }
}
