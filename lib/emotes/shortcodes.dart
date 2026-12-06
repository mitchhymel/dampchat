import 'package:unicode_emojis/unicode_emojis.dart' as ue;

import '../formatting/markdown_editing.dart';

/// `:shortcode:` or `:pack~shortcode:`, as the composer's Markdown sender
/// reads them (see `EmoteSyntax`).
final shortcodePattern = RegExp(r':(?:([-\w]+)~)?([-\w]+):');

Map<String, String>? _unicode;

/// Unicode emoji by short name ("thumbsup" -> 👍), every short name each
/// emoji has. Leaves out emoji the picker leaves out (newer than Emoji
/// 15.1, or obsolete).
Map<String, String> unicodeShortcodes() => _unicode ??= () {
  final out = <String, String>{};
  for (final e in ue.UnicodeEmojis.allEmojis) {
    if ((double.tryParse(e.addedIn) ?? 99) > 15.1) continue;
    if (e.obsoletedBy != null) continue;
    for (final name in e.shortNames) {
      out.putIfAbsent(name, () => e.emoji);
    }
  }
  return out;
}();

/// What a `:shortcode:` match turns into when sent.
sealed class ShortcodeTarget {
  const ShortcodeTarget();
}

/// A custom emoji from one of [packs]: sent as an inline image.
class CustomShortcode extends ShortcodeTarget {
  final String mxc;
  const CustomShortcode(this.mxc);
}

/// A Unicode emoji: sent as the emoji character.
class UnicodeShortcode extends ShortcodeTarget {
  final String emoji;
  const UnicodeShortcode(this.emoji);
}

/// What [m] (a [shortcodePattern] match) resolves to. Custom emoji win over
/// Unicode ones with the same name, like when sending. `pack~name` only
/// names custom emoji.
ShortcodeTarget? resolveShortcode(
  Match m,
  Map<String, Map<String, String>> packs,
) {
  final pack = m[1];
  final code = m[2]!;
  if (pack != null) {
    final mxc = packs[pack]?[code];
    return mxc == null ? null : CustomShortcode(mxc);
  }
  for (final p in packs.values) {
    final mxc = p[code];
    if (mxc != null) return CustomShortcode(mxc);
  }
  final emoji = unicodeShortcodes()[code];
  return emoji == null ? null : UnicodeShortcode(emoji);
}

/// The `:shortcode:`s in [text] that become emoji when sent: ones that
/// resolve, outside code and links. [flags] is [markdownFlags] of [text].
Iterable<(Match, ShortcodeTarget)> resolvedShortcodes(
  String text,
  Map<String, Map<String, String>> packs, {
  List<int>? flags,
}) sync* {
  if (!text.contains(':')) return;
  final f = flags ?? markdownFlags(text);
  for (final m in shortcodePattern.allMatches(text)) {
    if (f[m.start] & (MdFlag.code | MdFlag.link) != 0) continue;
    final target = resolveShortcode(m, packs);
    if (target != null) yield (m, target);
  }
}

/// [text] with Unicode `:shortcode:`s replaced by their emoji, so both the
/// plain body and the HTML carry 👍 rather than `:thumbsup:`. Custom emoji
/// stay as `:shortcode:` for the Markdown sender to turn into images.
String replaceUnicodeShortcodes(
  String text,
  Map<String, Map<String, String>> packs,
) {
  final out = StringBuffer();
  var last = 0;
  for (final (m, target) in resolvedShortcodes(text, packs)) {
    if (target is! UnicodeShortcode) continue;
    out
      ..write(text.substring(last, m.start))
      ..write(target.emoji);
    last = m.end;
  }
  if (last == 0) return text;
  out.write(text.substring(last));
  return out.toString();
}
