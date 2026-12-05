import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/dampchat_theme.dart';

/// How much room each row of the room list gets.
enum RoomListDensity {
  /// More space around the avatar, name and preview. The default.
  comfortable,

  /// The original, tighter rows that fit more rooms on screen.
  compact;

  static RoomListDensity parse(String? name) => RoomListDensity.values
      .firstWhere((d) => d.name == name, orElse: () => comfortable);
}

/// Appearance choices kept on this device (a phone and a desktop often
/// want different density), in shared preferences.
class AppearancePrefs {
  static const _densityKey = 'appearance.room_list_density';
  static final _store = SharedPreferencesAsync();

  static ValueNotifier<RoomListDensity>? _density;

  /// The room list density, updated when it changes in Settings. Starts at
  /// the default and switches to the saved choice once it's read.
  static ValueListenable<RoomListDensity> get roomListDensity {
    var n = _density;
    if (n == null) {
      final created = n = _density = ValueNotifier(RoomListDensity.comfortable);
      _load(created);
    }
    return n;
  }

  static Future<void> _load(ValueNotifier<RoomListDensity> into) async {
    try {
      into.value = RoomListDensity.parse(await _store.getString(_densityKey));
    } catch (_) {
      // Keep the default.
    }
  }

  static Future<void> setRoomListDensity(RoomListDensity value) async {
    roomListDensity;
    _density!.value = value;
    await _store.setString(_densityKey, value.name);
  }
}

/// Settings › Appearance: how the app looks on this device.
class AppearanceSettings extends StatelessWidget {
  const AppearanceSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: const Text('Appearance'),
      ),
      body: ValueListenableBuilder<RoomListDensity>(
        valueListenable: AppearancePrefs.roomListDensity,
        builder: (context, density, _) => RadioGroup<RoomListDensity>(
          groupValue: density,
          onChanged: (v) {
            if (v != null) AppearancePrefs.setRoomListDensity(v);
          },
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text(
                  'Room list',
                  style: TextStyle(
                    color: c.accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const RadioListTile<RoomListDensity>(
                value: RoomListDensity.comfortable,
                title: Text('Comfortable'),
                subtitle: Text(
                  'More space around each room’s picture, name and latest '
                  'message.',
                ),
              ),
              const RadioListTile<RoomListDensity>(
                value: RoomListDensity.compact,
                title: Text('Compact'),
                subtitle: Text('Tighter rows, so more rooms fit on screen.'),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(
                  'Saved on this device only.',
                  style: TextStyle(color: c.muted, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
