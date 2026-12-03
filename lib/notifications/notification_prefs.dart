import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Notification settings that belong to this device only, as opposed to the
/// account-wide Matrix push rules (see push_rule_categories.dart).
class NotificationPrefs extends ChangeNotifier {
  static const _kShowOnDevice = 'notifications.showOnDevice';
  static const _kShowPreview = 'notifications.showPreview';
  static const _kPushEndpoint = 'notifications.pushEndpoint';
  static const _kPushGateway = 'notifications.pushGateway';

  final SharedPreferencesAsync _store = SharedPreferencesAsync();

  bool _showOnDevice = true;
  bool _showPreview = true;
  String? _pushEndpoint;
  String? _pushGateway;

  /// Whether this device shows notifications at all. Turning it off also
  /// removes this device's pusher, so the server stops waking it up.
  bool get showOnDevice => _showOnDevice;

  /// Whether notifications include the message text, or just "New message".
  bool get showPreview => _showPreview;

  /// UnifiedPush endpoint the server currently sends pushes to, if any.
  String? get pushEndpoint => _pushEndpoint;

  /// Matrix push gateway that forwards to [pushEndpoint].
  String? get pushGateway => _pushGateway;

  Future<void> load() async {
    try {
      _showOnDevice = await _store.getBool(_kShowOnDevice) ?? true;
      _showPreview = await _store.getBool(_kShowPreview) ?? true;
      _pushEndpoint = await _store.getString(_kPushEndpoint);
      _pushGateway = await _store.getString(_kPushGateway);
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

  Future<void> setPushTarget({String? endpoint, String? gateway}) async {
    _pushEndpoint = endpoint;
    _pushGateway = gateway;
    notifyListeners();
    if (endpoint == null) {
      await _store.remove(_kPushEndpoint);
    } else {
      await _store.setString(_kPushEndpoint, endpoint);
    }
    if (gateway == null) {
      await _store.remove(_kPushGateway);
    } else {
      await _store.setString(_kPushGateway, gateway);
    }
  }
}
