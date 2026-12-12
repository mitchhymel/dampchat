import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings > Media > Pause animations in the background (desktop, on by
/// default).
///
/// While the dampchat window isn't the active window (another app has
/// focus, or it's minimized or in the tray), animations that never end
/// stop: GIFs, animated emoji and avatars, the typing dots, the GIF picker.
/// With nothing looping, Flutter only draws a frame when something actually
/// changes (a new message, an unread badge), so the app leaves the GPU
/// alone while it sits in the background but still shows what's new.
///
/// Short animations (a badge fading in, the list scrolling to a new
/// message) still run, otherwise they'd freeze half way and the window
/// would look stuck until it was focused again. Anything else that keeps
/// drawing for a while (a spinner, say) is caught by
/// [BackgroundAnimationPause]'s watchdog.
///
/// Why: on Windows the NVIDIA Direct3D driver (nvwgf2umx.dll) has crashed
/// dampchat on one of its own worker threads while the window sat unfocused
/// and idle (2026-12-11), as well as in the GIF picker with many GIFs
/// animating (see gif_provider_prefs.dart). Flutter keeps drawing frames
/// for animations in an unfocused but visible window, so an idle window
/// with a GIF on screen kept the driver busy for hours. Pausing doesn't fix
/// the driver, but it takes away the work it was crashing on.
///
/// Video in calls and players isn't affected: those are textures, not
/// animations.
abstract final class BackgroundPause {
  static const _key = 'desktop.pauseAnimationsInBackground';

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  /// The current setting; false where unsupported.
  static final enabled = ValueNotifier<bool>(supported);

  static final _paused = ValueNotifier<bool>(false);

  /// True while looping animations should hold still: the setting is on
  /// and the window isn't active. Kept up to date by
  /// [BackgroundAnimationPause].
  static ValueListenable<bool> get paused => _paused;

  /// Reads the saved setting. Called once at startup.
  static Future<void> load() async {
    if (!supported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(_key) ?? true;
    } catch (e, s) {
      Logs().w('Could not read the pause animations setting', e, s);
    }
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, value);
  }
}

/// Keeps [BackgroundPause.paused] in step with the window's state, and
/// watches for anything else that keeps animating while it's set.
///
/// Looping animations we know about (GIFs, emoji, avatars, typing dots)
/// listen to [BackgroundPause.paused] themselves, so the rest of the app
/// keeps updating while the window is in the background. If frames are
/// still drawn non-stop for [_runLimit] anyway (an unknown animation, such
/// as a spinner), [TickerMode] is turned off for the whole app. That holds
/// until a frame is drawn for some other reason (new data, the mouse over
/// the window): then animations run again, so whatever changed can finish
/// animating, and the watchdog starts over. Sits above the Navigator, so
/// every route, overlay and dialog is covered.
class BackgroundAnimationPause extends StatefulWidget {
  final Widget child;

  const BackgroundAnimationPause({required this.child, super.key});

  @override
  State<BackgroundAnimationPause> createState() =>
      _BackgroundAnimationPauseState();
}

class _BackgroundAnimationPauseState extends State<BackgroundAnimationPause>
    with WidgetsBindingObserver {
  AppLifecycleState? _state = WidgetsBinding.instance.lifecycleState;

  /// Frames drawn closer together than this count as one run.
  static const _gap = Duration(milliseconds: 250);

  /// How long frames may run back to back in the background before
  /// everything is paused.
  static const _runLimit = Duration(seconds: 4);

  /// After pausing everything, frames within this long are our own
  /// rebuild, not new activity.
  static const _settle = Duration(milliseconds: 400);

  bool _hard = false;
  Duration? _runStart;
  Duration? _lastFrame;
  Duration? _hardAt;
  bool _frameCallbackAdded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    BackgroundPause.enabled.addListener(_update);
    _update();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    BackgroundPause.enabled.removeListener(_update);
    _frameCallbackAdded = false;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == _state) return;
    _state = state;
    _update();
  }

  void _update() {
    final paused =
        BackgroundPause.supported &&
        BackgroundPause.enabled.value &&
        // null: the window hasn't reported a state yet (startup).
        _state != null &&
        _state != AppLifecycleState.resumed;
    BackgroundPause._paused.value = paused;
    _runStart = null;
    _lastFrame = null;
    if (!paused) {
      _setHard(false);
    } else if (!_frameCallbackAdded) {
      _frameCallbackAdded = true;
      // Persistent callbacks can't be removed; it checks [mounted].
      SchedulerBinding.instance.addPersistentFrameCallback(_onFrame);
    }
  }

  void _setHard(bool hard) {
    if (_hard == hard) return;
    _hard = hard;
    if (!mounted) return;
    setState(() {});
    // Called from a frame callback, where setState alone doesn't ask for
    // another frame.
    SchedulerBinding.instance.scheduleFrame();
  }

  void _onFrame(Duration now) {
    if (!mounted || !BackgroundPause._paused.value) return;
    if (_hard) {
      final at = _hardAt;
      // Something drew a frame with every animation stopped, so the app
      // has something new to show: let its animations finish.
      if (at == null || now - at > _settle) {
        _runStart = null;
        _lastFrame = null;
        _setHard(false);
      }
      return;
    }
    final last = _lastFrame;
    _lastFrame = now;
    if (last == null || now - last > _gap) {
      _runStart = now;
      return;
    }
    if (now - (_runStart ?? now) >= _runLimit) {
      Logs().i(
        'Still drawing frames in the background after '
        '${_runLimit.inSeconds} s; pausing all animations',
      );
      _hardAt = now;
      _setHard(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!BackgroundPause.supported) return widget.child;
    return TickerMode(enabled: !_hard, child: widget.child);
  }
}

/// Holds [child]'s animations (tickers and [Image] animation) still while
/// [BackgroundPause.paused] is set.
///
/// An [Image] under a paused [TickerMode] doesn't show at all until it
/// unpauses if it hadn't loaded yet; use [PauseImageInBackground] for
/// images.
class PauseInBackground extends StatelessWidget {
  final Widget child;

  const PauseInBackground({required this.child, super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: BackgroundPause.paused,
    child: child,
    builder: (context, paused, child) =>
        TickerMode(enabled: !paused, child: child!),
  );
}

/// Builds an [Image] that may be animated (a GIF avatar, sticker, link
/// preview) so it loops in the foreground but holds its current frame in
/// the background. Unlike [PauseInBackground], an image that loads while
/// the window is in the background still appears: it's only paused once
/// its first frame is on screen.
///
/// [builder] gets the frame builder to pass to [Image.frameBuilder];
/// [frameBuilder] is the caller's own, if any.
class PauseImageInBackground extends StatefulWidget {
  final Widget Function(BuildContext context, ImageFrameBuilder frameBuilder)
  builder;
  final ImageFrameBuilder? frameBuilder;

  const PauseImageInBackground({
    required this.builder,
    this.frameBuilder,
    super.key,
  });

  @override
  State<PauseImageInBackground> createState() => _PauseImageInBackgroundState();
}

class _PauseImageInBackgroundState extends State<PauseImageInBackground> {
  bool _shown = false;

  Widget _frame(
    BuildContext context,
    Widget child,
    int? frame,
    bool wasSynchronouslyLoaded,
  ) {
    if (frame != null && !_shown) {
      _shown = true;
      if (BackgroundPause.paused.value) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      }
    }
    return widget.frameBuilder?.call(
          context,
          child,
          frame,
          wasSynchronouslyLoaded,
        ) ??
        child;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: BackgroundPause.paused,
    builder: (context, paused, _) => TickerMode(
      enabled: !paused || !_shown,
      child: widget.builder(context, _frame),
    ),
  );
}
