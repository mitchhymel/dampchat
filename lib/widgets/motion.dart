import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings › Appearance › Reduce motion, kept on this device. On top of
/// the system's own setting (Android "Remove animations", iOS "Reduce
/// motion", Windows "Animation effects"), which is honoured either way.
class MotionPrefs {
  MotionPrefs._();

  static const _key = 'appearance.reduce_motion';
  static final _store = SharedPreferencesAsync();
  static ValueNotifier<bool>? _reduce;

  static ValueListenable<bool> get reduceMotion => _reduce ??= () {
    final n = ValueNotifier(false);
    () async {
      try {
        n.value = await _store.getBool(_key) ?? false;
      } catch (_) {
        // Keep the default.
      }
    }();
    return n;
  }();

  static Future<void> setReduceMotion(bool value) async {
    (reduceMotion as ValueNotifier<bool>).value = value;
    await _store.setBool(_key, value);
  }
}

/// Shared timings for the app's own transitions, so they feel alike. All
/// short: motion is there to show where things come from, not to make
/// anyone wait.
abstract final class Motion {
  /// A room sliding in over the room list on a phone.
  static const roomIn = Duration(milliseconds: 260);
  static const roomOut = Duration(milliseconds: 200);

  /// Small things appearing or going: a new message, the reply bar, a
  /// side panel's contents, an unread badge.
  static const quick = Duration(milliseconds: 160);

  /// An image growing from its place in the chat into the viewer.
  static const hero = Duration(milliseconds: 240);

  /// Whether animations are off, by the system or Settings › Appearance.
  /// (The app puts its own setting into [MediaQueryData.disableAnimations].)
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// [d], or zero when motion is reduced.
  static Duration of(BuildContext context, Duration d) =>
      reduced(context) ? Duration.zero : d;
}

/// Fades [child] in (and, by [offset] of its own size, slides it into
/// place) once, when it's first built. Nothing happens when motion is
/// reduced.
class FadeSlideIn extends StatefulWidget {
  final Widget child;
  final Duration duration;
  final Offset offset;

  const FadeSlideIn({
    required this.child,
    this.duration = Motion.quick,
    this.offset = Offset.zero,
    super.key,
  });

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: widget.duration);
  late final _curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (Motion.reduced(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The same tree throughout, so the child keeps its state. At full
    // opacity and no offset these paint the child directly (no layer).
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = _curve.value;
        return FractionalTranslation(
          translation: widget.offset * (1 - t),
          child: Opacity(opacity: t, child: child),
        );
      },
    );
  }
}

/// A spinner that only shows up if loading takes a moment (a third of a
/// second), so quick loads, such as opening a room whose messages are
/// cached, don't flash a spinner for a frame or two.
class DelayedSpinner extends StatefulWidget {
  final Duration delay;

  const DelayedSpinner({
    this.delay = const Duration(milliseconds: 300),
    super.key,
  });

  @override
  State<DelayedSpinner> createState() => _DelayedSpinnerState();
}

class _DelayedSpinnerState extends State<DelayedSpinner> {
  bool _show = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.delay, () {
      if (mounted) setState(() => _show = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: _show
        ? const FadeSlideIn(child: CircularProgressIndicator())
        : const SizedBox.shrink(),
  );
}

/// Fades [child] in, sliding it a little from the right, when first built
/// and again each time [trigger] changes, such as a side panel showing
/// another page. Keeps [child]'s state. Opacity only, so it's cheap.
class FadeOnChange extends StatefulWidget {
  final Object? trigger;
  final Widget child;

  const FadeOnChange({required this.trigger, required this.child, super.key});

  @override
  State<FadeOnChange> createState() => _FadeOnChangeState();
}

class _FadeOnChangeState extends State<FadeOnChange>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Motion.quick);
  late final _curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  bool _started = false;

  void _play() {
    if (Motion.reduced(context)) {
      _c.value = 1;
    } else {
      _c.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _play();
  }

  @override
  void didUpdateWidget(FadeOnChange old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger) _play();
  }

  @override
  void dispose() {
    _curve.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    child: widget.child,
    builder: (context, child) {
      final t = _curve.value;
      return FractionalTranslation(
        translation: Offset(0.04 * (1 - t), 0),
        child: Opacity(opacity: t, child: child),
      );
    },
  );
}
