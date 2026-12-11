import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'motion.dart';

/// Whether swiping in from the left or right screen edge leaves a room, on
/// iPhone (Android has the system back gesture). Kept on this device.
class EdgeSwipeBackPrefs {
  EdgeSwipeBackPrefs._();

  static const _key = 'gestures.edge_swipe_back';
  static final _store = SharedPreferencesAsync();
  static ValueNotifier<bool>? _enabled;

  /// Only iOS has no system back gesture of its own.
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static ValueListenable<bool> get enabled => _enabled ??= () {
    final n = ValueNotifier(true);
    () async {
      try {
        final saved = await _store.getBool(_key);
        if (saved != null) n.value = saved;
      } catch (_) {
        // Keep the default.
      }
    }();
    return n;
  }();

  static Future<void> setEnabled(bool value) async {
    (enabled as ValueNotifier<bool>).value = value;
    await _store.setBool(_key, value);
  }
}

/// Which screen edge a back swipe started from.
enum _Edge { left, right }

/// Lets a finger dragged inward from the left or right screen edge slide
/// [child] away and call [onBack], like the Android back gesture. [behind]
/// shows underneath while the finger moves, so you see where you're going.
///
/// Only touches that start within [edgeWidth] of an edge count, so swipes on
/// messages (which ignore the same strip) keep working.
///
/// The same slide also runs without a finger: with [animateIn], [child]
/// slides in from the right over [behind] when first shown, and
/// [EdgeSwipeBackState.leave] (the back button) slides it back out before
/// calling [onBack]. Both are skipped when motion is reduced.
class EdgeSwipeBack extends StatefulWidget {
  final Widget child;
  final Widget? behind;
  final VoidCallback onBack;

  /// Whether the edge swipe gesture is on. The slides in and out run
  /// either way.
  final bool enabled;

  /// Slide [child] in from the right when this is first built.
  final bool animateIn;

  /// Checked when a swipe starts; false ignores it (say, a drawer is open).
  final bool Function()? canStart;

  static const edgeWidth = 24.0;

  const EdgeSwipeBack({
    required this.child,
    required this.onBack,
    this.behind,
    this.enabled = true,
    this.animateIn = false,
    this.canStart,
    super.key,
  });

  @override
  State<EdgeSwipeBack> createState() => EdgeSwipeBackState();
}

class EdgeSwipeBackState extends State<EdgeSwipeBack>
    with SingleTickerProviderStateMixin {
  /// 0 = in place, 1 = slid fully off screen.
  late final _progress = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  final _slidingKey = GlobalKey();
  _Edge? _edge;
  bool _leaving = false;
  bool _entered = false;

  bool get _reduced => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entered) return;
    _entered = true;
    if (!widget.animateIn || _reduced) return;
    // Start off screen to the right (as if swiped away from the left
    // edge) and slide into place.
    _edge = _Edge.left;
    _progress.value = 1;
    _progress
        .animateBack(0, duration: Motion.roomIn, curve: Curves.easeOutCubic)
        .whenCompleteOrCancel(() {
          if (mounted && !_leaving && _progress.value == 0) {
            setState(() => _edge = null);
          }
        });
  }

  /// Slides [EdgeSwipeBack.child] out to the right, then calls
  /// [EdgeSwipeBack.onBack]. Straight away when motion is reduced.
  Future<void> leave() async {
    if (_leaving) return;
    _leaving = true;
    if (_reduced) {
      widget.onBack();
      return;
    }
    _progress.stop();
    setState(() => _edge ??= _Edge.left);
    await _progress.animateTo(
      1,
      duration: Motion.roomOut,
      curve: Curves.easeInCubic,
    );
    if (mounted) widget.onBack();
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  double get _width => context.size?.width ?? 1;

  void _start(_Edge edge) {
    if (_leaving || widget.canStart?.call() == false) return;
    // A swipe can begin while the room is still sliding in.
    _progress.stop();
    setState(() => _edge = edge);
  }

  void _update(DragUpdateDetails d) {
    if (_edge == null || _leaving) return;
    final inward = _edge == _Edge.left ? d.primaryDelta! : -d.primaryDelta!;
    _progress.value = (_progress.value + inward / _width).clamp(0.0, 1.0);
  }

  Future<void> _end(DragEndDetails d) async {
    if (_edge == null || _leaving) return;
    final v = d.primaryVelocity ?? 0;
    final inwardVelocity = _edge == _Edge.left ? v : -v;
    final go =
        inwardVelocity > 700 ||
        (_progress.value > 0.35 && inwardVelocity > -300);
    if (go) {
      _leaving = true;
      await _progress.animateTo(1, curve: Curves.easeOut);
      if (!mounted) return;
      widget.onBack();
    } else {
      await _progress.animateBack(0, curve: Curves.easeOut);
      if (mounted) setState(() => _edge = null);
    }
  }

  void _cancel() {
    if (_leaving) return;
    _progress.animateBack(0).whenComplete(() {
      if (mounted) setState(() => _edge = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final edge = _edge;
    final sliding = AnimatedBuilder(
      animation: _progress,
      child: widget.child,
      builder: (context, child) {
        // Same widget tree whether or not a swipe is on, so the room keeps
        // its state when a swipe starts or is cancelled.
        final dx = edge == null ? 0.0 : _progress.value;
        return FractionalTranslation(
          translation: Offset(edge == _Edge.right ? -dx : dx, 0),
          child: DecoratedBox(
            decoration: BoxDecoration(
              boxShadow: [
                if (edge != null)
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 16,
                  ),
              ],
            ),
            child: child,
          ),
        );
      },
    );
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        if (widget.enabled)
          EdgeSwipeRecognizer:
              GestureRecognizerFactoryWithHandlers<EdgeSwipeRecognizer>(
                () => EdgeSwipeRecognizer(debugOwner: this),
                (r) => r
                  ..screenWidth = MediaQuery.sizeOf(context).width
                  ..onStart = ((_) {
                    _start(r.fromLeft ? _Edge.left : _Edge.right);
                  })
                  ..onUpdate = _update
                  ..onEnd = _end
                  ..onCancel = _cancel,
              ),
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (edge != null && widget.behind != null) ...[
            IgnorePointer(child: widget.behind!),
            // Dims what's behind while the room covers it.
            IgnorePointer(
              child: AnimatedBuilder(
                animation: _progress,
                builder: (context, _) => ColoredBox(
                  color: Colors.black.withValues(
                    alpha: 0.18 * (1 - _progress.value),
                  ),
                ),
              ),
            ),
          ],
          KeyedSubtree(
            key: _slidingKey,
            // No taps on a room that's on its way out.
            child: IgnorePointer(ignoring: _leaving, child: sliding),
          ),
        ],
      ),
    );
  }
}

/// A horizontal drag that only starts from a touch within
/// [EdgeSwipeBack.edgeWidth] of the left or right screen edge, and only
/// when it moves inward. It claims the drag after a short move so the
/// timeline or a sideways scroller under the finger doesn't take it first.
@visibleForTesting
class EdgeSwipeRecognizer extends HorizontalDragGestureRecognizer {
  EdgeSwipeRecognizer({super.debugOwner})
    : super(
        supportedDevices: {PointerDeviceKind.touch, PointerDeviceKind.stylus},
      );

  double screenWidth = 0;

  /// Whether the current drag started at the left edge.
  bool fromLeft = true;

  Offset _down = Offset.zero;
  Offset _last = Offset.zero;

  static const _claimDistance = 8.0;

  @override
  bool isPointerAllowed(PointerEvent event) {
    final x = event.position.dx;
    final left = x <= EdgeSwipeBack.edgeWidth;
    final right = screenWidth > 0 && x >= screenWidth - EdgeSwipeBack.edgeWidth;
    if (!left && !right) return false;
    if (!super.isPointerAllowed(event)) return false;
    fromLeft = left;
    _down = _last = event.position;
    return true;
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) _last = event.position;
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    final inward = fromLeft ? globalDistanceMoved : -globalDistanceMoved;
    // A mostly-vertical drag from the edge is a scroll, not a back swipe.
    final d = _last - _down;
    return inward > _claimDistance && d.dx.abs() > d.dy.abs();
  }
}
