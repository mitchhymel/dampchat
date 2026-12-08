/// The sounds a new-message notification can make (Settings >
/// Notifications > Sound). Licenses and sources: assets/sounds/CREDITS.md.
class NotificationSound {
  /// Stored in prefs; also names `assets/sounds/<id>.wav` and the Android
  /// resource `res/raw/notif_<id>.ogg`.
  final String id;
  final String name;

  /// Where it comes from, shown under its name.
  final String credit;

  const NotificationSound(this.id, this.name, this.credit);

  String get assetPath => 'assets/sounds/$id.wav';

  /// The Android raw resource name (without extension).
  String get androidResource => 'notif_$id';
}

/// Choice ids that aren't a bundled sound.
class SoundChoice {
  SoundChoice._();

  /// No sound.
  static const none = 'none';

  /// The platform's own notification sound.
  static const system = 'system';

  /// The file the user uploaded.
  static const custom = 'custom';

  /// What new installs use.
  static const defaultChoice = 'ocean_message';
}

const _dampchat = 'Made for dampchat · CC0';
const _ocean = 'KDE Ocean sound theme · CC BY-SA 4.0';
const _oxygen = 'KDE Oxygen sounds · LGPL 3';

const notificationSounds = <NotificationSound>[
  NotificationSound('ocean_message', 'Ocean Message', _ocean),
  NotificationSound('ocean_mail', 'Ocean Mail', _ocean),
  NotificationSound('ocean_success', 'Ocean Success', _ocean),
  NotificationSound('ocean_bell', 'Ocean Bell', _ocean),
  NotificationSound('ocean_info', 'Ocean Info', _ocean),
  NotificationSound('droplet', 'Droplet', _dampchat),
  NotificationSound('ping', 'Ping', _dampchat),
  NotificationSound('pop', 'Pop', _dampchat),
  NotificationSound('oxygen_message', 'Oxygen Message', _oxygen),
  NotificationSound('oxygen_highlight', 'Oxygen Highlight', _oxygen),
  NotificationSound('oxygen_contact', 'Oxygen Contact', _oxygen),
  NotificationSound('oxygen_mail', 'Oxygen Mail', _oxygen),
];

NotificationSound? bundledSound(String id) {
  for (final s in notificationSounds) {
    if (s.id == id) return s;
  }
  return null;
}
