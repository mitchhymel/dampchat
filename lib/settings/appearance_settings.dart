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

/// How messages in a room or thread are laid out.
enum MessageListStyle {
  /// Flat rows straight on the chat background, Discord style. The default.
  flat,

  /// The same rows, each message wrapped in its own rounded card so
  /// neighbouring messages are easy to tell apart.
  cards;

  static MessageListStyle parse(String? name) => MessageListStyle.values
      .firstWhere((s) => s.name == name, orElse: () => flat);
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

  static const _messageStyleKey = 'appearance.message_list_style';
  static ValueNotifier<MessageListStyle>? _messageStyle;

  /// The message list style, updated when it changes in Settings. Starts at
  /// the default and switches to the saved choice once it's read.
  static ValueListenable<MessageListStyle> get messageListStyle {
    var n = _messageStyle;
    if (n == null) {
      final created = n = _messageStyle = ValueNotifier(MessageListStyle.flat);
      () async {
        try {
          created.value = MessageListStyle.parse(
            await _store.getString(_messageStyleKey),
          );
        } catch (_) {
          // Keep the default.
        }
      }();
    }
    return n;
  }

  static Future<void> setMessageListStyle(MessageListStyle value) async {
    messageListStyle;
    _messageStyle!.value = value;
    await _store.setString(_messageStyleKey, value.name);
  }

  static const _tintCardsKey = 'appearance.tint_cards';
  static ValueNotifier<bool>? _tintCards;

  /// Cards style: whether the cards of members a space gave a color are
  /// tinted with it (their names always are). On by default.
  static ValueListenable<bool> get tintCards {
    var n = _tintCards;
    if (n == null) {
      final created = n = _tintCards = ValueNotifier(true);
      () async {
        try {
          created.value = await _store.getBool(_tintCardsKey) ?? true;
        } catch (_) {
          // Keep the default.
        }
      }();
    }
    return n;
  }

  static Future<void> setTintCards(bool value) async {
    tintCards;
    _tintCards!.value = value;
    await _store.setBool(_tintCardsKey, value);
  }

  static const _spaceThreadsKey = 'appearance.space_threads';
  static ValueNotifier<bool>? _spaceThreads;

  /// Whether a space's room list also shows its rooms' threads. Toggled
  /// from the space header; on by default.
  static ValueListenable<bool> get showSpaceThreads {
    var n = _spaceThreads;
    if (n == null) {
      final created = n = _spaceThreads = ValueNotifier(true);
      () async {
        try {
          created.value = await _store.getBool(_spaceThreadsKey) ?? true;
        } catch (_) {
          // Keep the default.
        }
      }();
    }
    return n;
  }

  static Future<void> setShowSpaceThreads(bool value) async {
    showSpaceThreads;
    _spaceThreads!.value = value;
    await _store.setBool(_spaceThreadsKey, value);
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
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          _Heading('Room list'),
          ValueListenableBuilder<RoomListDensity>(
            valueListenable: AppearancePrefs.roomListDensity,
            builder: (context, density, _) => RadioGroup<RoomListDensity>(
              groupValue: density,
              onChanged: (v) {
                if (v != null) AppearancePrefs.setRoomListDensity(v);
              },
              child: const Column(
                children: [
                  RadioListTile<RoomListDensity>(
                    value: RoomListDensity.comfortable,
                    title: Text('Comfortable'),
                    subtitle: Text(
                      'More space around each room’s picture, name and '
                      'latest message.',
                    ),
                  ),
                  RadioListTile<RoomListDensity>(
                    value: RoomListDensity.compact,
                    title: Text('Compact'),
                    subtitle: Text(
                      'Tighter rows, so more rooms fit on screen.',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          _Heading('Messages'),
          ValueListenableBuilder<MessageListStyle>(
            valueListenable: AppearancePrefs.messageListStyle,
            builder: (context, style, _) => RadioGroup<MessageListStyle>(
              groupValue: style,
              onChanged: (v) {
                if (v != null) AppearancePrefs.setMessageListStyle(v);
              },
              child: const Column(
                children: [
                  RadioListTile<MessageListStyle>(
                    value: MessageListStyle.flat,
                    title: Text('Flat'),
                    subtitle: Text(
                      'Messages sit straight on the background, grouped '
                      'under each sender’s name.',
                    ),
                  ),
                  RadioListTile<MessageListStyle>(
                    value: MessageListStyle.cards,
                    title: Text('Cards'),
                    subtitle: Text(
                      'Each message gets its own card, so it’s easy to see '
                      'where one ends and the next begins.',
                    ),
                  ),
                ],
              ),
            ),
          ),
          ValueListenableBuilder<MessageListStyle>(
            valueListenable: AppearancePrefs.messageListStyle,
            builder: (context, style, _) => ValueListenableBuilder<bool>(
              valueListenable: AppearancePrefs.tintCards,
              builder: (context, tint, _) => SwitchListTile(
                title: const Text('Color cards with member colors'),
                subtitle: const Text(
                  'Cards of members a space gave a color (Space settings › '
                  'Member colors) are tinted with it.',
                ),
                value: tint,
                onChanged: style == MessageListStyle.cards
                    ? AppearancePrefs.setTintCards
                    : null,
              ),
            ),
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
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;

  const _Heading(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Text(
        text,
        style: TextStyle(
          color: DampColors.of(context).accent,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
