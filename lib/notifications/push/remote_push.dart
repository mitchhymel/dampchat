import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

import '../local_notifier.dart';
import '../notification_prefs.dart';
import 'remote_push_stub.dart'
    if (dart.library.io) 'remote_push_io.dart'
    as impl;

/// Services that can wake this device for a push while dampchat is closed.
enum PushProvider {
  /// Firebase Cloud Messaging, through dampchat's Sygnal gateway.
  firebase('firebase'),

  /// UnifiedPush, through a distributor app the user picks (ntfy, Sunup…).
  unifiedPush('unifiedpush');

  /// Stored in [NotificationPrefs.pushProvider].
  final String id;
  const PushProvider(this.id);

  static PushProvider? fromId(String? id) =>
      values.where((p) => p.id == id).firstOrNull;
}

/// Remote push: lets the homeserver wake this device when the app is closed.
///
/// Android lets the user choose Firebase or UnifiedPush (with a distributor
/// app such as ntfy or Sunup). iOS uses Firebase. Windows and web only get
/// notifications while the app is running for now; see
/// docs/push-notifications.md.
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

  /// Whether the user can choose between providers here (Android).
  bool get canChooseProvider => false;

  /// The provider in use, or null when push is off or nothing is available.
  PushProvider? get provider => null;

  /// The UnifiedPush distributor app in use (package name), if any.
  String? get distributor => null;

  /// Why Firebase can't be used in this build, or null if it can.
  String? get firebaseUnavailableReason => 'Not available on this platform';

  /// Last registration problem, for Settings to show.
  String? get error => null;

  /// Sets up handlers and, unless the user turned this device off,
  /// registers again with the chosen provider (needed at every start).
  Future<void> init({required bool background}) async {}

  /// UnifiedPush distributor apps installed on this device.
  Future<List<String>> listDistributors() async => const [];

  /// Switches to Firebase, removing the UnifiedPush pusher.
  Future<void> useFirebase() async {}

  /// Switches to UnifiedPush through [distributor], removing the previous
  /// pusher (Firebase or another distributor).
  Future<void> useUnifiedPush(String distributor) async {}

  /// Registers again with the chosen (or best available) provider.
  Future<void> enable() async {}

  /// Unregisters and removes this device's pusher from the homeserver.
  /// The chosen provider is kept for when push is turned back on.
  Future<void> disable() async {}
}

/// A UnifiedPush distributor app dampchat knows and can recommend.
class KnownDistributor {
  final String packageName;
  final String name;
  final String description;

  /// Where to install it.
  final List<({String label, String url})> installLinks;

  /// Shown once installed, if it needs a step before it works.
  final String? setupHint;

  const KnownDistributor({
    required this.packageName,
    required this.name,
    required this.description,
    required this.installLinks,
    this.setupHint,
  });
}

/// The distributors Settings always offers, installed or not.
const recommendedDistributors = [
  KnownDistributor(
    packageName: 'io.heckel.ntfy',
    name: 'ntfy',
    description: 'Uses ntfy.sh or your own ntfy server',
    installLinks: [
      (
        label: 'Play Store',
        url: 'https://play.google.com/store/apps/details?id=io.heckel.ntfy',
      ),
      (label: 'F-Droid', url: 'https://f-droid.org/packages/io.heckel.ntfy/'),
    ],
  ),
  KnownDistributor(
    packageName: 'org.unifiedpush.distributor.sunup',
    name: 'Sunup',
    description: "Uses Mozilla's push server, nothing to set up",
    installLinks: [
      (
        label: 'F-Droid',
        url: 'https://f-droid.org/packages/org.unifiedpush.distributor.sunup/',
      ),
    ],
    setupHint: 'Open Sunup once and allow what it asks for',
  ),
];

/// Display name for a distributor package.
String distributorName(String packageName) =>
    recommendedDistributors
        .where((d) => d.packageName == packageName)
        .firstOrNull
        ?.name ??
    switch (packageName) {
      'org.unifiedpush.distributor.nextpush' => 'NextPush',
      'org.unifiedpush.distributor.fcm' => 'FCM distributor',
      _ => packageName,
    };
