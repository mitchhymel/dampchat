import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../formatting/formatted_body.dart';

/// Messages with more emoji than this show at the normal size.
const bigEmojiMax = 10;

/// One emoji of an emoji-only message: a Unicode emoji ([text]) or a
/// custom emote image ([mxc]).
@immutable
class BigEmojiPart {
  final String? text;
  final Uri? mxc;

  /// The emote's alt text (its `:shortcode:`) and tooltip.
  final String alt;
  final String? title;

  const BigEmojiPart.text(String this.text)
    : mxc = null,
      alt = '',
      title = null;

  const BigEmojiPart.image(Uri this.mxc, this.alt, this.title) : text = null;
}

/// One emoji as people see it: a pictograph with its variation selector,
/// skin tone, tag sequence (subdivision flags) and ZWJ joins, a pair of
/// regional indicators (a flag), or a keycap.
// The analyzer doesn't know Unicode property escapes; the VM and browsers do.
final _emojiCluster = RegExp(
  // ignore: valid_regexps
  r'(?:\p{Regional_Indicator}\p{Regional_Indicator}'
  r'|[0-9#*]️?⃣'
  r'|\p{Extended_Pictographic}[︎️]?\p{Emoji_Modifier}?'
  r'[\u{E0020}-\u{E007F}]*)'
  r'(?:‍\p{Extended_Pictographic}️?\p{Emoji_Modifier}?)*',
  unicode: true,
);

/// ©, ® and ™ count as emoji only when asked to (with U+FE0F).
const _textSymbols = {'©', '®', '™'};

/// Splits [text] into runs of plain text and runs of emoji, in order, as
/// (run, isEmoji). Text symbols such as © stay plain text.
List<(String, bool)> splitEmojiRuns(String text) {
  final out = <(String, bool)>[];
  void add(String run, bool emoji) {
    if (run.isEmpty) return;
    if (out.isNotEmpty && out.last.$2 == emoji) {
      out.last = (out.last.$1 + run, emoji);
    } else {
      out.add((run, emoji));
    }
  }

  var last = 0;
  for (final m in _emojiCluster.allMatches(text)) {
    final e = m[0]!;
    if (_textSymbols.contains(e)) continue;
    add(text.substring(last, m.start), false);
    add(e, true);
    last = m.end;
  }
  add(text.substring(last), false);
  return out;
}

/// Splits [text] into emoji, or returns null if anything other than emoji
/// and whitespace is in it.
@visibleForTesting
List<BigEmojiPart>? emojiOnlyParts(String text) {
  final parts = <BigEmojiPart>[];
  var rest = text;
  for (final m in _emojiCluster.allMatches(text)) {
    final e = m[0]!;
    if (_textSymbols.contains(e)) return null;
    parts.add(BigEmojiPart.text(e));
  }
  rest = text.replaceAll(_emojiCluster, '');
  // Stray variation selectors and joiners are invisible.
  rest = rest.replaceAll(RegExp('[\\s️︎‍]'), '');
  return rest.isEmpty ? parts : null;
}

/// Tags that only wrap or break up the emoji.
const _wrappers = {'p', 'span', 'font', 'div', 'br'};

bool _walk(List<dom.Node> nodes, List<BigEmojiPart> out) {
  for (final node in nodes) {
    if (node is dom.Text) {
      final found = emojiOnlyParts(node.text);
      if (found == null) return false;
      out.addAll(found);
    } else if (node is dom.Element) {
      final tag = node.localName;
      if (tag == 'mx-reply') continue;
      if (tag == 'img') {
        final src = Uri.tryParse(node.attributes['src'] ?? '');
        if (src == null ||
            !src.isScheme('mxc') ||
            !node.attributes.containsKey('data-mx-emoticon')) {
          return false;
        }
        final alt = node.attributes['alt'] ?? node.attributes['title'] ?? '';
        out.add(BigEmojiPart.image(src, alt, node.attributes['title']));
      } else if (_wrappers.contains(tag)) {
        if (!_walk(node.nodes, out)) return false;
      } else {
        return false;
      }
    }
  }
  return true;
}

/// The emoji of [event] if it's a text message of nothing but emoji
/// (Unicode or custom), at most [bigEmojiMax] of them; otherwise null.
List<BigEmojiPart>? bigEmojiParts(Event event) {
  if (event.type != EventTypes.Message ||
      event.messageType != MessageTypes.Text) {
    return null;
  }
  final List<BigEmojiPart>? parts;
  if (isHtmlFormatted(event)) {
    final out = <BigEmojiPart>[];
    parts = _walk(html_parser.parseFragment(event.formattedText).nodes, out)
        ? out
        : null;
  } else {
    parts = emojiOnlyParts(
      event.calcLocalizedBody(
        const MatrixDefaultLocalizations(),
        hideReply: true,
      ),
    );
  }
  if (parts == null || parts.isEmpty || parts.length > bigEmojiMax) {
    return null;
  }
  return parts;
}

/// An emoji-only message, drawn big like a sticker: a lone emoji biggest,
/// a few a bit smaller.
class BigEmojiBody extends StatelessWidget {
  final Room room;
  final List<BigEmojiPart> parts;

  const BigEmojiBody({required this.room, required this.parts, super.key});

  @override
  Widget build(BuildContext context) {
    final n = parts.length;
    // Custom emoji are pictures with some empty margin, so they get a bit
    // more height than a Unicode emoji's font size.
    final (double image, double font) = n == 1
        ? (112, 64)
        : n <= 3
        ? (72, 48)
        : (52, 36);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final p in parts)
            if (p.mxc case final mxc?)
              Tooltip(
                message: p.title ?? p.alt,
                waitDuration: const Duration(milliseconds: 400),
                child: InlineMxcImage(
                  client: room.client,
                  mxc: mxc,
                  height: image,
                  alt: p.alt,
                ),
              )
            else
              Text(p.text!, style: TextStyle(fontSize: font, height: 1.15)),
        ],
      ),
    );
  }
}
