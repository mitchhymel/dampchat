import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How big custom emoji (image pack emotes) show in messages, separately
/// from Settings › Appearance › Text size. Kept on this device, like the
/// text size, since a phone and a desktop want different sizes.
class EmoteSizePrefs {
  EmoteSizePrefs._();

  /// Height of a custom emoji in message text at the default text size.
  static const textEmoteBase = 24.0;
  static const minTextEmote = 16.0;
  static const maxTextEmote = 128.0;

  /// Height of a custom emoji in a reaction chip under a message.
  static const defaultReaction = 18.0;
  static const minReaction = 14.0;
  static const maxReaction = 64.0;

  static const _textKey = 'emotes.size_in_text';
  static const _reactionKey = 'emotes.size_in_reactions';

  static final _store = SharedPreferencesAsync();
  static ValueNotifier<double?>? _text;
  static ValueNotifier<double>? _reaction;

  /// Custom emoji height in message text, in logical pixels on screen, or
  /// null to grow and shrink with the text size (the default).
  static ValueListenable<double?> get textEmote => _text ??= () {
    final n = ValueNotifier<double?>(null);
    () async {
      try {
        final saved = await _store.getDouble(_textKey);
        if (saved != null) n.value = saved.clamp(minTextEmote, maxTextEmote);
      } catch (_) {
        // Keep the default.
      }
    }();
    return n;
  }();

  /// Custom emoji height in reaction chips, in logical pixels.
  static ValueListenable<double> get reaction => _reaction ??= () {
    final n = ValueNotifier<double>(defaultReaction);
    () async {
      try {
        final saved = await _store.getDouble(_reactionKey);
        if (saved != null) n.value = saved.clamp(minReaction, maxReaction);
      } catch (_) {
        // Keep the default.
      }
    }();
    return n;
  }();

  // ── System (Unicode) emoji ──

  /// A Unicode emoji glyph is this many times its font size tall (Noto
  /// Color Emoji: 1200 of 1024 units, the same as Google's 128 px bitmaps
  /// at 109 ppem; Apple's are about the same),
  /// so a size in on-screen pixels compares with a custom emoji's height.
  static const emojiGlyphHeight = 128 / 109;

  static const _systemTextKey = 'emoji.size_in_text';
  static const _systemReactionKey = 'emoji.size_in_reactions';
  static const _syncKey = 'emoji.size_sync_custom';

  static ValueNotifier<double?>? _systemText;
  static ValueNotifier<double?>? _systemReaction;
  static ValueNotifier<bool>? _sync;
  static ValueNotifier<SystemEmojiSize>? _systemEffective;

  static ValueNotifier<T> _loaded<T>(T initial, Future<T?> Function() read) {
    final n = ValueNotifier<T>(initial);
    () async {
      try {
        final saved = await read();
        if (saved != null) n.value = saved;
      } catch (_) {
        // Keep the default.
      }
    }();
    return n;
  }

  /// Unicode emoji height in message text, in on-screen pixels, or null to
  /// match the text size (the default).
  static ValueListenable<double?> get systemText =>
      _systemText ??= _loaded<double?>(
        null,
        () async =>
            (await _store.getDouble(_systemTextKey))
                ?.clamp(minTextEmote, maxTextEmote),
      );

  /// Unicode emoji height in reaction chips, in on-screen pixels, or null
  /// to follow the text size (the default).
  static ValueListenable<double?> get systemReaction =>
      _systemReaction ??= _loaded<double?>(
        null,
        () async =>
            (await _store.getDouble(_systemReactionKey))
                ?.clamp(minReaction, maxReaction),
      );

  /// Whether Unicode emoji use the custom emoji sizes instead of their own.
  /// Off by default.
  static ValueListenable<bool> get syncWithCustom =>
      _sync ??= _loaded<bool>(false, () => _store.getBool(_syncKey));

  /// The Unicode emoji sizes in use, after [syncWithCustom].
  static ValueListenable<SystemEmojiSize> get systemEffective =>
      _systemEffective ??= () {
        final n = ValueNotifier(SystemEmojiSize.current());
        void update() => n.value = SystemEmojiSize.current();
        for (final l in <Listenable>[
          systemText,
          systemReaction,
          syncWithCustom,
          textEmote,
          reaction,
        ]) {
          l.addListener(update);
        }
        return n;
      }();

  static Future<void> setSystemText(double? value) async {
    systemText;
    _systemText!.value = value;
    if (value == null) {
      await _store.remove(_systemTextKey);
    } else {
      await _store.setDouble(_systemTextKey, value);
    }
  }

  static Future<void> setSystemReaction(double? value) async {
    systemReaction;
    _systemReaction!.value = value;
    if (value == null) {
      await _store.remove(_systemReactionKey);
    } else {
      await _store.setDouble(_systemReactionKey, value);
    }
  }

  static Future<void> setSyncWithCustom(bool value) async {
    syncWithCustom;
    _sync!.value = value;
    await _store.setBool(_syncKey, value);
  }

  /// The font size that draws a Unicode emoji [height] on-screen pixels
  /// tall, before the text's own scaling (which multiplies it back in).
  static double emojiFontSize({
    required double height,
    required double textScale,
    double scale = 1,
  }) => height * scale / (textScale <= 0 ? 1 : textScale) / emojiGlyphHeight;

  static Future<void> setTextEmote(double? value) async {
    textEmote;
    _text!.value = value;
    if (value == null) {
      await _store.remove(_textKey);
    } else {
      await _store.setDouble(_textKey, value);
    }
  }

  static Future<void> setReaction(double value) async {
    reaction;
    _reaction!.value = value;
    await _store.setDouble(_reactionKey, value);
  }

  /// The height to give a custom emoji inside a line of text, before the
  /// text's own scaling. Flutter scales widgets in text by the text scale
  /// (Appearance › Text size), so a fixed size divides that back out.
  /// [scale] is the size of the surrounding text relative to normal body
  /// text, e.g. 1.5 in a heading.
  static double inTextHeight({
    required double? fixed,
    required double textScale,
    double scale = 1,
  }) {
    if (fixed == null || textScale <= 0) return textEmoteBase * scale;
    return fixed * scale / textScale;
  }
}

/// How big Unicode emoji show, in on-screen pixels; null follows the text
/// size as plain text does.
@immutable
class SystemEmojiSize {
  final double? text;
  final double? reaction;

  const SystemEmojiSize({this.text, this.reaction});

  factory SystemEmojiSize.current() => EmoteSizePrefs.syncWithCustom.value
      ? SystemEmojiSize(
          text: EmoteSizePrefs.textEmote.value,
          reaction: EmoteSizePrefs.reaction.value,
        )
      : SystemEmojiSize(
          text: EmoteSizePrefs.systemText.value,
          reaction: EmoteSizePrefs.systemReaction.value,
        );

  @override
  bool operator ==(Object other) =>
      other is SystemEmojiSize &&
      other.text == text &&
      other.reaction == reaction;

  @override
  int get hashCode => Object.hash(text, reaction);
}

/// A custom emoji inside message text, sized by Settings › Reactions ›
/// "Custom emoji in messages".
class TextEmoteSize extends StatelessWidget {
  /// Relative size of the surrounding text (1 = body text).
  final double scale;
  final Widget Function(BuildContext context, double height) builder;

  const TextEmoteSize({required this.builder, this.scale = 1, super.key});

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(100) / 100;
    return ValueListenableBuilder<double?>(
      valueListenable: EmoteSizePrefs.textEmote,
      builder: (context, fixed, _) => builder(
        context,
        EmoteSizePrefs.inTextHeight(
          fixed: fixed,
          textScale: textScale,
          scale: scale,
        ),
      ),
    );
  }
}
