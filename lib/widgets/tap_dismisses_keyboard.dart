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
