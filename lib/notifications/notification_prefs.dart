import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Notification settings that belong to this device only, as opposed to the
/// account-wide Matrix push rules (see push_rule_categories.dart).
class NotificationPrefs extends ChangeNotifier {
  static const _kShowOnDevice = 'notifications.showOnDevice';
  static const _kShowPreview = 'notifications.showPreview';
  static const _kPushEndpoint = 'notifications.pushEndpoint';
  static const _kPushGateway = 'notifications.pushGateway';
  static const _kPushAppId = 'notifications.pushAppId';
  static const _kPushProvider = 'notifications.pushProvider';

  final SharedPreferencesAsync _store = SharedPreferencesAsync();

  bool _showOnDevice = true;
  bool _showPreview = true;
  String? _pushEndpoint;
  String? _pushGateway;
  String? _pushAppId;
  String? _pushProvider;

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

  Future<void> load() async {
    try {
      _showOnDevice = await _store.getBool(_kShowOnDevice) ?? true;
      _showPreview = await _store.getBool(_kShowPreview) ?? true;
      _pushEndpoint = await _store.getString(_kPushEndpoint);
      _pushGateway = await _store.getString(_kPushGateway);
      _pushAppId = await _store.getString(_kPushAppId);
      _pushProvider = await _store.getString(_kPushProvider);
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

  Future<void> _put(String key, String? value) =>
      value == null ? _store.remove(key) : _store.setString(key, value);
}
