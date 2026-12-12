import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings > Media > Pause animations in the background (desktop, on by
/// default).
///
/// While the dampchat window isn't the active window (another app has
/// focus, or it's minimized or in the tray), every animation stops: GIFs,
/// animated emoji, spinners, the typing dots. With nothing moving, Flutter
/// draws no new frames, so the app stops using the GPU while it sits in the
/// background.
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

/// Turns off [TickerMode] for the whole app while the window isn't active,
/// when [BackgroundPause.enabled] is on. Sits above the Navigator, so every
/// route, overlay and dialog is covered.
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != _state) setState(() => _state = state);
  }

  @override
  Widget build(BuildContext context) {
    if (!BackgroundPause.supported) return widget.child;
    return ValueListenableBuilder<bool>(
      valueListenable: BackgroundPause.enabled,
      // The child is passed through, so toggling only rebuilds TickerMode.
      child: widget.child,
      builder: (context, on, child) => TickerMode(
        // null: the window hasn't reported a state yet (startup).
        enabled: !on || _state == null || _state == AppLifecycleState.resumed,
        child: child!,
      ),
    );
  }
}
