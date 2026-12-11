import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How wide a window must be before side panels (members, search, inbox,
/// threads, media, pins, room settings) and a docked call open beside the
/// chat instead of as full pages. Kept on this device.
class LayoutPrefs {
  /// Below this the room list itself moves into a drawer, so panels can't
  /// sit beside the chat either.
  static const minPanelsWidth = 700.0;
  static const maxPanelsWidth = 1600.0;

  /// Low enough that a window snapped to half of a 4K screen at 200%
  /// scaling (960 logical px) still gets side panels.
  static const defaultPanelsWidth = 900.0;

  /// Slider steps.
  static const step = 20.0;

  /// With a panel open, the room list shrinks to its avatar rail rather
  /// than squeeze the chat narrower than this.
  static const minChatBesidePanel = 300.0;

  static const _key = 'layout.panels_min_width';
  static final _store = SharedPreferencesAsync();

  static final panelsMinWidth = ValueNotifier<double>(defaultPanelsWidth);
  static Future<void>? _loading;

  /// Reads the saved value once; the notifier starts at the default.
  static Future<void> load() => _loading ??= () async {
    try {
      final w = await _store.getDouble(_key);
      if (w != null) {
        panelsMinWidth.value = w.clamp(minPanelsWidth, maxPanelsWidth);
      }
    } catch (_) {
      // Keep the default.
    }
  }();

  /// Shows [value] right away; saves it only when [save] is set (at the end
  /// of a slider drag).
  static Future<void> setPanelsMinWidth(
    double value, {
    bool save = true,
  }) async {
    panelsMinWidth.value = value.clamp(minPanelsWidth, maxPanelsWidth);
    if (!save) return;
    try {
      await _store.setDouble(_key, panelsMinWidth.value);
    } catch (e) {
      debugPrint('Could not save panel width: $e');
    }
  }

  /// Whether a window [width] wide shows panels beside the chat.
  static bool panelsBesideChat(double width) => width >= panelsMinWidth.value;

  /// Whether Settings › Appearance offers this: on desktops and the web,
  /// where windows can be any width. Phones and tablets keep the default.
  static bool get showSetting =>
      kIsWeb ||
      !(defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
}
