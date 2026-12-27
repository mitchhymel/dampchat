import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';

import 'calls/call_notification.dart';
import 'calls/call_pip.dart';
import 'calls/call_prefs.dart';
import 'calls/platform/headset_mute.dart';
import 'desktop/background_pause.dart';
import 'encryption/key_backup.dart';
import 'encryption/key_verification_dialog.dart';
import 'home/home_page.dart';
import 'pages/login_page.dart';
import 'presence/presence.dart';
import 'theme/dampchat_theme.dart';
import 'theme/text_zoom.dart';
import 'theme/theme_prefs.dart';
import 'updates/app_updater.dart';
import 'updates/update_ui.dart';
import 'widgets/fold.dart';
import 'widgets/motion.dart';
import 'widgets/tap_dismisses_keyboard.dart';

class DampchatApp extends StatefulWidget {
  final Client client;

  const DampchatApp({required this.client, super.key});

  @override
  State<DampchatApp> createState() => _DampchatAppState();
}

class _DampchatAppState extends State<DampchatApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final StreamSubscription<KeyVerification> _verificationSub;
  late final KeyBackupLoader _keyBackup;
  late final PresenceController _presence;
  late final StreamSubscription<AppRelease> _updateSub;

  @override
  void initState() {
    super.initState();
    // Another session (e.g. Element) asked to verify this one: pop up the
    // emoji flow wherever the user is.
    _verificationSub = widget.client.onKeyVerificationRequest.stream.listen((
      request,
    ) {
      // The overlay's context sits below the Navigator, so showDialog finds it.
      final overlayContext = _navigatorKey.currentState?.overlay?.context;
      if (overlayContext != null && overlayContext.mounted) {
        KeyVerificationDialog.show(overlayContext, request);
      }
    });
    _keyBackup = KeyBackupLoader(widget.client)..start();
    _presence = PresenceController(widget.client)..start();
    // Windows: a newer release turned up in the background check.
    _updateSub = AppUpdater.instance.onUpdateFound.listen((release) {
      final overlayContext = _navigatorKey.currentState?.overlay?.context;
      if (overlayContext != null && overlayContext.mounted) {
        showUpdateDialog(overlayContext, release);
      }
    });
    AppUpdater.instance.start();
    CallPrefs.load();
    CallNotification.instance.start(_navigatorKey);
    HeadsetMute.instance.start();
  }

  @override
  void dispose() {
    _verificationSub.cancel();
    _keyBackup.dispose();
    _presence.dispose();
    _updateSub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final client = widget.client;
    return ListenableBuilder(
      listenable: Listenable.merge([
        ThemePrefs.config,
        MotionPrefs.reduceMotion,
      ]),
      builder: (context, _) => _app(client, ThemePrefs.config.value),
    );
  }

  Widget _app(Client client, ThemeConfig theme) => MaterialApp(
    title: 'dampchat',
    navigatorKey: _navigatorKey,
    navigatorObservers: [CallRouteObserver.instance],
    theme: buildDampTheme(
      Brightness.light,
      colors: theme.light,
      style: theme.style,
      fontFamily: theme.fontFamily,
    ),
    darkTheme: buildDampTheme(
      Brightness.dark,
      colors: theme.dark,
      style: theme.style,
      fontFamily: theme.fontFamily,
    ),
    themeMode: theme.mode,
    themeAnimationStyle: MotionPrefs.reduceMotion.value
        ? AnimationStyle.noAnimation
        : null,
    // Settings › Appearance › Text size scales every text in the app,
    // on top of the system's own text scaling.
    builder: (context, child) {
      final mq = MediaQuery.of(context);
      final system = mq.textScaler.scale(ThemeConfig.defaultFontSize);
      return MediaQuery(
        data: withSimulatedFold(mq).copyWith(
          textScaler: TextScaler.linear(
            system / ThemeConfig.defaultFontSize * theme.textScale,
          ),
          // Settings › Appearance › Reduce motion, on top of the
          // system's setting. The app's transitions all check this.
          disableAnimations:
              mq.disableAnimations || MotionPrefs.reduceMotion.value,
        ),
        // Desktop: animations stop while the window isn't active, so an
        // idle window in the background draws nothing.
        child: BackgroundAnimationPause(
          // Ctrl+wheel, pinch and Ctrl+plus/minus change the text size.
          child: TextZoom(
            // The floating call window sits over every page.
            child: Stack(
              fit: StackFit.expand,
              children: [
                TapDismissesKeyboard(child: child!),
                CallPip(navigatorKey: _navigatorKey),
              ],
            ),
          ),
        ),
      );
    },
    // Swap between login and the home layout whenever the login state
    // changes.
    home: StreamBuilder(
      stream: client.onLoginStateChanged.stream,
      builder: (context, _) => client.isLogged()
          ? HomePage(client: client)
          : LoginPage(client: client),
    ),
  );
}
