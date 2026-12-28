import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// Lets a finger drag a full-screen page up or down to close it, like
/// pictures in iOS Messages: [child] follows the finger and shrinks a
/// little while the black behind it fades to show what's underneath.
/// Letting go far enough from the start (or flicking) closes the page;
/// otherwise it springs back.
///
/// Wraps the whole page, which must leave its own background transparent:
/// the [background] is painted here.
class SwipeToDismiss extends StatefulWidget {
  final Widget child;

  /// Whether a drag may start now (off while a picture is zoomed in, when
  /// dragging pans it).
  final bool enabled;

  final Color background;

  /// Told when a drag starts, and when the page has been let go and stays,
  /// so buttons over the picture can get out of the way.
  final ValueChanged<bool>? onDragging;

  const SwipeToDismiss({
    required this.child,
    this.enabled = true,
    this.background = Colors.black,
    this.onDragging,
    super.key,
  });

  /// Phones and tablets, where people expect it.
  static bool get supported =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;

  /// How far (in logical pixels) a slow drag must go to close the page.
  static const dismissDistance = 100.0;

  /// How fast (logical pixels per second) a flick must be to close it.
  static const dismissVelocity = 700.0;

  @override
  State<SwipeToDismiss> createState() => _SwipeToDismissState();
}

class _SwipeToDismissState extends State<SwipeToDismiss>
    with SingleTickerProviderStateMixin {
  /// Runs the page back into place, or on out of the screen, after the
  /// finger lifts.
  late final AnimationController _settle = AnimationController(vsync: this)
    ..addListener(() => _offset.value = _settleTween.evaluate(_settle));
  Tween<Offset> _settleTween = Tween(begin: Offset.zero, end: Offset.zero);

  /// How far the page is from its place.
  final _offset = ValueNotifier(Offset.zero);

  /// Where the finger took hold; the page shrinks around it, so the same
  /// spot of the picture stays under the finger.
  Offset _grip = Offset.zero;
  Offset _start = Offset.zero;
  bool _dragging = false;
  bool _leaving = false;

  @override
  void dispose() {
    _settle.dispose();
    _offset.dispose();
    super.dispose();
  }

  /// Shows (or stops painting) the page underneath. The route is opaque
  /// otherwise, so what's below costs nothing while a picture is open.
  void _revealBelow(bool reveal) {
    final route = ModalRoute.of(context);
    if (route == null || !route.opaque || route.overlayEntries.isEmpty) return;
    route.overlayEntries.first.opaque = !reveal;
  }

  void _onStart(DragStartDetails d) {
    // Not while the page is still opening or already closing.
    final opened = ModalRoute.of(context)?.animation?.isCompleted ?? true;
    if (_leaving || !opened) return;
    _dragging = true;
    // Caught on its way back: carry on from where it is.
    _settle.stop();
    _start = d.globalPosition - _offset.value;
    if (_offset.value == Offset.zero) _grip = d.localPosition;
    _revealBelow(true);
    widget.onDragging?.call(true);
  }

  void _onUpdate(DragUpdateDetails d) {
    if (_dragging) _offset.value = d.globalPosition - _start;
  }

  void _onEnd(DragEndDetails d) {
    if (!_dragging) return;
    _dragging = false;
    final dy = _offset.value.dy;
    final v = d.velocity.pixelsPerSecond.dy;
    // A flick counts by its direction: away from the start closes, back
    // towards it doesn't, however far the page was dragged.
    final flick = v.abs() >= SwipeToDismiss.dismissVelocity;
    final close = flick
        ? v.sign == dy.sign
        : dy.abs() >= SwipeToDismiss.dismissDistance;
    close ? _leave() : _return();
  }

  void _onCancel() {
    if (!_dragging) return;
    _dragging = false;
    _return();
  }

  void _return() {
    _settleTween = Tween(begin: _offset.value, end: Offset.zero);
    _settle.value = 0;
    _settle.duration = Motion.of(context, const Duration(milliseconds: 220));
    _settle.animateTo(1, curve: Curves.easeOutCubic).whenComplete(() {
      if (!mounted || _dragging || _leaving) return;
      _revealBelow(false);
      widget.onDragging?.call(false);
    });
  }

  void _leave() {
    _leaving = true;
    if (!Motion.reduced(context)) {
      // Keeps going the way it was dragged while the page fades. (A picture
      // that flies back to its place in the chat has left this page, so it
      // isn't affected.)
      final from = _offset.value;
      final height = MediaQuery.sizeOf(context).height;
      _settleTween = Tween(
        begin: from,
        end: Offset(from.dx, from.dy + from.dy.sign * height / 2),
      );
      _settle.duration = const Duration(milliseconds: 200);
      _settle.forward(from: 0);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    // The system's own touch slop (Android sets one). Without it, a zoomable
    // child, which does use it, claims the drag first.
    final gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    return RawGestureDetector(
      gestures: {
        if (widget.enabled)
          _OneFingerVerticalDrag:
              GestureRecognizerFactoryWithHandlers<_OneFingerVerticalDrag>(
                () => _OneFingerVerticalDrag(debugOwner: this),
                (r) => r
                  ..gestureSettings = gestureSettings
                  ..onStart = _onStart
                  ..onUpdate = _onUpdate
                  ..onEnd = _onEnd
                  ..onCancel = _onCancel,
              ),
      },
      child: ValueListenableBuilder(
        valueListenable: _offset,
        child: widget.child,
        builder: (context, offset, child) {
          final t = height <= 0
              ? 0.0
              : (offset.dy.abs() / (height / 2)).clamp(0.0, 1.0);
          return ColoredBox(
            color: widget.background.withValues(alpha: 1 - t),
            child: Transform(
              origin: _grip,
              transform: Matrix4.identity()
                ..translateByDouble(offset.dx, offset.dy, 0, 1)
                ..scaleByDouble(1 - 0.3 * t, 1 - 0.3 * t, 1, 1),
              child: child,
            ),
          );
        },
      ),
    );
  }
}

/// A vertical drag that steps aside when a second finger lands before it
/// has begun, so a pinch zooms instead.
class _OneFingerVerticalDrag extends VerticalDragGestureRecognizer {
  _OneFingerVerticalDrag({super.debugOwner})
    : super(
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
        },
      );

  bool _tracking = false;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      !_tracking && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _tracking = true;
    super.addAllowedPointer(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _tracking = false;
    super.didStopTrackingLastPointer(pointer);
  }
}
