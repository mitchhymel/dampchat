import 'package:flutter/foundation.dart';
import 'package:flutter_vodozemac/flutter_vodozemac.dart' as vod;
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as sqflite_ffi;

import '../calls/rtc_membership.dart';
import '../emotes/image_packs.dart';
import '../encryption/offline_device.dart';
import '../encryption/qr_scan_page.dart';
import '../media/upload_progress.dart';
import '../rooms/member_colors.dart';

const _clientName = 'dampchat';

/// Builds the single [Client] the app uses.
///
/// End-to-end encryption: the Matrix SDK turns encryption on automatically
/// once vodozemac is loaded. On web the wasm build is served from `web/pkg/`
/// (see README for how to refresh it when bumping the vodozemac version).
Future<Client> createMatrixClient() async {
  await vod.init();
  final offlineDevice = await OfflineDevicePrefs.enabled();

  final httpClient = ProgressHttpClient();
  final client = Client(
    _clientName,
    database: await MatrixSdkDatabase.init(
      _clientName,
      // Web: null makes the SDK fall back to IndexedDB.
      database: kIsWeb ? null : await _openDatabase(),
    ),
    // Verification by emoji/numbers, by showing a QR code everywhere, and
    // by scanning one on phones (which have a camera to point).
    verificationMethods: {
      KeyVerificationMethod.emoji,
      KeyVerificationMethod.numbers,
      KeyVerificationMethod.qrShow,
      KeyVerificationMethod.reciprocate,
      if (canScanQr) KeyVerificationMethod.qrScan,
    },
    // Runs heavy crypto work (key derivation etc.) off the UI isolate.
    nativeImplementations: kIsWeb
        ? NativeImplementations.dummy
        : NativeImplementationsIsolate(compute, vodozemacInit: vod.init),
    // Reports how far attachment uploads have got, for the progress bar,
    // and renews the access token before it's sent expired.
    httpClient: httpClient,
    // How long a message keeps trying to send while the server can't be
    // reached (default 1 minute). Messages go one at a time per room, so
    // when the first one gave up after a minute (phone in a lift, app in
    // the background) the ones written after it went first and it was left
    // "Not sent". Five minutes covers most drops and keeps them in order;
    // longer ones are sent again by AutoResend.
    sendTimelineEventTimeout: const Duration(minutes: 5),
    // An offline (dehydrated) device collects keys for messages sent while
    // no session is signed in (Settings › Encryption).
    enableDehydratedDevices: offlineDevice,
    dehydratedDeviceDisplayName: OfflineDevicePrefs.displayName,
    // Retry with a refresh token when the server soft-logs us out.
    onSoftLogout: (client) => client.refreshAccessToken(),
    // Image packs are needed outside the open room: a space's packs work
    // in all its rooms, and the composer and reaction picker list them.
    // Call members too, so the room list can show which rooms have a call
    // going on without opening them.
    importantStateEvents: {
      roomPackType,
      roomPackTypeUnstable,
      callMemberType,
      memberColorsType,
    },
    // Reactions count as a room's latest event too (on top of the SDK's
    // messages, stickers and calls), so the room list can say
    // "Sam reacted 👍 to "see you there"" (lib/home/reaction_preview.dart).
    roomPreviewLastEvents: {EventTypes.Reaction},
  );
  // Renews an expiring access token before a request goes out with it.
  httpClient.client = client;
  return client;
}

Future<sqflite.Database> _openDatabase() =>
    openAppDatabase('$_clientName.sqlite');

/// Where a database file of the app lives (not on web).
Future<String> appDatabasePath(String fileName) async {
  final dir = await getApplicationSupportDirectory();
  return p.join(dir.path, fileName);
}

/// The SDK's database file, for Settings › Search to show its size.
Future<String> sdkDatabasePath() => appDatabasePath('$_clientName.sqlite');

/// Opens (creating if needed) a SQLite file in the app's support folder.
Future<sqflite.Database> openAppDatabase(String fileName) async {
  final path = await appDatabasePath(fileName);

  // Android and iOS have a platform sqflite plugin. Windows (and other
  // desktops) use the FFI implementation backed by a bundled sqlite3.
  final isMobile =
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
  if (isMobile) return sqflite.openDatabase(path);

  sqflite_ffi.sqfliteFfiInit();
  return sqflite_ffi.databaseFactoryFfi.openDatabase(path);
}
