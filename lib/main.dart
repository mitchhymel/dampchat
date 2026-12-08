import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'matrix/client_setup.dart';
import 'notifications/notification_service.dart';
import 'theme/emoji_font.dart';
import 'theme/theme_prefs.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Android starts the app headless with this flag to deliver a UnifiedPush
  // message while dampchat is closed: fetch, decrypt and notify, no UI.
  final background = args.contains('--unifiedpush-bg');

  // Loads the vodozemac crypto library and opens the local database, then
  // restores any saved session so a returning user skips the login page.
  final client = await createMatrixClient();
  if (background) client.backgroundSync = false;
  await client.init(waitForFirstSync: false);

  final notifications = NotificationService.instance = NotificationService(
    client,
  );
  await notifications.start(background: background);
  if (background) return;

  // Read the saved theme first so the app doesn't flash the default one.
  await ThemePrefs.load();
  await EmojiFont.load();
  runApp(DampchatApp(client: client));
}
