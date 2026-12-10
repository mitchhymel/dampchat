import 'dart:ui' show Offset;

import 'package:matrix/matrix.dart';

import 'quick_reaction.dart';

/// Account data holding what tapping and swiping a message does, so it
/// follows the user to their other devices.
///
/// Content: one object per gesture, e.g.
/// `{"double_tap": {"action": "react", "key": "👍", "shortcode": null},
///   "triple_tap": {"action": "off"}, "swipe_right": {"action": "reply"},
///   "swipe_left": {"action": "off"}}`.
///
/// Before this existed the double tap was saved in [quickReactionType];
/// that is still read when this has no double tap, and kept in step when
/// the double tap is saved, so older versions agree.
const messageGesturesType = 'com.dampchat.message_gestures';

/// The ways of touching a message that can be given an action.
enum MessageGesture {
  doubleTap(
    'double_tap',
    'Double tap',
    'Double-tap (or double-click) a message',
  ),
  tripleTap('triple_tap', 'Triple tap', 'Tap (or click) a message three times'),
  swipeRight(
    'swipe_right',
    'Swipe right',
    'Swipe a message to the right (touch screens)',
  ),
  swipeLeft(
    'swipe_left',
    'Swipe left',
    'Swipe a message to the left (touch screens)',
  );

  /// The key in [messageGesturesType].
  final String id;
  final String label;
  final String hint;

  const MessageGesture(this.id, this.label, this.hint);

  bool get isSwipe => this == swipeRight || this == swipeLeft;
}

/// What a gesture does.
enum GestureActionKind {
  off('off', 'Nothing'),
  react('react', 'React'),
  reply('reply', 'Reply'),
  thread('thread', 'Reply in thread'),
  edit('edit', 'Edit (own messages)'),
  menu('menu', 'Open message menu'),
  save('save', 'Save for later');

  final String id;
  final String label;

  const GestureActionKind(this.id, this.label);

  static GestureActionKind parse(String? id) => GestureActionKind.values
      .firstWhere((k) => k.id == id, orElse: () => GestureActionKind.off);
}

class GestureAction {
  final GestureActionKind kind;

  /// For [GestureActionKind.react]: a Unicode emoji, or the mxc:// URI of a
  /// custom emoji.
  final String key;

  /// The custom emoji's shortcode (without colons).
  final String? shortcode;

  const GestureAction(
    this.kind, {
    this.key = defaultQuickReaction,
    this.shortcode,
  });

  static const off = GestureAction(GestureActionKind.off);

  bool get isOff => kind == GestureActionKind.off;
  bool get isCustom => key.startsWith('mxc://');

  /// How to name the reaction in text: the emoji, or `:shortcode:`.
  String get emojiLabel => isCustom ? ':${shortcode ?? 'custom'}:' : key;

  /// E.g. "React with 👍", "Reply", "Nothing".
  String get summary =>
      kind == GestureActionKind.react ? 'React with $emojiLabel' : kind.label;

  GestureAction copyWith({
    GestureActionKind? kind,
    String? key,
    String? shortcode,
  }) => GestureAction(
    kind ?? this.kind,
    key: key ?? this.key,
    shortcode: key != null ? shortcode : (shortcode ?? this.shortcode),
  );

  Map<String, Object?> toJson() => {
    'action': kind.id,
    // The emoji is kept even when another action is picked, so switching
    // back to React brings it back.
    'key': key,
    'shortcode': ?shortcode,
  };

  static GestureAction? fromJson(Object? json) {
    if (json is! Map) return null;
    final action = json['action'];
    if (action is! String) return null;
    final key = json['key'];
    final shortcode = json['shortcode'];
    return GestureAction(
      GestureActionKind.parse(action),
      key: key is String && key.isNotEmpty ? key : defaultQuickReaction,
      shortcode: shortcode is String ? shortcode : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GestureAction &&
      other.kind == kind &&
      other.key == key &&
      other.shortcode == shortcode;

  @override
  int get hashCode => Object.hash(kind, key, shortcode);
}

/// The user's choice for every [MessageGesture].
class MessageGestures {
  final Map<MessageGesture, GestureAction> actions;

  const MessageGestures(this.actions);

  /// Before the user changes anything: double tap reacts with 👍 (as it
  /// always has), swipe right replies (as in most chat apps), and the rest
  /// do nothing.
  static const defaults = MessageGestures({
    MessageGesture.doubleTap: GestureAction(GestureActionKind.react),
    MessageGesture.tripleTap: GestureAction.off,
    MessageGesture.swipeRight: GestureAction(GestureActionKind.reply),
    MessageGesture.swipeLeft: GestureAction.off,
  });

  GestureAction operator [](MessageGesture g) =>
      actions[g] ?? defaults.actions[g] ?? GestureAction.off;

  MessageGestures withAction(MessageGesture g, GestureAction a) =>
      MessageGestures({...actions, g: a});

  /// The reaction shown first in the message menu: the double tap's, or
  /// the first gesture's that reacts.
  GestureAction get favouriteReaction {
    for (final g in MessageGesture.values) {
      final a = this[g];
      if (a.kind == GestureActionKind.react) return a;
    }
    return this[MessageGesture.doubleTap];
  }

  static MessageGestures of(Client client) =>
      fromAccountData(client.accountData);

  static MessageGestures fromAccountData(Map<String, BasicEvent> accountData) {
    final content = accountData[messageGesturesType]?.content ?? const {};
    final actions = <MessageGesture, GestureAction>{};
    for (final g in MessageGesture.values) {
      final a = GestureAction.fromJson(content[g.id]);
      if (a != null) actions[g] = a;
    }
    if (!actions.containsKey(MessageGesture.doubleTap)) {
      // Carry over the older double-tap reaction setting.
      final legacy = accountData[quickReactionType]?.content;
      if (legacy != null) {
        final key = legacy.tryGet<String>('key');
        actions[MessageGesture.doubleTap] = GestureAction(
          (legacy.tryGet<bool>('enabled') ?? true)
              ? GestureActionKind.react
              : GestureActionKind.off,
          key: key == null || key.isEmpty ? defaultQuickReaction : key,
          shortcode: legacy.tryGet<String>('shortcode'),
        );
      }
    }
    return MessageGestures(actions);
  }

  Map<String, Object?> toJson() => {
    for (final g in MessageGesture.values) g.id: this[g].toJson(),
  };

  Future<void> save(Client client) async {
    await client.setAccountData(client.userID!, messageGesturesType, toJson());
    // Older dampchat versions read the double tap from here.
    final d = this[MessageGesture.doubleTap];
    await QuickReaction(
      key: d.key,
      shortcode: d.shortcode,
      enabled: d.kind == GestureActionKind.react,
    ).save(client);
  }
}

/// Counts taps from raw pointer-up events: a tap is a short press that
/// barely moves, and taps close together in time and place form a run.
/// Returns how many taps the run has reached, so 2 is a double tap and 3 a
/// triple tap.
class TapCounter {
  static const slop = 18.0;
  static const timeout = Duration(milliseconds: 350);
  static const maxPress = Duration(milliseconds: 300);

  (Offset, Duration)? _down;
  (Offset, Duration)? _last;
  int _count = 0;

  void down(Offset position, Duration time) => _down = (position, time);

  /// Called on pointer up. Returns the tap count of the run, or 0 if this
  /// wasn't a tap (a drag or long press), which also ends the run.
  int up(Offset position, Duration time) {
    final down = _down;
    _down = null;
    if (down == null) return 0;
    final isTap =
        (position - down.$1).distance < slop && time - down.$2 < maxPress;
    if (!isTap) {
      reset();
      return 0;
    }
    final last = _last;
    if (last != null &&
        (position - last.$1).distance < slop * 2 &&
        time - last.$2 < timeout) {
      _count++;
    } else {
      _count = 1;
    }
    _last = (position, time);
    return _count;
  }

  void cancelPress() => _down = null;

  void reset() {
    _last = null;
    _count = 0;
  }
}
