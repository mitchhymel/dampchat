import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

import '../local_notifier.dart';
import '../notification_prefs.dart';
import 'remote_push_stub.dart'
    if (dart.library.io) 'remote_push_io.dart'
    as impl;

/// Remote push: lets the homeserver wake this device when the app is closed.
///
/// Android uses UnifiedPush (a distributor app such as ntfy delivers the
/// pushes, no Google account or Firebase project needed). iOS, Windows and
/// web only get notifications while the app is running for now; see
/// docs/push-notifications.md for what remote push there needs.
abstract class RemotePush extends ChangeNotifier {
  factory RemotePush({
    required Client client,
    required NotificationPrefs prefs,
    required LocalNotifier notifier,
    required bool Function() isForeground,
  }) => impl.createRemotePush(
    client: client,
    prefs: prefs,
    notifier: notifier,
    isForeground: isForeground,
  );

  RemotePush.base();

  /// Whether this platform has remote push in this build.
  bool get isSupported => false;

  /// The UnifiedPush distributor app in use (package name), if any.
  String? get distributor => null;

  /// Last registration problem, for Settings to show.
  String? get error => null;

  /// Sets up handlers and, unless the user turned this device off,
  /// re-registers with the saved distributor (needed at every start).
  Future<void> init({required bool background}) async {}

  /// Distributor apps installed on this device.
  Future<List<String>> listDistributors() async => const [];

  /// Picks [distributor] and registers with it.
  Future<void> useDistributor(String distributor) async {}

  /// Registers again with the saved or default distributor.
  Future<void> enable() async {}

  /// Unregisters and removes this device's pusher from the homeserver.
  Future<void> disable() async {}
}
