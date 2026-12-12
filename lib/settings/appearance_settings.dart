import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

import '../home/layout_prefs.dart';
import '../rooms/room_background.dart';
import '../shortcuts/key_labels.dart';
import '../theme/dampchat_theme.dart';
import '../theme/theme_colors_page.dart';
import '../theme/theme_prefs.dart';
import 'appearance_preview.dart';
import 'setting_anchor.dart';
import '../widgets/motion.dart';

/// Sizes and gaps of a room list row for a spacing setting.
///
/// The spacing is a single number from [min] (tightest) to [max] (roomiest).
/// The two old presets are points on it: [compact] gives the original tight
/// rows and [comfortable] (the default) the roomier ones; values outside
/// them carry on in the same direction.
class RoomListSpacing {
  static const min = 0.0;
  static const max = 1.0;
  static const compact = 1 / 3;
  static const comfortable = 2 / 3;

  /// Slider steps, so [compact] and [comfortable] are exact stops.
  static const divisions = 12;

  /// 0 at [compact], 1 at [comfortable].
  final double t;

  RoomListSpacing(double spacing)
    : t = (spacing.clamp(min, max) - compact) / (comfortable - compact);

  double _at(double atCompact, double atComfortable) =>
      atCompact + (atComfortable - atCompact) * t;

  /// Gap around each row (outside its hover highlight).
  EdgeInsets get outer => EdgeInsets.symmetric(
    horizontal: _at(6, 8).clamp(4, 12),
    vertical: _at(1, 2).clamp(0, 6),
  );

  /// Padding inside a room row's highlight.
  EdgeInsets get inner => EdgeInsets.symmetric(
    horizontal: _at(10, 12).clamp(8, 16),
    vertical: _at(8, 12).clamp(3, 22),
  );

  /// Padding inside a thread row's highlight.
  EdgeInsets get threadInner => EdgeInsets.symmetric(
    horizontal: _at(10, 12).clamp(8, 16),
    vertical: _at(8, 10).clamp(3, 18),
  );

  double get avatar => _at(48, 52).clamp(40, 58).roundToDouble();
  double get avatarGap => _at(12, 16).clamp(8, 22);
  double get nameSize => _at(15.5, 16).clamp(15, 17);
  double get previewSize => _at(13.5, 14).clamp(13, 15);
  double get lineGap => _at(3, 6).clamp(1, 10);
  double get emoteHeight => _at(18, 20).clamp(16, 22);

  /// Thread rows.
  double get threadTitleSize => _at(14.5, 15).clamp(14, 16);
  double get threadLineGap => _at(2, 3).clamp(1, 5);
  double get threadIcon => _at(20, 22).clamp(18, 24);

  /// Thread rows show the latest reply only when there's room for it.
  bool get threadShowsLatest => t >= 0.5;

  /// A short name for [spacing], for the slider label.
  static String label(double spacing) {
    if ((spacing - compact).abs() < 0.01) return 'Compact';
    if ((spacing - comfortable).abs() < 0.01) return 'Comfortable';
    return '${(spacing * 100).round()}%';
  }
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
  static final _store = SharedPreferencesAsync();

  /// The old Comfortable/Compact choice, read once to seed [roomListSpacing].
  static const _oldDensityKey = 'appearance.room_list_density';
  static const _spacingKey = 'appearance.room_list_spacing';
  static ValueNotifier<double>? _spacing;

  /// How roomy room list rows are, from [RoomListSpacing.min] to
  /// [RoomListSpacing.max]. Starts at Comfortable and switches to the saved
  /// value once it's read.
  static ValueListenable<double> get roomListSpacing {
    var n = _spacing;
    if (n == null) {
      final created = n = _spacing = ValueNotifier(RoomListSpacing.comfortable);
      () async {
        try {
          final saved = await _store.getDouble(_spacingKey);
          if (saved != null) {
            created.value = saved.clamp(
              RoomListSpacing.min,
              RoomListSpacing.max,
            );
          } else if (await _store.getString(_oldDensityKey) == 'compact') {
            created.value = RoomListSpacing.compact;
          }
        } catch (_) {
          // Keep the default.
        }
      }();
    }
    return n;
  }

  /// Shows [value] right away; saves it only when [save] is set (at the end
  /// of a slider drag).
  static Future<void> setRoomListSpacing(
    double value, {
    bool save = true,
  }) async {
    roomListSpacing;
    _spacing!.value = value.clamp(RoomListSpacing.min, RoomListSpacing.max);
    if (save) await _store.setDouble(_spacingKey, _spacing!.value);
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

  static const _roomEventsKey = 'appearance.show_room_events';
  static ValueNotifier<bool>? _roomEvents;

  /// Whether room timelines also show what happened in the room besides
  /// messages: joins and leaves, name/topic/picture changes, role changes,
  /// pins and so on, as small centered lines. Off by default.
  static ValueListenable<bool> get showRoomEvents {
    var n = _roomEvents;
    if (n == null) {
      final created = n = _roomEvents = ValueNotifier(false);
      () async {
        try {
          created.value = await _store.getBool(_roomEventsKey) ?? false;
        } catch (_) {
          // Keep the default.
        }
      }();
    }
    return n;
  }

  static Future<void> setShowRoomEvents(bool value) async {
    showRoomEvents;
    _roomEvents!.value = value;
    await _store.setBool(_roomEventsKey, value);
  }

  static const _cardWidthKey = 'appearance.card_width';

  /// Cards style: the narrowest and widest a card may be, as a fraction of
  /// the message list's width, and the default.
  static const minCardWidth = 0.5;
  static const maxCardWidth = 1.0;
  static const defaultCardWidth = 0.8;
  static ValueNotifier<double>? _cardWidth;

  /// Cards style: how much of the message list's width each card takes,
  /// from [minCardWidth] to [maxCardWidth]. 80% by default.
  static ValueListenable<double> get cardWidth {
    var n = _cardWidth;
    if (n == null) {
      final created = n = _cardWidth = ValueNotifier(defaultCardWidth);
      () async {
        try {
          final saved = await _store.getDouble(_cardWidthKey);
          if (saved != null) {
            created.value = saved.clamp(minCardWidth, maxCardWidth);
          }
        } catch (_) {
          // Keep the default.
        }
      }();
    }
    return n;
  }

  /// Shows [value] right away; saves it only when [save] is set (at the end
  /// of a slider drag).
  static Future<void> setCardWidth(double value, {bool save = true}) async {
    cardWidth;
    _cardWidth!.value = value.clamp(minCardWidth, maxCardWidth);
    if (save) await _store.setDouble(_cardWidthKey, _cardWidth!.value);
  }

  static const _spaceThreadsKey = 'appearance.space_threads';
  static ValueNotifier<bool>? _spaceThreads;

  /// Whether a space's room list also shows its rooms' threads
  /// (Settings › Appearance); on by default.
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

  static const _allChatsKey = 'appearance.all_chats';
  static ValueNotifier<bool>? _allChats;

  /// Whether the room list shows every room and chat the user is in, from
  /// every space and DMs, in one list with filters in its header, instead
  /// of one space at a time. Off by default.
  static ValueListenable<bool> get allChats {
    var n = _allChats;
    if (n == null) {
      final created = n = _allChats = ValueNotifier(false);
      () async {
        try {
          created.value = await _store.getBool(_allChatsKey) ?? false;
        } catch (_) {
          // Keep the default.
        }
      }();
    }
    return n;
  }

  static Future<void> setAllChats(bool value) async {
    allChats;
    _allChats!.value = value;
    await _store.setBool(_allChatsKey, value);
  }

  static const _spaceTagsKey = 'appearance.space_tags';
  static ValueNotifier<bool>? _spaceTags;

  /// "All chats" list: whether rows of rooms in a space show which space
  /// they're in. On by default.
  static ValueListenable<bool> get showSpaceTags {
    var n = _spaceTags;
    if (n == null) {
      final created = n = _spaceTags = ValueNotifier(true);
      () async {
        try {
          created.value = await _store.getBool(_spaceTagsKey) ?? true;
        } catch (_) {
          // Keep the default.
        }
      }();
    }
    return n;
  }

  static Future<void> setShowSpaceTags(bool value) async {
    showSpaceTags;
    _spaceTags!.value = value;
    await _store.setBool(_spaceTagsKey, value);
  }
}

/// Settings › Appearance: how the app looks on this device.
class AppearanceSettings extends StatelessWidget {
  final Client? client;

  const AppearanceSettings({this.client, super.key});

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
          ThemeSettingsSection(client: client),
          const SizedBox(height: 8),
          _Heading('Room list'),
          SettingAnchor(
            id: 'appearance.room-list-density',
            child: _RoomListSpacingSlider(client: client),
          ),
          SettingAnchor(
            id: 'appearance.space-threads',
            child: ValueListenableBuilder<bool>(
              valueListenable: AppearancePrefs.showSpaceThreads,
              builder: (context, on, _) => SwitchListTile(
                value: on,
                onChanged: AppearancePrefs.setShowSpaceThreads,
                title: const Text('Show threads in the room list'),
                subtitle: const Text(
                  'In a space, its rooms’ threads are listed alongside the '
                  'rooms, newest reply first.',
                ),
              ),
            ),
          ),
          SettingAnchor(
            id: 'appearance.all-chats',
            child: ValueListenableBuilder<bool>(
              valueListenable: AppearancePrefs.allChats,
              builder: (context, on, _) => SwitchListTile(
                value: on,
                onChanged: AppearancePrefs.setAllChats,
                title: const Text('Show all chats in one list'),
                subtitle: const Text(
                  'Every room and direct message from every space in one '
                  'list, with filters at the top for unread, favourites, '
                  'direct messages or a single space.',
                ),
              ),
            ),
          ),
          SettingAnchor(
            id: 'appearance.space-tags',
            child: ListenableBuilder(
              listenable: Listenable.merge([
                AppearancePrefs.allChats,
                AppearancePrefs.showSpaceTags,
              ]),
              builder: (context, _) => SwitchListTile(
                value: AppearancePrefs.showSpaceTags.value,
                // Only the all-chats list mixes rooms from different spaces.
                onChanged: AppearancePrefs.allChats.value
                    ? AppearancePrefs.setShowSpaceTags
                    : null,
                title: const Text('Show which space each room is in'),
                subtitle: const Text(
                  'In the all-chats list, the space’s picture peeks out '
                  'behind the picture of each room that belongs to one.',
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          _Heading('Messages'),
          SettingAnchor(
            id: 'appearance.message-style',
            child: ValueListenableBuilder<MessageListStyle>(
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
          ),
          SettingAnchor(
            id: 'appearance.tint-cards',
            child: ValueListenableBuilder<MessageListStyle>(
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
          ),
          SettingAnchor(
            id: 'appearance.card-width',
            child: ValueListenableBuilder<MessageListStyle>(
              valueListenable: AppearancePrefs.messageListStyle,
              builder: (context, style, _) =>
                  _CardWidthSlider(enabled: style == MessageListStyle.cards),
            ),
          ),
          const MessageStylePreview(),
          SettingAnchor(
            id: 'appearance.room-events',
            child: ValueListenableBuilder<bool>(
              valueListenable: AppearancePrefs.showRoomEvents,
              builder: (context, on, _) => SwitchListTile(
                title: const Text('Show room events'),
                subtitle: const Text(
                  'Joins and leaves, name, topic and picture changes, role '
                  'changes, pins and other things that happen in a room show '
                  'as small lines between messages.',
                ),
                value: on,
                onChanged: AppearancePrefs.setShowRoomEvents,
              ),
            ),
          ),
          if (LayoutPrefs.showSetting) ...[
            const SizedBox(height: 8),
            _Heading('Layout'),
            const SettingAnchor(
              id: 'appearance.panels-width',
              child: _PanelsWidthSlider(),
            ),
          ],
          const SizedBox(height: 8),
          _Heading('Motion'),
          SettingAnchor(
            id: 'appearance.reduce-motion',
            child: ValueListenableBuilder<bool>(
              valueListenable: MotionPrefs.reduceMotion,
              builder: (context, on, _) => SwitchListTile(
                value: on,
                onChanged: MotionPrefs.setReduceMotion,
                title: const Text('Reduce motion'),
                subtitle: const Text(
                  'Rooms, pictures, panels and new messages appear '
                  'straight away instead of sliding or fading in. Also on '
                  'when your device’s own reduce motion setting is.',
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              'Saved on this device only, except chat backgrounds, which '
              'follow your account.',
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

/// Room list spacing: a slider from tight to roomy, with Compact and
/// Comfortable (the old two choices) as stops, and the user's own rooms
/// below it drawn at that spacing.
class _RoomListSpacingSlider extends StatelessWidget {
  final Client? client;

  const _RoomListSpacingSlider({this.client});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ValueListenableBuilder<double>(
      valueListenable: AppearancePrefs.roomListSpacing,
      builder: (context, spacing, _) {
        final label = RoomListSpacing.label(spacing);
        void pick(double v) => AppearancePrefs.setRoomListSpacing(v);
        Widget preset(String text, double value) {
          final on = (spacing - value).abs() < 0.01;
          return TextButton(
            onPressed: on ? null : () => pick(value),
            child: Text(
              text,
              style: TextStyle(color: on ? c.accent : c.muted, fontSize: 13),
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  const Expanded(child: Text('Room list spacing')),
                  Text(label, style: TextStyle(color: c.muted)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Slider(
                value: spacing,
                min: RoomListSpacing.min,
                max: RoomListSpacing.max,
                divisions: RoomListSpacing.divisions,
                label: label,
                onChanged: (v) =>
                    AppearancePrefs.setRoomListSpacing(v, save: false),
                onChangeEnd: AppearancePrefs.setRoomListSpacing,
              ),
            ),
            // Under the slider: its ends, and the two presets right under
            // their stops (the track is inset 24px inside the slider).
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final w = constraints.maxWidth;
                  const slot = 110.0;
                  Widget at(double value, Widget child) => Positioned(
                    left:
                        (value - RoomListSpacing.min) /
                            (RoomListSpacing.max - RoomListSpacing.min) *
                            w -
                        slot / 2,
                    width: slot,
                    top: 0,
                    bottom: 0,
                    child: Center(child: child),
                  );
                  final ends = TextStyle(color: c.muted, fontSize: 12);
                  return SizedBox(
                    height: 36,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text('Tighter', style: ends),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text('Roomier', style: ends),
                        ),
                        at(
                          RoomListSpacing.compact,
                          preset('Compact', RoomListSpacing.compact),
                        ),
                        at(
                          RoomListSpacing.comfortable,
                          preset('Comfortable', RoomListSpacing.comfortable),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (client case final client?)
              RoomListSpacingPreview(client: client),
          ],
        );
      },
    );
  }
}

/// Cards style: how much of the message list's width a card takes. The
/// messages behind Settings follow the slider as it moves.
/// How wide the window must be for side panels to open beside the chat,
/// with this window's own width shown live so it's easy to pick a value
/// just below it.
class _PanelsWidthSlider extends StatelessWidget {
  const _PanelsWidthSlider();

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final window = MediaQuery.sizeOf(context).width;
    return ValueListenableBuilder<double>(
      valueListenable: LayoutPrefs.panelsMinWidth,
      builder: (context, min, _) {
        final label = '${min.round()} px';
        final beside = window >= min;
        final fitsWindow =
            window >= LayoutPrefs.minPanelsWidth &&
            window <= LayoutPrefs.maxPanelsWidth;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('Show side panels beside the chat from'),
                  ),
                  Text(label, style: TextStyle(color: c.muted)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Slider(
                value: min,
                min: LayoutPrefs.minPanelsWidth,
                max: LayoutPrefs.maxPanelsWidth,
                divisions:
                    ((LayoutPrefs.maxPanelsWidth - LayoutPrefs.minPanelsWidth) /
                            LayoutPrefs.step)
                        .round(),
                label: label,
                onChanged: (v) => LayoutPrefs.setPanelsMinWidth(v, save: false),
                onChangeEnd: LayoutPrefs.setPanelsMinWidth,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
              child: Row(
                children: [
                  Icon(
                    beside ? Icons.view_sidebar_outlined : Icons.fullscreen,
                    size: 18,
                    color: beside ? c.accent : c.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'This window is ${window.round()} px wide, so panels '
                      '${beside ? 'open beside the chat' : 'open full window'}.',
                      key: const ValueKey('panels-width-window'),
                    ),
                  ),
                  if (fitsWindow && !beside)
                    TextButton(
                      onPressed: () => LayoutPrefs.setPanelsMinWidth(
                        (window / LayoutPrefs.step).floorToDouble() *
                            LayoutPrefs.step,
                      ),
                      child: const Text('Use this width'),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(
                'Members, search, the inbox, threads, media, pins, room '
                'settings and a docked call open as panels right of the chat '
                'in windows at least this wide, and full window in narrower '
                'ones. When a panel leaves the chat too little room, the '
                'room list shrinks to pictures until it closes. Default '
                '${LayoutPrefs.defaultPanelsWidth.round()} px.',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CardWidthSlider extends StatelessWidget {
  final bool enabled;

  const _CardWidthSlider({required this.enabled});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ValueListenableBuilder<double>(
      valueListenable: AppearancePrefs.cardWidth,
      builder: (context, width, _) {
        final percent = '${(width * 100).round()}%';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Card width',
                      style: TextStyle(color: enabled ? null : c.muted),
                    ),
                  ),
                  Text(percent, style: TextStyle(color: c.muted)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Slider(
                value: width,
                min: AppearancePrefs.minCardWidth,
                max: AppearancePrefs.maxCardWidth,
                divisions:
                    ((AppearancePrefs.maxCardWidth -
                                AppearancePrefs.minCardWidth) *
                            20)
                        .round(),
                label: percent,
                onChanged: enabled
                    ? (v) => AppearancePrefs.setCardWidth(v, save: false)
                    : null,
                onChangeEnd: enabled ? AppearancePrefs.setCardWidth : null,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'How much of the chat’s width each message card takes '
                '(Cards style). The hover toolbar sits beside a card when '
                'there’s room, otherwise just above it.',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            ),
          ],
        );
      },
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

/// Fonts commonly installed on each platform, offered in the font menu.
/// Any other installed font can be typed in.
List<String> _suggestedFonts() => switch (defaultTargetPlatform) {
  TargetPlatform.windows => [
    'Segoe UI',
    'Arial',
    'Calibri',
    'Cambria',
    'Georgia',
    'Verdana',
    'Tahoma',
    'Trebuchet MS',
    'Consolas',
    'Comic Sans MS',
  ],
  TargetPlatform.android => [
    'sans-serif',
    'sans-serif-condensed',
    'serif',
    'monospace',
    'casual',
  ],
  TargetPlatform.iOS || TargetPlatform.macOS => [
    'Helvetica Neue',
    'Avenir Next',
    'Georgia',
    'Menlo',
    'Times New Roman',
  ],
  _ => ['DejaVu Sans', 'Noto Sans', 'Noto Serif', 'Ubuntu', 'DejaVu Sans Mono'],
};

/// The Theme part of Settings › Appearance: mode, colours, text size, font,
/// corners, avatars, the default chat background, and sharing a theme.
class ThemeSettingsSection extends StatelessWidget {
  final Client? client;

  const ThemeSettingsSection({this.client, super.key});

  void _snack(BuildContext context, String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _import(BuildContext context) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (!context.mounted) return;
    if (text == null || text.trim().isEmpty) {
      _snack(context, 'Copy a theme first, then paste it here.');
      return;
    }
    try {
      await ThemePrefs.import(text);
      if (context.mounted) _snack(context, 'Theme applied.');
    } on FormatException catch (e) {
      if (context.mounted) _snack(context, e.message);
    }
  }

  Future<void> _reset(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset the theme?'),
        content: const Text(
          'Colors, mode, text size, font, corners and avatar shape go back '
          'to dampchat’s defaults. Chat backgrounds stay as they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (ok == true) await ThemePrefs.reset();
  }

  Future<void> _customFont(BuildContext context, String? current) async {
    final controller = TextEditingController(text: current ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Font'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Name of a font installed on this device',
          ),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Use font'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null) return;
    final trimmed = name.trim();
    await ThemePrefs.update(
      (t) => t.copyWith(fontFamily: () => trimmed.isEmpty ? null : trimmed),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ValueListenableBuilder<ThemeConfig>(
      valueListenable: ThemePrefs.config,
      builder: (context, config, _) {
        final brightness = Theme.of(context).brightness;
        final fonts = _suggestedFonts();
        final family = config.fontFamily;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Heading('Theme'),
            SettingAnchor(
              id: 'appearance.theme-mode',
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text('System'),
                      icon: Icon(Icons.brightness_auto_outlined),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      label: Text('Light'),
                      icon: Icon(Icons.light_mode_outlined),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      label: Text('Dark'),
                      icon: Icon(Icons.dark_mode_outlined),
                    ),
                  ],
                  selected: {config.mode},
                  onSelectionChanged: (s) =>
                      ThemePrefs.update((t) => t.copyWith(mode: s.first)),
                ),
              ),
            ),
            SettingAnchor(
              id: 'appearance.theme-colors',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final b in [Brightness.dark, Brightness.light])
                    ListTile(
                      leading: _PaletteDots(config.colorsFor(b)),
                      title: Text(
                        b == Brightness.dark
                            ? 'Dark theme colors'
                            : 'Light theme colors',
                      ),
                      subtitle: Text(
                        '${config.presetName(b) ?? 'Custom'}'
                        '${b == brightness ? ' · in use' : ''}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ThemeColorsPage(initial: b),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            _Heading('Text'),
            SettingAnchor(
              id: 'appearance.text-size',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                    child: Row(
                      children: [
                        const Expanded(child: Text('Text size')),
                        Text(
                          '${config.fontSize.round()} pt',
                          style: TextStyle(color: c.muted),
                        ),
                        if (config.fontSize != ThemeConfig.defaultFontSize)
                          IconButton(
                            tooltip: 'Back to 14 pt',
                            icon: const Icon(Icons.restart_alt, size: 20),
                            onPressed: () => ThemePrefs.update(
                              (t) => t.copyWith(
                                fontSize: ThemeConfig.defaultFontSize,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  _FontSizeSlider(value: config.fontSize),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      'Anywhere in the app, $primaryKeyLabel+scroll, '
                      '$primaryKeyLabel+plus and $primaryKeyLabel+minus, or a '
                      'two-finger pinch change this too ($primaryKeyLabel+0 '
                      'goes back to 14 pt).',
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
            SettingAnchor(
              id: 'appearance.font',
              child: ListTile(
                title: const Text('Font'),
                subtitle: Text(family ?? 'System default'),
                trailing: PopupMenuButton<String>(
                  tooltip: 'Choose a font',
                  icon: const Icon(Icons.arrow_drop_down),
                  onSelected: (v) {
                    if (v == '\u0000custom') {
                      _customFont(context, family);
                    } else {
                      ThemePrefs.update(
                        (t) =>
                            t.copyWith(fontFamily: () => v.isEmpty ? null : v),
                      );
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: '',
                      child: Text('System default'),
                    ),
                    for (final f in fonts)
                      PopupMenuItem(
                        value: f,
                        child: Text(f, style: TextStyle(fontFamily: f)),
                      ),
                    const PopupMenuItem(
                      value: '\u0000custom',
                      child: Text('Other font…'),
                    ),
                  ],
                ),
                onTap: () => _customFont(context, family),
              ),
            ),
            const SizedBox(height: 8),
            _Heading('Shape'),
            SettingAnchor(
              id: 'appearance.corners',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                    child: Row(
                      children: [
                        const Expanded(child: Text('Corner roundness')),
                        Text(
                          config.style.radius == 0
                              ? 'Square'
                              : config.style.radius.round().toString(),
                          style: TextStyle(color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Slider(
                      value: config.style.radius,
                      max: ThemeConfig.maxRadius,
                      divisions: ThemeConfig.maxRadius.round(),
                      label: config.style.radius.round().toString(),
                      onChanged: (v) => ThemePrefs.update(
                        (t) => t.copyWith(style: t.style.copyWith(radius: v)),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      'Message cards, the composer, buttons, dialogs and menus.',
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
            SettingAnchor(
              id: 'appearance.avatars',
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Row(
                  children: [
                    const Expanded(child: Text('Avatars')),
                    SegmentedButton<AvatarShape>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: AvatarShape.circle,
                          label: Text('Circle'),
                        ),
                        ButtonSegment(
                          value: AvatarShape.rounded,
                          label: Text('Rounded'),
                        ),
                        ButtonSegment(
                          value: AvatarShape.square,
                          label: Text('Square'),
                        ),
                      ],
                      selected: {config.style.avatarShape},
                      onSelectionChanged: (s) => ThemePrefs.update(
                        (t) => t.copyWith(
                          style: t.style.copyWith(avatarShape: s.first),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Corners and avatar shape, as they'd look in a room.
            const MessageStylePreview(),
            if (client != null) ...[
              const SizedBox(height: 8),
              _Heading('Chat background'),
              SettingAnchor(
                id: 'appearance.chat-background',
                child: ListTile(
                  leading: const Icon(Icons.wallpaper_outlined),
                  title: const Text('Default background for all rooms'),
                  subtitle: const Text(
                    'A color or image behind messages. A room can have its '
                    'own in Room settings › Background.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ChatBackgroundPage(client: client!),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            _Heading('Share or reset'),
            SettingAnchor(
              id: 'appearance.share-theme',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copy theme'),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: ThemePrefs.export()),
                        );
                        if (context.mounted) {
                          _snack(
                            context,
                            'Theme copied. Paste it on another device or send '
                            'it to a friend.',
                          );
                        }
                      },
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.content_paste, size: 18),
                      label: const Text('Paste theme'),
                      onPressed: () => _import(context),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.restart_alt, size: 18),
                      label: const Text('Reset theme'),
                      onPressed: () => _reset(context),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Text size slider, 8 to 32 pt. The new size applies when the drag ends,
/// since every text in the app lays out again at a new size.
class _FontSizeSlider extends StatefulWidget {
  final double value;

  const _FontSizeSlider({required this.value});

  @override
  State<_FontSizeSlider> createState() => _FontSizeSliderState();
}

class _FontSizeSliderState extends State<_FontSizeSlider> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final v = _dragging ?? widget.value;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Slider(
        value: v,
        min: ThemeConfig.minFontSize,
        max: ThemeConfig.maxFontSize,
        divisions: (ThemeConfig.maxFontSize - ThemeConfig.minFontSize).round(),
        label: '${v.round()} pt',
        onChanged: (n) => setState(() => _dragging = n),
        onChangeEnd: (n) {
          setState(() => _dragging = null);
          ThemePrefs.update((t) => t.copyWith(fontSize: n));
        },
      ),
    );
  }
}

/// A few of a palette's colours side by side.
class _PaletteDots extends StatelessWidget {
  final DampColors colors;

  const _PaletteDots(this.colors);

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 44,
    height: 32,
    child: Stack(
      children: [
        for (final (i, col) in [
          colors.sidebar,
          colors.chat,
          colors.accent,
        ].indexed)
          Positioned(
            left: i * 11.0,
            top: 4,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: col,
                shape: BoxShape.circle,
                border: Border.all(color: DampColors.of(context).muted),
              ),
            ),
          ),
      ],
    ),
  );
}
