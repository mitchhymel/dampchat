import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../shortcuts/key_labels.dart';
import 'dampchat_theme.dart';
import 'theme_prefs.dart';

/// Zooms the whole app by changing Settings › Appearance › Text size:
/// Ctrl+mouse wheel (⌘ or Ctrl on a Mac), a trackpad pinch, a two-finger
/// pinch on a touch screen, and Ctrl+plus / Ctrl+minus / Ctrl+0. A small
/// badge shows the new size for a moment.
///
/// Ctrl+wheel is claimed before any scrollable sees it. Pages that zoom
/// themselves (the image viewer) turn this off with [TextZoom.suppress].
class TextZoom extends StatefulWidget {
  final Widget child;

  const TextZoom({required this.child, super.key});

  /// While above zero, wheel and pinch gestures don't change the text
  /// size. Pages with their own zoom (the image viewer) bump it while
  /// they're open.
  static final suppress = ValueNotifier<int>(0);

  /// The text size after [steps] points from [size], clamped to the
  /// setting's range.
  @visibleForTesting
  static double stepped(double size, int steps) =>
      (size.roundToDouble() + steps)
          .clamp(ThemeConfig.minFontSize, ThemeConfig.maxFontSize)
          .toDouble();

  @override
  State<TextZoom> createState() => _TextZoomState();
}

class _TextZoomState extends State<TextZoom> {
  /// Wheel delta (logical pixels) per text size point; a mouse notch is
  /// usually 50 to 120, so one notch is one point.
  static const _wheelStep = 40.0;

  /// Pinch scale change per text size point.
  static const _pinchStep = 1.12;

  double _wheel = 0;

  /// Touch points on screen, for two-finger pinches.
  final _touches = <int, Offset>{};
  double? _pinchStart;

  /// Trackpad pinch (desktop): scale at the last step.
  double _panZoomBase = 1;

  Timer? _badgeTimer;
  bool _badge = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _badgeTimer?.cancel();
    super.dispose();
  }

  bool get _modifier {
    final k = HardwareKeyboard.instance;
    // A Mac mouse wheel zoom is usually ⌘, but Ctrl is common too.
    return appleKeys
        ? (k.isMetaPressed || k.isControlPressed)
        : k.isControlPressed;
  }

  void _step(int steps) {
    final now = ThemePrefs.config.value.fontSize;
    final next = TextZoom.stepped(now, steps);
    if (next != now) {
      ThemePrefs.update((t) => t.copyWith(fontSize: next));
    }
    _showBadge();
  }

  void _reset() {
    ThemePrefs.update((t) => t.copyWith(fontSize: ThemeConfig.defaultFontSize));
    _showBadge();
  }

  void _showBadge() {
    _badgeTimer?.cancel();
    if (!_badge) setState(() => _badge = true);
    _badgeTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _badge = false);
    });
  }

  // ── Keyboard ──

  bool _onKey(KeyEvent event) {
    if (event is KeyUpEvent) return false;
    final k = HardwareKeyboard.instance;
    final primary = appleKeys ? k.isMetaPressed : k.isControlPressed;
    if (!primary || k.isAltPressed) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      _step(1);
      return true;
    }
    if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      _step(-1);
      return true;
    }
    if ((key == LogicalKeyboardKey.digit0 ||
            key == LogicalKeyboardKey.numpad0) &&
        event is KeyDownEvent) {
      _reset();
      return true;
    }
    return false;
  }

  // ── Mouse wheel and trackpad ──

  void _onSignal(PointerSignalEvent event) {
    if (TextZoom.suppress.value > 0) return;
    if (event is PointerScaleEvent) {
      // Web and macOS trackpad pinch.
      GestureBinding.instance.pointerSignalResolver.register(event, (e) {
        _pinchBy((e as PointerScaleEvent).scale);
      });
      return;
    }
    if (event is! PointerScrollEvent || !_modifier) return;
    // Claimed before any scrollable, so the list under the mouse doesn't
    // scroll as well.
    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      final scroll = e as PointerScrollEvent;
      final dy = scroll.scrollDelta.dy != 0
          ? scroll.scrollDelta.dy
          : scroll.scrollDelta.dx;
      scroll.respond(allowPlatformDefault: false);
      // Reset when the direction changes, so a reversal reacts at once.
      if (_wheel != 0 && dy.sign != _wheel.sign) _wheel = 0;
      _wheel += dy;
      if (_wheel.abs() >= _wheelStep || dy.abs() >= _wheelStep) {
        _step(_wheel < 0 ? 1 : -1);
        _wheel = 0;
      }
    });
  }

  /// Accumulated trackpad pinch scale, stepping a point per [_pinchStep].
  double _pinchAcc = 1;

  void _pinchBy(double scale) {
    _pinchAcc *= scale;
    if (_pinchAcc >= _pinchStep) {
      _step(1);
      _pinchAcc = 1;
    } else if (_pinchAcc <= 1 / _pinchStep) {
      _step(-1);
      _pinchAcc = 1;
    }
  }

  void _onPanZoomStart(PointerPanZoomStartEvent e) => _panZoomBase = 1;

  void _onPanZoomUpdate(PointerPanZoomUpdateEvent e) {
    if (TextZoom.suppress.value > 0) return;
    // Windows/Linux precision trackpad pinch. Two-finger scrolls also
    // arrive here, with a scale of 1.
    if (e.scale == 1) return;
    final ratio = e.scale / _panZoomBase;
    if (ratio >= _pinchStep) {
      _step(1);
      _panZoomBase = e.scale;
    } else if (ratio <= 1 / _pinchStep) {
      _step(-1);
      _panZoomBase = e.scale;
    }
  }

  // ── Touch pinch ──

  double? get _spread {
    if (_touches.length != 2) return null;
    final [a, b] = _touches.values.toList();
    return (a - b).distance;
  }

  void _onDown(PointerDownEvent e) {
    if (e.kind != PointerDeviceKind.touch) return;
    _touches[e.pointer] = e.position;
    _pinchStart = TextZoom.suppress.value > 0 ? null : _spread;
  }

  void _onMove(PointerMoveEvent e) {
    if (!_touches.containsKey(e.pointer)) return;
    _touches[e.pointer] = e.position;
    final start = _pinchStart;
    final now = _spread;
    if (start == null || now == null || start < 1) return;
    final ratio = now / start;
    if (ratio >= _pinchStep) {
      _step(math.max(1, (math.log(ratio) / math.log(_pinchStep)).floor()));
      _pinchStart = now;
    } else if (ratio <= 1 / _pinchStep) {
      _step(-math.max(1, (math.log(1 / ratio) / math.log(_pinchStep)).floor()));
      _pinchStart = now;
    }
  }

  void _onUp(PointerEvent e) {
    if (_touches.remove(e.pointer) == null) return;
    // A third finger or a lifted one ends the pinch.
    _pinchStart = null;
  }

  @override
  Widget build(BuildContext context) {
    return _FirstSignalListener(
      onSignal: _onSignal,
      child: Listener(
        onPointerPanZoomStart: _onPanZoomStart,
        onPointerPanZoomUpdate: _onPanZoomUpdate,
        onPointerDown: _onDown,
        onPointerMove: _onMove,
        onPointerUp: _onUp,
        onPointerCancel: _onUp,
        behavior: HitTestBehavior.translucent,
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            Positioned(
              top: 24,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: AnimatedOpacity(
                    opacity: _badge ? 1 : 0,
                    duration: const Duration(milliseconds: 150),
                    child: const _SizeBadge(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Text size 16 pt", drawn at a fixed size so it doesn't jump around
/// while the size changes.
class _SizeBadge extends StatelessWidget {
  const _SizeBadge();

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ValueListenableBuilder<ThemeConfig>(
      valueListenable: ThemePrefs.config,
      builder: (context, t, _) => MediaQuery.withNoTextScaling(
        child: Material(
          color: c.sidebar,
          elevation: 6,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.format_size, size: 18, color: c.muted),
                const SizedBox(width: 8),
                Text(
                  'Text size ${t.fontSize.round()} pt',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Hit-tests itself before its child, so it sees pointer signals (mouse
/// wheel, trackpad pinch) before any scrollable inside and can claim them
/// in the [PointerSignalResolver], where the first claim wins.
class _FirstSignalListener extends SingleChildRenderObjectWidget {
  final void Function(PointerSignalEvent) onSignal;

  const _FirstSignalListener({required this.onSignal, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFirstSignalListener(onSignal);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFirstSignalListener renderObject,
  ) => renderObject.onSignal = onSignal;
}

class _RenderFirstSignalListener extends RenderProxyBox {
  void Function(PointerSignalEvent) onSignal;

  _RenderFirstSignalListener(this.onSignal);

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    result.add(BoxHitTestEntry(this, position));
    hitTestChildren(result, position: position);
    return true;
  }

  @override
  void handleEvent(PointerEvent event, covariant HitTestEntry entry) {
    if (event is PointerSignalEvent) onSignal(event);
  }
}
