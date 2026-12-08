import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'notification_sounds.dart';

/// What the taskbar / dock icon shows about unread messages (desktop).
enum TaskbarBadgeMode {
  /// A red count for mentions, direct messages and invites, and a red dot
  /// for other unread messages.
  all,

  /// Only the count of mentions, direct messages and invites.
  mentions,

  /// Nothing.
  off;

  static TaskbarBadgeMode parse(String? name) => TaskbarBadgeMode.values
      .firstWhere((m) => m.name == name, orElse: () => TaskbarBadgeMode.all);

  String get label => switch (this) {
    TaskbarBadgeMode.all => 'All unread',
    TaskbarBadgeMode.mentions => 'Mentions & DMs',
    TaskbarBadgeMode.off => 'Off',
  };
}

/// Notification settings that belong to this device only, as opposed to the
/// account-wide Matrix push rules (see push_rule_categories.dart).
class NotificationPrefs extends ChangeNotifier {
  static const _kShowOnDevice = 'notifications.showOnDevice';
  static const _kShowPreview = 'notifications.showPreview';
  static const _kPushEndpoint = 'notifications.pushEndpoint';
  static const _kPushGateway = 'notifications.pushGateway';
  static const _kPushAppId = 'notifications.pushAppId';
  static const _kPushProvider = 'notifications.pushProvider';
  static const _kTaskbarBadge = 'notifications.taskbarBadge';
  static const _kTaskbarCall = 'notifications.taskbarCall';
  static const _kSound = 'notifications.sound';
  static const _kCustomSoundName = 'notifications.customSound.name';
  static const _kCustomSoundFile = 'notifications.customSound.file';
  static const _kCustomSoundUri = 'notifications.customSound.androidUri';
  static const _kCustomSoundVersion = 'notifications.customSound.version';

  final SharedPreferencesAsync _store = SharedPreferencesAsync();

  bool _showOnDevice = true;
  bool _showPreview = true;
  String? _pushEndpoint;
  String? _pushGateway;
  String? _pushAppId;
  String? _pushProvider;
  TaskbarBadgeMode _taskbarBadge = TaskbarBadgeMode.all;
  bool _taskbarCall = true;
  String _sound = SoundChoice.defaultChoice;
  String? _customSoundName;
  String? _customSoundFile;
  String? _customSoundUri;
  int _customSoundVersion = 0;

  /// Whether this device shows notifications at all. Turning it off also
  /// removes this device's pusher, so the server stops waking it up.
  bool get showOnDevice => _showOnDevice;

  /// Whether notifications include the message text, or just "New message".
  bool get showPreview => _showPreview;

  /// Pushkey of this device's pusher on the homeserver, if any: a
  /// UnifiedPush endpoint URL or a Firebase token.
  String? get pushEndpoint => _pushEndpoint;

  /// Matrix push gateway that forwards to [pushEndpoint].
  String? get pushGateway => _pushGateway;

  /// App id of the pusher registered with [pushEndpoint]; needed to delete
  /// it. Null for pushers saved before this was stored.
  String? get pushAppId => _pushAppId;

  /// Push provider the user chose ('firebase' or 'unifiedpush'), or null
  /// to pick one automatically.
  String? get pushProvider => _pushProvider;

  /// What the taskbar icon shows for unread messages (Windows, Linux).
  TaskbarBadgeMode get taskbarBadge => _taskbarBadge;

  /// Whether the taskbar icon shows a call icon while in a call (Windows).
  bool get taskbarCall => _taskbarCall;

  /// The new-message sound: a [NotificationSound] id or a [SoundChoice].
  String get sound => _sound;

  /// File name of the sound the user uploaded, if any.
  String? get customSoundName => _customSoundName;

  /// Where the uploaded sound is kept: a file path on native platforms, a
  /// data: URL on web.
  String? get customSoundFile => _customSoundFile;

  /// Android only: content:// URI of the uploaded sound in the system's
  /// Notifications folder, which notification channels can play.
  String? get customSoundUri => _customSoundUri;

  /// Goes up with every upload. Android channels can't change their sound,
  /// so each upload gets a channel of its own.
  int get customSoundVersion => _customSoundVersion;

  Future<void> load() async {
    try {
      _showOnDevice = await _store.getBool(_kShowOnDevice) ?? true;
      _showPreview = await _store.getBool(_kShowPreview) ?? true;
      _pushEndpoint = await _store.getString(_kPushEndpoint);
      _pushGateway = await _store.getString(_kPushGateway);
      _pushAppId = await _store.getString(_kPushAppId);
      _pushProvider = await _store.getString(_kPushProvider);
      _taskbarBadge = TaskbarBadgeMode.parse(
        await _store.getString(_kTaskbarBadge),
      );
      _taskbarCall = await _store.getBool(_kTaskbarCall) ?? true;
      _sound = await _store.getString(_kSound) ?? SoundChoice.defaultChoice;
      _customSoundName = await _store.getString(_kCustomSoundName);
      _customSoundFile = await _store.getString(_kCustomSoundFile);
      _customSoundUri = await _store.getString(_kCustomSoundUri);
      _customSoundVersion = await _store.getInt(_kCustomSoundVersion) ?? 0;
      if (_sound == SoundChoice.custom && _customSoundFile == null) {
        _sound = SoundChoice.defaultChoice;
      }
    } catch (e) {
      debugPrint('Could not load notification settings: $e');
    }
    notifyListeners();
  }

  Future<void> setShowOnDevice(bool value) async {
    _showOnDevice = value;
    notifyListeners();
    await _store.setBool(_kShowOnDevice, value);
  }

  Future<void> setShowPreview(bool value) async {
    _showPreview = value;
    notifyListeners();
    await _store.setBool(_kShowPreview, value);
  }

  Future<void> setTaskbarBadge(TaskbarBadgeMode value) async {
    _taskbarBadge = value;
    notifyListeners();
    await _store.setString(_kTaskbarBadge, value.name);
  }

  Future<void> setTaskbarCall(bool value) async {
    _taskbarCall = value;
    notifyListeners();
    await _store.setBool(_kTaskbarCall, value);
  }

  Future<void> setPushTarget({
    String? endpoint,
    String? gateway,
    String? appId,
  }) async {
    _pushEndpoint = endpoint;
    _pushGateway = gateway;
    _pushAppId = appId;
    notifyListeners();
    await _put(_kPushEndpoint, endpoint);
    await _put(_kPushGateway, gateway);
    await _put(_kPushAppId, appId);
  }

  Future<void> setPushProvider(String? provider) async {
    _pushProvider = provider;
    notifyListeners();
    await _put(_kPushProvider, provider);
  }

  Future<void> setSound(String sound) async {
    _sound = sound;
    notifyListeners();
    await _store.setString(_kSound, sound);
  }

  /// Records a newly uploaded sound (or removes it, with nulls).
  Future<void> setCustomSound({
    String? name,
    String? file,
    String? androidUri,
    int? version,
  }) async {
    _customSoundName = name;
    _customSoundFile = file;
    _customSoundUri = androidUri;
    if (version != null) _customSoundVersion = version;
    notifyListeners();
    await _put(_kCustomSoundName, name);
    await _put(_kCustomSoundFile, file);
    await _put(_kCustomSoundUri, androidUri);
    await _store.setInt(_kCustomSoundVersion, _customSoundVersion);
  }

  Future<void> _put(String key, String? value) =>
      value == null ? _store.remove(key) : _store.setString(key, value);
}
