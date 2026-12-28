import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// On iPhone and iPad, a tap anywhere outside a text field puts the
/// on-screen keyboard away (Android has the back gesture for that, and
/// Flutter leaves the keyboard up on both). Goes around the whole app, so
/// every text field gets it.
///
/// Only a tap counts, when the finger lifts: scrolling or swiping a message
/// with the keyboard open leaves it alone, and the layout doesn't move under
/// a finger that's about to press a button. Anything in a
/// [TextFieldTapRegion], like the composer's buttons, is part of the field.
class TapDismissesKeyboard extends StatefulWidget {
  final Widget child;

  const TapDismissesKeyboard({required this.child, super.key});

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  State<TapDismissesKeyboard> createState() => _TapDismissesKeyboardState();
}

class _TapDismissesKeyboardState extends State<TapDismissesKeyboard> {
  late final _down = _DownAction();
  late final _up = _UpAction(_down);

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      if (TapDismissesKeyboard.supported) ...{
        EditableTextTapOutsideIntent: _down,
        EditableTextTapUpOutsideIntent: _up,
      },
    },
    child: widget.child,
  );
}

/// On iPhone and iPad, dragging down over [child] (a chat's messages) and
/// past its bottom edge, onto the message box, puts the on-screen keyboard
/// away, like in Messages. The list scrolls along as usual, and a drag that
/// stays within it leaves the keyboard up.
///
/// In Messages the keyboard then moves with the finger. Flutter can't move
/// the system's keyboard, so here it slides away by itself.
class DragDownDismissesKeyboard extends StatefulWidget {
  final Widget child;

  const DragDownDismissesKeyboard({required this.child, super.key});

  @override
  State<DragDownDismissesKeyboard> createState() =>
      _DragDownDismissesKeyboardState();
}

class _DragDownDismissesKeyboardState extends State<DragDownDismissesKeyboard> {
  /// The finger being followed, from landing on the child until it leaves
  /// by the bottom edge or lifts.
  int? _pointer;

  void _onDown(PointerDownEvent e) {
    if (!TapDismissesKeyboard.supported || e.kind != PointerDeviceKind.touch) {
      return;
    }
    // A second finger means a pinch, not a drag.
    _pointer = _pointer == null ? e.pointer : null;
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    final height = context.size?.height;
    if (height == null || e.localPosition.dy <= height) return;
    _pointer = null;
    // Nothing to hide with a hardware keyboard: leave focus where it is.
    // (From the view, as a Scaffold keeps its body from seeing the inset.)
    if (View.of(context).viewInsets.bottom <= 0) return;
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _onEnd(PointerEvent e) {
    if (e.pointer == _pointer) _pointer = null;
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _onDown,
    onPointerMove: _onMove,
    onPointerUp: _onEnd,
    onPointerCancel: _onEnd,
    child: widget.child,
  );
}

/// On iPhone and iPad, swiping down on [child] (the message box) puts the
/// on-screen keyboard away, wherever on it the finger starts.
class SwipeDownDismissesKeyboard extends StatefulWidget {
  final Widget child;

  /// Asked when a finger lands: whether a swipe from there is for something
  /// else, like scrolling a long text back.
  final bool Function()? blocked;

  const SwipeDownDismissesKeyboard({
    required this.child,
    this.blocked,
    super.key,
  });

  /// How far down the finger goes before the keyboard does: past what still
  /// counts as a tap.
  static const distance = 30.0;

  @override
  State<SwipeDownDismissesKeyboard> createState() =>
      _SwipeDownDismissesKeyboardState();
}

class _SwipeDownDismissesKeyboardState
    extends State<SwipeDownDismissesKeyboard> {
  /// Where the finger being followed landed.
  PointerDownEvent? _down;

  /// Whether it has moved further than a tap would.
  bool _moved = false;

  void _onDown(PointerDownEvent e) {
    final blocked = widget.blocked?.call() ?? false;
    final second = _down != null;
    _down =
        TapDismissesKeyboard.supported &&
            e.kind == PointerDeviceKind.touch &&
            !blocked &&
            !second
        ? e
        : null;
    _moved = false;
  }

  void _onMove(PointerMoveEvent e) {
    final down = _down;
    if (down == null || e.pointer != down.pointer) return;
    // On screen, as the message box itself moves with the keyboard.
    final by = e.position - down.position;
    if (!_moved && by.distance > kTouchSlop) {
      _moved = true;
      // Held still first: that's a long press, which drags the cursor.
      if (e.timeStamp - down.timeStamp >= kLongPressTimeout) {
        _down = null;
        return;
      }
    }
    if (by.dy < SwipeDownDismissesKeyboard.distance ||
        by.dy < by.dx.abs() * 1.5) {
      return;
    }
    _down = null;
    // Nothing to hide with a hardware keyboard.
    if (View.of(context).viewInsets.bottom <= 0) return;
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _onEnd(PointerEvent e) {
    if (e.pointer == _down?.pointer) _down = null;
  }

  @override
  Widget build(BuildContext context) => Listener(
    // The margins around the message box count too.
    behavior: HitTestBehavior.translucent,
    onPointerDown: _onDown,
    onPointerMove: _onMove,
    onPointerUp: _onEnd,
    onPointerCancel: _onEnd,
    child: widget.child,
  );
}

/// Notes where a finger landed outside the focused field.
class _DownAction extends Action<EditableTextTapOutsideIntent> {
  PointerDownEvent? last;

  @override
  void invoke(EditableTextTapOutsideIntent intent) {
    last = intent.pointerDownEvent;
    // Flutter's own handling: a mouse click takes focus away at once.
    callingAction?.invoke(intent);
  }
}

class _UpAction extends Action<EditableTextTapUpOutsideIntent> {
  final _DownAction _down;

  _UpAction(this._down);

  @override
  void invoke(EditableTextTapUpOutsideIntent intent) {
    final down = _down.last;
    final up = intent.pointerUpEvent;
    if (down == null || down.pointer != up.pointer) return;
    _down.last = null;
    if ((up.position - down.position).distance > kTouchSlop) return;
    // Before the tap reaches what was tapped, so a button that puts focus
    // in a field (Reply, Edit) still brings the keyboard up.
    intent.focusNode.unfocus();
  }
}
