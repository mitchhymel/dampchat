import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';

import 'encryption/key_backup.dart';
import 'encryption/key_verification_dialog.dart';
import 'home/home_page.dart';
import 'pages/login_page.dart';
import 'theme/dampchat_theme.dart';
import 'updates/app_updater.dart';
import 'updates/update_ui.dart';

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
    // Windows: a newer release turned up in the background check.
    _updateSub = AppUpdater.instance.onUpdateFound.listen((release) {
      final overlayContext = _navigatorKey.currentState?.overlay?.context;
      if (overlayContext != null && overlayContext.mounted) {
        showUpdateDialog(overlayContext, release);
      }
    });
    AppUpdater.instance.start();
  }

  @override
  void dispose() {
    _verificationSub.cancel();
    _keyBackup.dispose();
    _updateSub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final client = widget.client;
    return MaterialApp(
      title: 'dampchat',
      navigatorKey: _navigatorKey,
      theme: buildDampTheme(Brightness.light),
      darkTheme: buildDampTheme(Brightness.dark),
      // Dark by default; a light/system toggle can come with settings.
      themeMode: ThemeMode.dark,
      // Swap between login and the home layout whenever the login state changes.
      home: StreamBuilder(
        stream: client.onLoginStateChanged.stream,
        builder: (context, _) => client.isLogged()
            ? HomePage(client: client)
            : LoginPage(client: client),
      ),
    );
  }
}
