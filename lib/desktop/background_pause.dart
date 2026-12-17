import 'dart:async';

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

  static final _paused = ValueNotifier<bool>(false)..addListener(_syncLoops);

  /// True while the window is in the background and the setting is on.
  /// Kept up to date by [BackgroundAnimationPause].
  static ValueListenable<bool> get paused => _paused;

  static final _loopsPaused = ValueNotifier<bool>(false);

  /// True while looping animations (GIFs, animated emoji and avatars,
  /// typing dots) should hold still: the window is in the background
  /// ([paused]) or a message list is scrolling ([ScrollPause]).
  static ValueListenable<bool> get loopsPaused => _loopsPaused;

  static void _syncLoops() =>
      _loopsPaused.value = _paused.value || ScrollPause._scrolling;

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

/// Settings > Media > Pause GIFs while scrolling.
///
/// While a message list scrolls (wheel, drag, fling, a jump to a message),
/// GIFs and other looping animations hold their current frame, and carry
/// on from it a moment after the list stops. On by default on desktop.
///
/// Why: the NVIDIA Direct3D driver on Windows (nvwgf2umx.dll) keeps
/// crashing dampchat on its own worker threads. The crashes we could
/// reproduce came from several GIFs animating while their layer moved (the
/// GIF picker, see gif_provider_prefs.dart); scrolling the chat past GIFs is
/// the same kind of work. A still frame that scrolls is just a texture
/// moving, which never crashed in testing.
abstract final class ScrollPause {
  static const _key = 'media.pauseGifsWhileScrolling';

  /// How long after the list stops before animations carry on. Mouse
  /// wheels report each notch as its own short scroll, so this bridges
  /// the gaps between notches.
  static const settle = Duration(milliseconds: 300);

  static bool get _defaultOn =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  static final enabled = ValueNotifier<bool>(_defaultOn);

  /// Lists that are scrolling now (or stopped less than [settle] ago).
  static final _active = <Object>{};

  /// On Windows the GIF playback slider decides instead (every step but
  /// "Always play" pauses while scrolling).
  static bool get _on => GifPlayback.supported
      ? GifPlayback.level.value != GifPlaybackLevel.always
      : enabled.value;

  static bool get _scrolling => _on && _active.isNotEmpty;

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(_key) ?? _defaultOn;
    } catch (e, s) {
      Logs().w('Could not read the pause GIFs while scrolling setting', e, s);
    }
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    BackgroundPause._syncLoops();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, value);
  }

  static void _set(Object list, bool scrolling) {
    final changed = scrolling ? _active.add(list) : _active.remove(list);
    if (changed) BackgroundPause._syncLoops();
  }
}

/// Steps of Settings > Media > GIF playback (Windows), from most to least
/// restrictive.
enum GifPlaybackLevel {
  /// Nothing animates by itself. GIFs, animated emoji (reaction chips,
  /// message text, the room list, the emoji picker), stickers and avatars
  /// show a still frame; they play while the mouse is over them, and a GIF
  /// in a message also plays when clicked.
  hoverOnly('Only when I point at them'),

  /// Animated emoji play (reaction chips, message text, room list, emoji
  /// picker). GIFs, stickers and animated avatars only play on hover or
  /// click.
  emojiOnly('Emoji play, GIFs on hover'),

  /// Animated emoji play, and one GIF in messages plays by itself: the one
  /// lowest on screen (the newest), or the one under the mouse or last
  /// clicked. Others hold still. Stickers and animated avatars play on
  /// hover only.
  oneGif('Emoji play, one GIF at a time'),

  /// Everything plays, holding still while a message list scrolls.
  pauseWhileScrolling('Play, pause while scrolling'),

  /// Everything plays all the time.
  always('Always play');

  final String label;

  const GifPlaybackLevel(this.label);
}

/// Settings > Media > GIF playback: a slider (Windows only, per device)
/// for where and when GIFs and animated emoji play in the timeline and the
/// room list.
///
/// Why: the NVIDIA Direct3D driver on Windows (nvwgf2umx.dll) still crashes
/// dampchat with GIFs on screen after the background and scrolling pauses
/// (see [BackgroundPause], [ScrollPause]). Fewer things animating means less
/// of the work it crashes on, so users can trade animation for stability.
///
/// Elsewhere this is always [GifPlaybackLevel.always] for the getters below,
/// and the separate Pause GIFs while scrolling switch applies.
abstract final class GifPlayback {
  static const _key = 'media.gifPlayback';

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// Defaults to how Windows behaved before the slider existed.
  static const defaultLevel = GifPlaybackLevel.pauseWhileScrolling;

  static final level = ValueNotifier<GifPlaybackLevel>(defaultLevel);

  static GifPlaybackLevel get _effective =>
      supported ? level.value : GifPlaybackLevel.always;

  /// Animated custom emoji (reaction chips, message text, room list
  /// previews, the emoji picker) play by themselves.
  static bool get emojiPlay =>
      _effective.index >= GifPlaybackLevel.emojiOnly.index;

  /// GIFs in messages, animated stickers, avatars and link preview pictures
  /// play by themselves.
  static bool get inlinePlay =>
      _effective.index >= GifPlaybackLevel.pauseWhileScrolling.index;

  /// Only one GIF in messages plays at a time ([GifPlaybackLevel.oneGif]).
  static bool get oneAtATime => _effective == GifPlaybackLevel.oneGif;

  /// Pointing at a still GIF or emoji plays it (only where the slider
  /// exists, so other platforms keep their behaviour).
  static bool get hoverToPlay => supported;

  static Future<void> load() async {
    if (!supported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      for (final l in GifPlaybackLevel.values) {
        if (l.name == saved) level.value = l;
      }
      BackgroundPause._syncLoops();
    } catch (e, s) {
      Logs().w('Could not read the GIF playback setting', e, s);
    }
  }

  static Future<void> setLevel(GifPlaybackLevel value) async {
    level.value = value;
    BackgroundPause._syncLoops();
    final prefs = await SharedPreferences.getInstance();
    // By name, so adding steps later doesn't shift saved choices.
    await prefs.setString(_key, value.name);
  }
}

/// Plays [builder]'s animation while the mouse is over it, where
/// [GifPlayback.hoverToPlay] allows. [builder] gets whether it's hovered.
class HoverToPlay extends StatefulWidget {
  final Widget Function(BuildContext context, bool hovered) builder;

  const HoverToPlay({required this.builder, super.key});

  @override
  State<HoverToPlay> createState() => _HoverToPlayState();
}

class _HoverToPlayState extends State<HoverToPlay> {
  bool _hovered = false;

  void _set(bool v) {
    if (_hovered != v && mounted) setState(() => _hovered = v);
  }

  @override
  Widget build(BuildContext context) {
    if (!GifPlayback.hoverToPlay) return widget.builder(context, false);
    return MouseRegion(
      onEnter: (_) => _set(true),
      onExit: (_) => _set(false),
      child: widget.builder(context, _hovered),
    );
  }
}

/// Wraps a message list's scroll view: while it scrolls, looping
/// animations everywhere hold still (see [ScrollPause]). Scrolls inside it
/// (a wide code block, say) count too.
class PauseWhileScrolling extends StatefulWidget {
  final Widget child;

  const PauseWhileScrolling({required this.child, super.key});

  @override
  State<PauseWhileScrolling> createState() => _PauseWhileScrollingState();
}

class _PauseWhileScrollingState extends State<PauseWhileScrolling> {
  /// Scrolls that have started and not ended yet.
  int _running = 0;
  Timer? _settle;

  bool _onScroll(ScrollNotification n) {
    if (n is ScrollStartNotification) {
      _running++;
      _settle?.cancel();
      _settle = null;
      ScrollPause._set(this, true);
    } else if (n is ScrollEndNotification) {
      if (_running > 0) _running--;
      if (_running == 0) {
        _settle?.cancel();
        _settle = Timer(ScrollPause.settle, () {
          _settle = null;
          if (_running == 0) ScrollPause._set(this, false);
        });
      }
    }
    return false;
  }

  @override
  void dispose() {
    _settle?.cancel();
    ScrollPause._set(this, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: widget.child,
      );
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
/// [BackgroundPause.loopsPaused] is set (window in the background, or a
/// message list scrolling).
///
/// An [Image] under a paused [TickerMode] doesn't show at all until it
/// unpauses if it hadn't loaded yet; use [PauseImageInBackground] for
/// images.
class PauseInBackground extends StatelessWidget {
  final Widget child;

  const PauseInBackground({required this.child, super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: BackgroundPause.loopsPaused,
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

  /// Also hold still where Settings > Media > GIF playback keeps inline
  /// GIFs still (Windows), playing while the mouse is over it. Off for
  /// images that fill a large area, like a chat background.
  final bool followsGifPlayback;

  const PauseImageInBackground({
    required this.builder,
    this.frameBuilder,
    this.followsGifPlayback = true,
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
      // Rebuild so a hold (background, scrolling, GIF playback) applies now
      // that the first frame is on screen.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
    return widget.frameBuilder?.call(
          context,
          child,
          frame,
          wasSynchronouslyLoaded,
        ) ??
        child;
  }

  Widget _paused(BuildContext context, bool hovered) => ListenableBuilder(
    listenable: Listenable.merge([
      BackgroundPause.loopsPaused,
      GifPlayback.level,
    ]),
    builder: (context, _) {
      final held =
          BackgroundPause.loopsPaused.value ||
          (widget.followsGifPlayback && !GifPlayback.inlinePlay && !hovered);
      return TickerMode(
        enabled: !held || !_shown,
        child: widget.builder(context, _frame),
      );
    },
  );

  @override
  Widget build(BuildContext context) => widget.followsGifPlayback
      ? HoverToPlay(builder: _paused)
      : _paused(context, false);
}
