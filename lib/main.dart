import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'app.dart';
import 'desktop/app_quit.dart';
import 'desktop/background_pause.dart';
import 'desktop/close_to_tray.dart';
import 'desktop/desktop_prefs_store.dart';
import 'diagnostics/app_log.dart';
import 'emotes/emote_cache.dart';
import 'matrix/client_setup.dart';
import 'notifications/notification_service.dart';
import 'search/index/history_index.dart';
import 'share/share_receiver.dart';
import 'shortcuts/shortcut_bindings.dart';
import 'theme/emoji_font.dart';
import 'theme/theme_prefs.dart';
import 'widgets/avatar_cache/avatar_disk_cache.dart';
import 'widgets/mxc_avatar.dart';

// Uncaught errors anywhere in the app are recorded for Settings >
// Diagnostics (lib/diagnostics/app_log.dart).
Future<void> main(List<String> args) => AppLog.runGuarded(() => _main(args));

Future<void> _main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Windows/Linux: one settings store for both shared_preferences APIs, so
  // saving one setting can't wipe another (lib/desktop/desktop_prefs_store.dart).
  DesktopPrefsFile.register();

  // Android starts the app headless with this flag to deliver a UnifiedPush
  // message while dampchat is closed: fetch, decrypt and notify, no UI.
  final background = args.contains('--unifiedpush-bg');

  // On-device diagnostic log and crash capture (Settings > Diagnostics).
  // First, so errors while starting up are caught too.
  await AppLog.start(background: background);

  // Loads the vodozemac crypto library and opens the local database, then
  // restores any saved session so a returning user skips the login page.
  final client = await createMatrixClient();
  if (background) client.backgroundSync = false;
  AppLog.instance.watchClient(client);
  await client.init(waitForFirstSync: false);

  final notifications = NotificationService.instance = NotificationService(
    client,
  );
  await notifications.start(background: background);
  if (background) return;

  // Avatar thumbnails saved on disk, so icons show on the first frame.
  await AvatarDiskCache.load();
  client.onLoginStateChanged.stream.listen((state) {
    if (state == LoginState.loggedOut) {
      unawaited(MxcAvatar.forgetAll());
      unawaited(EmoteCache.clear());
    }
  });
  // Custom emoji saved on disk, and every usable one downloaded ahead of
  // time (Settings › Media › Custom emoji).
  await EmoteCache.start(client);

  // The on-device copy of message history that search reads (Settings ›
  // Search). Not on web.
  unawaited(HistoryIndex.startForApp(client));

  // Read the saved theme first so the app doesn't flash the default one.
  await ThemePrefs.load();
  await EmojiFont.load();
  // Windows: whether the close button hides to the tray.
  unawaited(CloseToTray.load());
  // Windows: leave any call before the window closes (see AppQuit).
  AppQuit.start();
  // Desktop: whether animations stop while the window isn't active.
  unawaited(BackgroundPause.load());
  // Whether GIFs hold still while a message list scrolls.
  unawaited(ScrollPause.load());
  unawaited(GifPlayback.load());
  // The user's keyboard shortcuts (defaults until read).
  unawaited(ShortcutBindings.instance.load());
  // Android/iOS: files and links shared from other apps.
  ShareReceiver.instance.start();
  runApp(DampchatApp(client: client));
}
