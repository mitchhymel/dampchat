import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../formatting/markdown_editing.dart';
import 'key_labels.dart';

/// One key with its modifiers. [primary] is Ctrl on Windows, Linux and
/// Android and ⌘ on Apple platforms, so a binding works on both.
@immutable
class KeyCombo {
  final LogicalKeyboardKey key;
  final bool primary;
  final bool shift;
  final bool alt;

  const KeyCombo(
    this.key, {
    this.primary = false,
    this.shift = false,
    this.alt = false,
  });

  /// Keys that count as the same key, so the number pad and other
  /// keyboard layouts work too (Ctrl and "+" on a German keyboard).
  static final _same = [
    for (final group in [
      [
        LogicalKeyboardKey.equal,
        LogicalKeyboardKey.add,
        LogicalKeyboardKey.numpadAdd,
      ],
      [LogicalKeyboardKey.minus, LogicalKeyboardKey.numpadSubtract],
      [LogicalKeyboardKey.digit0, LogicalKeyboardKey.numpad0],
      [LogicalKeyboardKey.enter, LogicalKeyboardKey.numpadEnter],
    ])
      [for (final k in group) k.keyId],
  ];

  static int _canonical(LogicalKeyboardKey k) {
    for (final group in _same) {
      if (group.contains(k.keyId)) return group.first;
    }
    return k.keyId;
  }

  static final _modifierKeys = {
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.altGraph,
    LogicalKeyboardKey.meta,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
    LogicalKeyboardKey.capsLock,
    LogicalKeyboardKey.numLock,
    LogicalKeyboardKey.scrollLock,
    LogicalKeyboardKey.fn,
    LogicalKeyboardKey.fnLock,
  };

  /// Shift, Ctrl and the like: not a shortcut on their own.
  static bool isModifier(LogicalKeyboardKey key) => _modifierKeys.contains(key);

  /// The combo [event] is, with the modifiers held right now.
  static KeyCombo fromEvent(KeyEvent event, HardwareKeyboard keyboard) =>
      KeyCombo(
        event.logicalKey,
        primary: appleKeys ? keyboard.isMetaPressed : keyboard.isControlPressed,
        shift: keyboard.isShiftPressed,
        alt: keyboard.isAltPressed,
      );

  bool accepts(KeyEvent event, HardwareKeyboard keyboard) {
    if (event is KeyUpEvent) return false;
    if (_canonical(event.logicalKey) != _canonical(key)) return false;
    final ctrl = keyboard.isControlPressed;
    final meta = keyboard.isMetaPressed;
    final primaryDown = appleKeys ? meta : ctrl;
    final otherDown = appleKeys ? ctrl : meta;
    return primaryDown == primary &&
        !otherDown &&
        keyboard.isShiftPressed == shift &&
        keyboard.isAltPressed == alt;
  }

  /// Whether pressing this would also trigger [other].
  bool sameAs(KeyCombo other) =>
      _canonical(key) == _canonical(other.key) &&
      primary == other.primary &&
      shift == other.shift &&
      alt == other.alt;

  bool get hasCommandModifier => primary || alt;

  /// A key that types something (a letter, digit, symbol or space).
  bool get types =>
      key == LogicalKeyboardKey.space ||
      (key.keyLabel.runes.length == 1 && key.keyId < 0x100000000);

  /// The keycaps, in order: modifiers then the key.
  List<String> get keycaps => [
    if (primary) primaryKeyLabel,
    if (alt) altKeyLabel,
    if (shift) shiftKeyLabel,
    keyName(key),
  ];

  /// "Ctrl+Shift+F", or "⌘⇧F" on Apple platforms.
  String get label => appleKeys ? keycaps.join() : keycaps.join('+');

  String encode() =>
      '${primary ? 'p' : ''}${shift ? 's' : ''}${alt ? 'a' : ''}:${key.keyId}';

  static KeyCombo? decode(String s) {
    final i = s.indexOf(':');
    if (i < 0) return null;
    final mods = s.substring(0, i);
    final id = int.tryParse(s.substring(i + 1));
    if (id == null) return null;
    return KeyCombo(
      LogicalKeyboardKey.findKeyByKeyId(id) ?? LogicalKeyboardKey(id),
      primary: mods.contains('p'),
      shift: mods.contains('s'),
      alt: mods.contains('a'),
    );
  }

  @override
  bool operator ==(Object other) => other is KeyCombo && sameAs(other);

  @override
  int get hashCode => Object.hash(_canonical(key), primary, shift, alt);

  @override
  String toString() => label;
}

/// The keycap text for [key].
String keyName(LogicalKeyboardKey key) {
  final known = <LogicalKeyboardKey, String>{
    LogicalKeyboardKey.arrowUp: '↑',
    LogicalKeyboardKey.arrowDown: '↓',
    LogicalKeyboardKey.arrowLeft: '←',
    LogicalKeyboardKey.arrowRight: '→',
    LogicalKeyboardKey.escape: 'Esc',
    LogicalKeyboardKey.space: 'Space',
    LogicalKeyboardKey.enter: 'Enter',
    LogicalKeyboardKey.numpadEnter: 'Enter',
    LogicalKeyboardKey.tab: 'Tab',
    LogicalKeyboardKey.backspace: 'Backspace',
    LogicalKeyboardKey.delete: 'Delete',
    LogicalKeyboardKey.pageUp: 'PgUp',
    LogicalKeyboardKey.pageDown: 'PgDn',
    LogicalKeyboardKey.minus: '−',
    LogicalKeyboardKey.numpadSubtract: '−',
    LogicalKeyboardKey.equal: '=',
    LogicalKeyboardKey.add: '+',
    LogicalKeyboardKey.numpadAdd: '+',
  };
  final name = known[key];
  if (name != null) return name;
  final label = key.keyLabel;
  if (label.isEmpty) return key.debugName ?? 'Key ${key.keyId}';
  return label.length == 1 ? label.toUpperCase() : label;
}

/// Where a shortcut works. Two shortcuts clash when they can be pressed in
/// the same place.
enum ShortcutScope {
  /// The main window: room list, chat and composer.
  main,

  /// The composer only (it also sits in the main window).
  composer,

  /// Inside Settings.
  settings,

  /// Every screen.
  everywhere;

  bool overlaps(ShortcutScope other) {
    if (this == everywhere || other == everywhere) return true;
    if (this == settings || other == settings) return this == other;
    return true; // main and composer share the main window.
  }
}

/// The groups the Settings page and the help dialog list shortcuts under.
enum ShortcutGroup {
  navigation('Navigation'),
  reading('Reading'),
  writing('Writing'),
  formatting('Formatting'),
  textSize('Zoom');

  final String title;

  const ShortcutGroup(this.title);
}

KeyCombo _p(LogicalKeyboardKey k, {bool shift = false}) =>
    KeyCombo(k, primary: true, shift: shift);

/// Every shortcut the user can change.
enum ShortcutAction {
  quickSwitcher(
    ShortcutGroup.navigation,
    'Quick switcher',
    'Jump to any room, person or space',
  ),
  previousRoom(ShortcutGroup.navigation, 'Previous room in the list'),
  nextRoom(ShortcutGroup.navigation, 'Next room in the list'),
  previousUnread(ShortcutGroup.navigation, 'Previous unread room'),
  nextUnread(ShortcutGroup.navigation, 'Next unread room'),
  searchRoom(ShortcutGroup.navigation, 'Search this room'),
  searchAll(ShortcutGroup.navigation, 'Search all chats'),
  inbox(ShortcutGroup.navigation, 'Open your inbox', 'Mentions and replies'),
  savedMessages(
    ShortcutGroup.navigation,
    'Open your saved messages',
    'Messages you saved for later',
  ),
  settings(ShortcutGroup.navigation, 'Open settings'),
  settingsSearch(
    ShortcutGroup.navigation,
    'Search settings',
    'While Settings is open',
    ShortcutScope.settings,
  ),
  toggleSidebar(ShortcutGroup.navigation, 'Collapse or expand the room list'),
  help(ShortcutGroup.navigation, 'Show keyboard shortcuts'),
  markRead(
    ShortcutGroup.reading,
    'Mark this room read',
    'And jump to the newest message',
  ),
  markAllRead(
    ShortcutGroup.reading,
    'Mark every room in this space read',
    'Or every room in Home',
  ),
  saveMessage(
    ShortcutGroup.reading,
    'Save a message for later',
    'The one under the mouse pointer; again to unsave it',
  ),
  editLast(
    ShortcutGroup.writing,
    'Edit your last message',
    'When the composer is empty',
    ShortcutScope.composer,
  ),
  uploadFile(
    ShortcutGroup.writing,
    'Upload a file',
    '',
    ShortcutScope.composer,
  ),
  bold(ShortcutGroup.formatting, 'Bold', '', ShortcutScope.composer),
  italic(ShortcutGroup.formatting, 'Italic', '', ShortcutScope.composer),
  underline(ShortcutGroup.formatting, 'Underline', '', ShortcutScope.composer),
  strikethrough(
    ShortcutGroup.formatting,
    'Strikethrough',
    '',
    ShortcutScope.composer,
  ),
  code(ShortcutGroup.formatting, 'Inline code', '', ShortcutScope.composer),
  spoiler(ShortcutGroup.formatting, 'Spoiler', '', ShortcutScope.composer),
  link(
    ShortcutGroup.formatting,
    'Link',
    'With text selected',
    ShortcutScope.composer,
  ),
  zoomIn(
    ShortcutGroup.textSize,
    'Zoom in',
    'Or scroll with Ctrl (⌘ on a Mac) held, or pinch',
    ShortcutScope.everywhere,
  ),
  zoomOut(ShortcutGroup.textSize, 'Zoom out', '', ShortcutScope.everywhere),
  zoomReset(
    ShortcutGroup.textSize,
    'Reset zoom',
    'Text size back to 14 pt',
    ShortcutScope.everywhere,
  );

  final ShortcutGroup group;
  final String label;
  final String hint;
  final ShortcutScope scope;

  const ShortcutAction(
    this.group,
    this.label, [
    this.hint = '',
    this.scope = ShortcutScope.main,
  ]);

  /// The settings search id and anchor for this shortcut.
  String get settingId => 'shortcuts.$name';

  List<KeyCombo> get defaults => switch (this) {
    quickSwitcher => [_p(LogicalKeyboardKey.keyK)],
    previousRoom => [const KeyCombo(LogicalKeyboardKey.arrowUp, alt: true)],
    nextRoom => [const KeyCombo(LogicalKeyboardKey.arrowDown, alt: true)],
    previousUnread => [
      const KeyCombo(LogicalKeyboardKey.arrowUp, alt: true, shift: true),
    ],
    nextUnread => [
      const KeyCombo(LogicalKeyboardKey.arrowDown, alt: true, shift: true),
    ],
    searchRoom => [_p(LogicalKeyboardKey.keyF)],
    searchAll => [_p(LogicalKeyboardKey.keyF, shift: true)],
    inbox => [_p(LogicalKeyboardKey.keyI, shift: true)],
    savedMessages => [_p(LogicalKeyboardKey.keyL, shift: true)],
    settings => [_p(LogicalKeyboardKey.comma)],
    settingsSearch => [_p(LogicalKeyboardKey.keyF)],
    toggleSidebar => [_p(LogicalKeyboardKey.keyD, shift: true)],
    help => [_p(LogicalKeyboardKey.slash)],
    markRead => [const KeyCombo(LogicalKeyboardKey.escape)],
    markAllRead => [const KeyCombo(LogicalKeyboardKey.escape, shift: true)],
    saveMessage => [const KeyCombo(LogicalKeyboardKey.keyS, alt: true)],
    editLast => [const KeyCombo(LogicalKeyboardKey.arrowUp)],
    uploadFile => [_p(LogicalKeyboardKey.keyU, shift: true)],
    bold => [_p(LogicalKeyboardKey.keyB)],
    italic => [_p(LogicalKeyboardKey.keyI)],
    underline => [_p(LogicalKeyboardKey.keyU)],
    strikethrough => [_p(LogicalKeyboardKey.keyX, shift: true)],
    code => [_p(LogicalKeyboardKey.keyE)],
    spoiler => [_p(LogicalKeyboardKey.keyS, shift: true)],
    link => [_p(LogicalKeyboardKey.keyK)],
    // Shift is held for "+" on many layouts.
    zoomIn => [
      _p(LogicalKeyboardKey.equal),
      _p(LogicalKeyboardKey.equal, shift: true),
    ],
    zoomOut => [_p(LogicalKeyboardKey.minus)],
    zoomReset => [_p(LogicalKeyboardKey.digit0)],
  };

  /// Pairs that may share keys because one steps aside for the other:
  /// Ctrl+K makes a link when text is selected, else opens the switcher.
  bool mayShareWith(ShortcutAction other) =>
      {this, other}.containsAll({quickSwitcher, link});

  /// The formatting shortcut for [format], if it has one.
  static ShortcutAction? forFormat(MdFormat format) => switch (format) {
    MdFormat.bold => bold,
    MdFormat.italic => italic,
    MdFormat.underline => underline,
    MdFormat.strike => strikethrough,
    MdFormat.code => code,
    MdFormat.spoiler => spoiler,
    MdFormat.link => link,
    _ => null,
  };
}

/// Keys dampchat keeps for itself: typing, sending, clipboard and undo.
final Map<KeyCombo, String> reservedCombos = {
  const KeyCombo(LogicalKeyboardKey.enter): 'Send',
  const KeyCombo(LogicalKeyboardKey.enter, shift: true): 'New line',
  const KeyCombo(LogicalKeyboardKey.tab): 'Moving between controls',
  const KeyCombo(LogicalKeyboardKey.tab, shift: true):
      'Moving between controls',
  _p(LogicalKeyboardKey.keyA): 'Select all',
  _p(LogicalKeyboardKey.keyC): 'Copy',
  _p(LogicalKeyboardKey.keyV): 'Paste',
  _p(LogicalKeyboardKey.keyX): 'Cut',
  _p(LogicalKeyboardKey.keyZ): 'Undo',
  _p(LogicalKeyboardKey.keyY): 'Redo',
  _p(LogicalKeyboardKey.keyZ, shift: true): 'Redo',
};

/// Why [combo] can't be a shortcut, or null when it can.
String? whyNotAllowed(KeyCombo combo) {
  final reserved = reservedCombos[combo];
  if (reserved != null) {
    return '${combo.label} is kept for $reserved.';
  }
  if (combo.types && !combo.hasCommandModifier) {
    return 'Add $primaryKeyLabel or $altKeyLabel: on its own, '
        '${combo.label} would stop you typing it.';
  }
  return null;
}

/// The user's keyboard shortcuts, kept on this device. Listen to it to
/// redraw when one changes.
class ShortcutBindings extends ChangeNotifier {
  ShortcutBindings._();

  static final instance = ShortcutBindings._();

  static const _storeKey = 'shortcuts.bindings';
  static final _store = SharedPreferencesAsync();

  /// Above zero while Settings records a new shortcut, so the keys pressed
  /// don't also run the shortcuts they're bound to now.
  static int recording = 0;

  final Map<ShortcutAction, List<KeyCombo>> _custom = {};
  Future<void>? _loading;

  Future<void> load() => _loading ??= () async {
    try {
      final raw = await _store.getString(_storeKey);
      if (raw == null) return;
      restore(jsonDecode(raw) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('Could not read keyboard shortcuts: $e');
    }
  }();

  /// Reads the saved map of action name to encoded combos.
  @visibleForTesting
  void restore(Map<String, dynamic> json) {
    _custom.clear();
    for (final a in ShortcutAction.values) {
      final list = json[a.name];
      if (list is! List) continue;
      _custom[a] = [
        for (final s in list.whereType<String>()) ?KeyCombo.decode(s),
      ];
    }
    notifyListeners();
  }

  Map<String, List<String>> toJson() => {
    for (final MapEntry(:key, :value) in _custom.entries)
      key.name: [for (final c in value) c.encode()],
  };

  /// The keys for [action] now.
  List<KeyCombo> of(ShortcutAction action) =>
      _custom[action] ?? action.defaults;

  bool isCustom(ShortcutAction action) => _custom.containsKey(action);

  bool get anyCustom => _custom.isNotEmpty;

  /// Whether [event] is one of [action]'s shortcuts.
  bool matches(
    ShortcutAction action,
    KeyEvent event, [
    HardwareKeyboard? keyboard,
  ]) {
    if (recording > 0) return false;
    final k = keyboard ?? HardwareKeyboard.instance;
    return of(action).any((c) => c.accepts(event, k));
  }

  /// The other shortcut [combo] would clash with if [action] used it.
  ShortcutAction? conflictFor(ShortcutAction action, KeyCombo combo) {
    for (final other in ShortcutAction.values) {
      if (other == action ||
          !other.scope.overlaps(action.scope) ||
          other.mayShareWith(action)) {
        continue;
      }
      if (of(other).any((c) => c.sameAs(combo))) return other;
    }
    return null;
  }

  /// Gives [action] exactly [combos], taking them away from any shortcut
  /// they clash with.
  Future<void> assign(ShortcutAction action, List<KeyCombo> combos) async {
    final unique = <KeyCombo>[];
    for (final c in combos) {
      if (!unique.any((u) => u.sameAs(c))) unique.add(c);
    }
    for (final c in unique) {
      ShortcutAction? other;
      while ((other = conflictFor(action, c)) != null) {
        _set(other!, [
          for (final o in of(other))
            if (!o.sameAs(c)) o,
        ]);
      }
    }
    _set(action, unique);
    await _save();
  }

  Future<void> reset(ShortcutAction action) => assign(action, action.defaults);

  Future<void> resetAll() async {
    _custom.clear();
    notifyListeners();
    await _save();
  }

  void _set(ShortcutAction action, List<KeyCombo> combos) {
    final same =
        combos.length == action.defaults.length &&
        combos.every((c) => action.defaults.any((d) => d.sameAs(c)));
    if (same) {
      _custom.remove(action);
    } else {
      _custom[action] = combos;
    }
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      if (_custom.isEmpty) {
        await _store.remove(_storeKey);
      } else {
        await _store.setString(_storeKey, jsonEncode(toJson()));
      }
    } catch (e) {
      debugPrint('Could not save keyboard shortcuts: $e');
    }
  }
}

/// Matches whatever keys the user gave [action], for [CallbackShortcuts]
/// and [Shortcuts]. Reads the bindings on every key press, so changes
/// apply without rebuilding.
class BoundShortcut extends ShortcutActivator {
  final ShortcutAction action;

  const BoundShortcut(this.action);

  @override
  Iterable<LogicalKeyboardKey>? get triggers => null;

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) =>
      ShortcutBindings.instance.matches(action, event, state);

  @override
  String debugDescribeKeys() => action.name;
}

/// "Ctrl+B" (or "Ctrl+B or Ctrl+Shift+B"), or null when unbound: for
/// tooltips.
String? shortcutLabel(ShortcutAction action) {
  final combos = ShortcutBindings.instance.of(action);
  if (combos.isEmpty) return null;
  return combos.map((c) => c.label).join(' or ');
}
