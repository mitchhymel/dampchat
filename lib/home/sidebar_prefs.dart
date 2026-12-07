import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The room list sidebar's width and collapsed state on wide layouts
/// (desktop, tablets), kept on this device.
class SidebarPrefs {
  /// Narrowest the expanded list gets: room names and previews still read.
  static const minWidth = 260.0;

  /// Widest it gets, so the chat keeps most of the window.
  static const maxWidth = 520.0;

  static const defaultWidth = 340.0;

  /// The collapsed, avatars-only rail.
  static const railWidth = 72.0;

  /// The chat keeps at least this much beside the list.
  static const minChatWidth = 380.0;

  static const _widthKey = 'sidebar.width';
  static const _collapsedKey = 'sidebar.collapsed';
  static final _store = SharedPreferencesAsync();

  static final width = ValueNotifier<double>(defaultWidth);
  static final collapsed = ValueNotifier<bool>(false);
  static Future<void>? _loading;

  /// Reads the saved values once; the notifiers start at the defaults.
  static Future<void> load() => _loading ??= () async {
    try {
      final w = await _store.getDouble(_widthKey);
      if (w != null) width.value = w.clamp(minWidth, maxWidth);
      collapsed.value = await _store.getBool(_collapsedKey) ?? false;
    } catch (_) {
      // Keep the defaults.
    }
  }();

  /// The widest the list may be in a window [windowWidth] wide, with
  /// [reserved] taken by a panel right of the chat (search).
  static double maxFor(double windowWidth, {double reserved = 0}) =>
      (windowWidth - minChatWidth - reserved).clamp(minWidth, maxWidth);

  static void setWidth(double value) {
    width.value = value.clamp(minWidth, maxWidth);
  }

  static Future<void> saveWidth() async {
    try {
      await _store.setDouble(_widthKey, width.value);
    } catch (e) {
      debugPrint('Could not save sidebar width: $e');
    }
  }

  static Future<void> setCollapsed(bool value) async {
    collapsed.value = value;
    try {
      await _store.setBool(_collapsedKey, value);
    } catch (e) {
      debugPrint('Could not save sidebar state: $e');
    }
  }
}
