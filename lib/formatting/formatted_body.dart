import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../desktop/background_pause.dart';
import '../emotes/big_emoji.dart';
import '../emotes/emote_image.dart';
import '../settings/emote_size_prefs.dart';
import '../settings/media_settings.dart';
import '../theme/dampchat_theme.dart';
import '../theme/emoji_font.dart';
import '../messages/user_sheet.dart';
import 'links.dart';

/// Monospace for code, bundled in assets/fonts so it's the same everywhere.
const monoFamily = 'JetBrains Mono';
List<String> get monoFallback => [
  'monospace',
  'Consolas',
  'Menlo',
  ...EmojiFont.fallback,
];

/// What tapping a mention pill does under this widget. Message lists put
/// one around each message so the profile sheet gets the list's actions
/// (Mention, Send message, ...); elsewhere a plain profile sheet opens.
class MentionTap extends InheritedWidget {
  final void Function(BuildContext context, String userId) onTap;

  const MentionTap({required this.onTap, required super.child, super.key});

  @override
  bool updateShouldNotify(MentionTap old) => false;
}

/// Opens the profile sheet of the user a mention pill points at.
void openMention(BuildContext context, Room room, String userId) {
  final handler = context.getInheritedWidgetOfExactType<MentionTap>();
  if (handler != null) {
    handler.onTap(context, userId);
  } else {
    showUserSheet(context, room: room, userId: userId);
  }
}

/// Message types whose body is text we can format.
const _textTypes = {MessageTypes.Text, MessageTypes.Notice, MessageTypes.Emote};

/// The text of a message: its `formatted_body` (Matrix HTML) when it has one,
/// otherwise its plain body with bare links made clickable.
class FormattedBody extends StatefulWidget {
  final Event event;

  /// Whether the text can be selected with the mouse. Off on phones, where
  /// a long press opens the message's actions instead.
  final bool selectable;

  const FormattedBody({required this.event, this.selectable = true, super.key});

  @override
  State<FormattedBody> createState() => _FormattedBodyState();
}

class _FormattedBodyState extends State<FormattedBody> {
  dom.DocumentFragment? _html;
  String _plain = '';

  /// Set when the message is nothing but a few emoji, shown big.
  List<BigEmojiPart>? _bigEmoji;
  String? _source;

  /// Spoilers the user has tapped open, by their order in the message.
  final _revealed = <int>{};

  /// The last build, reused while nothing it depends on changed. Rebuilding
  /// on every hover would replace the link and spoiler tap recognizers in
  /// the middle of a click, and the click would be lost.
  Widget? _built;
  Object? _builtKey;
  final _recognizers = <GestureRecognizer>[];

  @override
  void initState() {
    super.initState();
    _parse();
    EmoteSizePrefs.systemEffective.addListener(_emojiSizeChanged);
  }

  void _emojiSizeChanged() => setState(() {});

  @override
  void didUpdateWidget(FormattedBody old) {
    super.didUpdateWidget(old);
    _parse();
  }

  void _parse() {
    final event = widget.event;
    final html = isHtmlFormatted(event) || isHtmlCaption(event)
        ? event.formattedText
        : null;
    final source = html ?? event.content.tryGet<String>('body') ?? '';
    if (source == _source && html != null) return;
    _source = html != null ? source : 'plain:$source';
    _bigEmoji = bigEmojiParts(event);
    if (html != null) {
      _html = html_parser.parseFragment(html);
    } else {
      _html = null;
      _plain = _hasBody(event)
          ? event.calcLocalizedBody(
              const MatrixDefaultLocalizations(),
              hideReply: true,
            )
          : _noBody(event);
    }
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    EmoteSizePrefs.systemEffective.removeListener(_emojiSizeChanged);
    _disposeRecognizers();
    super.dispose();
  }

  TapGestureRecognizer _tap(VoidCallback onTap) {
    final r = TapGestureRecognizer()..onTap = onTap;
    _recognizers.add(r);
    return r;
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final event = widget.event;
    final emojiHeight = EmoteSizePrefs.systemEffective.value.text;
    final textScale = MediaQuery.textScalerOf(context).scale(100) / 100;
    final emoteName = event.messageType == MessageTypes.Emote
        ? event.senderFromMemoryOrFallback.calcDisplayname()
        : null;
    final key = (
      _source,
      _plain,
      _revealed.join(','),
      c,
      event.messageType,
      emoteName,
      event.room.client.userID,
      widget.selectable,
      emojiHeight,
      textScale,
    );
    if (_built != null && key == _builtKey) return _built!;
    if (_bigEmoji case final parts?) {
      _disposeRecognizers();
      _builtKey = key;
      return _built = BigEmojiBody(room: event.room, parts: parts);
    }
    _disposeRecognizers();
    final notice = event.messageType == MessageTypes.Notice;
    final base = TextStyle(
      color: notice ? c.muted : c.text,
      fontSize: 15,
      height: 1.35,
    );
    final renderer = _Renderer(
      context: context,
      colors: c,
      room: event.room,
      base: base,
      revealed: _revealed,
      tap: _tap,
      onToggleSpoiler: (i) => setState(() {
        if (!_revealed.remove(i)) _revealed.add(i);
      }),
      emojiHeight: emojiHeight,
      textScale: textScale,
    );

    final html = _html;
    final List<Widget> blocks;
    if (html == null) {
      blocks = [
        Text.rich(
          TextSpan(
            children: [
              for (final s in renderer.linkify(_plain, base))
                ...renderer.sizeEmoji(s),
            ],
          ),
        ),
      ];
    } else {
      final prefix = emoteName == null ? null : '* $emoteName ';
      blocks = renderer.render(html.nodes, prefix: prefix);
    }
    _builtKey = key;
    final text = DefaultTextStyle.merge(
      style: base,
      child: blocks.length == 1
          ? blocks.single
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: blocks,
            ),
    );
    return _built = widget.selectable
        ? SelectionArea(
            // Right-click opens the message's actions, so no text menu
            // (Ctrl+C still copies a selection).
            contextMenuBuilder: (_, _) => const SizedBox.shrink(),
            child: text,
          )
        : text;
  }
}

/// Whether [event] is a text message that carries Matrix HTML.
bool isHtmlFormatted(Event event) =>
    _textTypes.contains(event.messageType) &&
    event.content.tryGet<String>('format') == 'org.matrix.custom.html' &&
    event.formattedText.trim().isNotEmpty;

/// Whether [event] is an image, video, audio or file message whose caption
/// carries Matrix HTML. Since Matrix v1.10 a media message with a
/// `filename` uses `body` (and `formatted_body`) as its caption.
bool isHtmlCaption(Event event) {
  if (_textTypes.contains(event.messageType)) return false;
  final filename = event.content.tryGet<String>('filename');
  if (filename == null || filename.isEmpty) return false;
  final body = event.content.tryGet<String>('body') ?? '';
  if (body.isEmpty || body == filename) return false;
  return event.content.tryGet<String>('format') == 'org.matrix.custom.html' &&
      event.formattedText.trim().isNotEmpty;
}

/// Inline formatting in effect at a point in the HTML tree.
@immutable
class _Fmt {
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;
  final bool code;
  final double scale;
  final Color? color;
  final Color? background;
  final String? href;
  final String? mention;
  final int? spoiler;

  const _Fmt({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.code = false,
    this.scale = 1,
    this.color,
    this.background,
    this.href,
    this.mention,
    this.spoiler,
  });

  _Fmt copyWith({
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strike,
    bool? code,
    double? scale,
    Color? color,
    Color? background,
    String? href,
    String? mention,
    int? spoiler,
  }) => _Fmt(
    bold: bold ?? this.bold,
    italic: italic ?? this.italic,
    underline: underline ?? this.underline,
    strike: strike ?? this.strike,
    code: code ?? this.code,
    scale: scale ?? this.scale,
    color: color ?? this.color,
    background: background ?? this.background,
    href: href ?? this.href,
    mention: mention ?? this.mention,
    spoiler: spoiler ?? this.spoiler,
  );
}

/// Turns sanitized Matrix HTML into widgets. Only the tags and attributes
/// the spec allows have any effect; anything else renders as its text.
/// See https://spec.matrix.org/latest/client-server-api/#mroommessage-msgtypes
class _Renderer {
  final BuildContext context;
  final DampColors colors;
  final Room room;
  final TextStyle base;
  final Set<int> revealed;
  final TapGestureRecognizer Function(VoidCallback) tap;
  final void Function(int) onToggleSpoiler;

  /// On-screen height for Unicode emoji, or null to keep them at the text
  /// size (Settings › Reactions › System emoji size).
  final double? emojiHeight;
  final double textScale;

  var _spoilerCount = 0;

  _Renderer({
    required this.context,
    required this.colors,
    required this.room,
    required this.base,
    required this.revealed,
    required this.tap,
    required this.onToggleSpoiler,
    this.emojiHeight,
    this.textScale = 1,
  });

  /// [span] split so its Unicode emoji get their own size, each piece
  /// keeping the span's style, link and cursor. [scale] is the size of the
  /// text relative to body text (headings are bigger).
  List<InlineSpan> sizeEmoji(InlineSpan span, {double scale = 1}) {
    final height = emojiHeight;
    final text = span is TextSpan ? span.text : null;
    if (span is! TextSpan ||
        height == null ||
        text == null ||
        span.children != null) {
      return [span];
    }
    final runs = splitEmojiRuns(text);
    if (runs.every((r) => !r.$2)) return [span];
    final emojiStyle = (span.style ?? const TextStyle()).copyWith(
      fontSize: EmoteSizePrefs.emojiFontSize(
        height: height,
        textScale: textScale,
        scale: scale,
      ),
    );
    return [
      for (final (run, emoji) in runs)
        TextSpan(
          text: run,
          style: emoji ? emojiStyle : span.style,
          recognizer: span.recognizer,
          mouseCursor: span.mouseCursor,
        ),
    ];
  }

  static const _maxDepth = 100;

  List<Widget> render(List<dom.Node> nodes, {String? prefix}) {
    final out = _Blocks(this);
    if (prefix != null) out.addText(prefix, const _Fmt());
    for (final n in nodes) {
      _visit(n, const _Fmt(), out, 0);
    }
    out.flush();
    return out.blocks;
  }

  List<Widget> _renderInner(List<dom.Node> nodes, _Fmt f, int depth) {
    final out = _Blocks(this);
    for (final n in nodes) {
      _visit(n, f, out, depth);
    }
    out.flush();
    return out.blocks;
  }

  Widget _column(List<Widget> children) => children.length == 1
      ? children.single
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: children,
        );

  void _visit(dom.Node node, _Fmt f, _Blocks out, int depth) {
    if (depth > _maxDepth) return;
    if (node is dom.Text) {
      out.addText(node.text, f);
      return;
    }
    if (node is! dom.Element) return;
    final el = node;
    final d = depth + 1;
    void inline(_Fmt nf) {
      for (final n in el.nodes) {
        _visit(n, nf, out, d);
      }
    }

    switch (el.localName) {
      // Reply fallbacks duplicate the replied-to message; drop them.
      case 'mx-reply':
      case 'script':
      case 'style':
        return;
      case 'br':
        out.addRaw('\n', f);
      case 'b' || 'strong':
        inline(f.copyWith(bold: true));
      case 'i' || 'em' || 'cite':
        inline(f.copyWith(italic: true));
      case 'u' || 'ins':
        inline(f.copyWith(underline: true));
      case 's' || 'del' || 'strike':
        inline(f.copyWith(strike: true));
      case 'code':
        inline(f.copyWith(code: true));
      case 'sup' || 'sub':
        inline(f.copyWith(scale: f.scale * 0.75));
      case 'a':
        inline(_linkFmt(el, f));
      case 'font' || 'span':
        inline(_spanFmt(el, f));
      case 'img':
        out.addImage(el, f);
      case 'p' || 'div' || 'caption' || 'details' || 'summary':
        out.addBlock(_column(_renderInner(el.nodes, f, d)));
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        final level = int.parse(el.localName!.substring(1));
        final scale = const [1.5, 1.3, 1.15, 1.05, 1.0, 0.9][level - 1];
        out.addBlock(
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: _column(
              _renderInner(
                el.nodes,
                f.copyWith(bold: true, scale: f.scale * scale),
                d,
              ),
            ),
          ),
        );
      case 'blockquote':
        out.addBlock(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: colors.muted, width: 4)),
            ),
            // The text takes the bar's colour, so a quote reads apart from
            // the message around it. Links, mentions and colours the sender
            // chose inside it keep their own.
            child: _column(
              _renderInner(el.nodes, f.copyWith(color: colors.muted), d),
            ),
          ),
        );
      case 'pre':
        out.addBlock(_codeBlock(el.text));
      case 'ul' || 'ol':
        out.addBlock(_list(el, f, d));
      case 'li':
        out.addBlock(_column(_renderInner(el.nodes, f, d)));
      case 'hr':
        out.addBlock(Divider(color: colors.selected, height: 16));
      case 'table':
        out.addBlock(_table(el, f, d));
      default:
        inline(f);
    }
  }

  _Fmt _linkFmt(dom.Element el, _Fmt f) {
    final href = safeLinkTarget(el.attributes['href']);
    if (href == null) return f;
    final mention = matrixToIdentifier(href);
    if (mention != null) return f.copyWith(mention: mention);
    return f.copyWith(href: href);
  }

  _Fmt _spanFmt(dom.Element el, _Fmt f) {
    var nf = f;
    final color = _parseColor(
      el.attributes['data-mx-color'] ??
          (el.localName == 'font' ? el.attributes['color'] : null),
    );
    if (color != null) nf = nf.copyWith(color: color);
    final bg = _parseColor(el.attributes['data-mx-bg-color']);
    if (bg != null) nf = nf.copyWith(background: bg);
    if (el.localName == 'span' &&
        el.attributes.containsKey('data-mx-spoiler')) {
      nf = nf.copyWith(spoiler: _spoilerCount++);
    }
    return nf;
  }

  static Color? _parseColor(String? value) {
    if (value == null) return null;
    final m = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(value.trim());
    if (m == null) return null;
    return Color(0xFF000000 | int.parse(m[1]!, radix: 16));
  }

  TextStyle styleFor(_Fmt f) {
    final decorations = [
      if (f.underline || (f.href != null && f.spoiler == null))
        TextDecoration.underline,
      if (f.strike) TextDecoration.lineThrough,
    ];
    final hidden = f.spoiler != null && !revealed.contains(f.spoiler);
    final mentionOfMe = f.mention != null && f.mention == room.client.userID;
    Color? color = f.color;
    Color? background = f.background;
    if (f.href != null) color = linkColor;
    if (f.mention != null) {
      color = mentionOfMe ? colors.onAccent : colors.accent;
      background = mentionOfMe
          ? colors.accent
          : colors.accent.withValues(alpha: 0.18);
    }
    if (f.code) background ??= colors.rail;
    if (f.spoiler != null) {
      if (hidden) {
        color = spoilerColor;
        background = spoilerColor;
      } else {
        // A faint tint keeps the revealed spoiler's extent visible, so it's
        // clear where to tap to hide it again.
        background ??= colors.text.withValues(alpha: 0.08);
      }
    }
    return TextStyle(
      fontWeight: f.bold || f.mention != null ? FontWeight.w600 : null,
      fontStyle: f.italic ? FontStyle.italic : null,
      decoration: decorations.isEmpty
          ? null
          : TextDecoration.combine(decorations),
      decorationColor: hidden ? Colors.transparent : color,
      color: color,
      backgroundColor: background,
      fontFamily: f.code ? monoFamily : null,
      fontFamilyFallback: f.code ? monoFallback : null,
      fontSize: (base.fontSize ?? 15) * f.scale * (f.code ? 0.9 : 1),
    );
  }

  Color get linkColor => DampColors.of(context).link;

  /// Hidden spoiler block: near-black, so it stands out against the chat
  /// background and the card tints in both Flat and Cards styles.
  Color get spoilerColor => DampColors.of(context).spoiler;

  GestureRecognizer? recognizerFor(_Fmt f) {
    final spoiler = f.spoiler;
    if (spoiler != null && !revealed.contains(spoiler)) {
      return tap(() => onToggleSpoiler(spoiler));
    }
    final href = f.href;
    if (href != null) return tap(() => openLink(context, href));
    final mention = f.mention;
    if (mention != null) return tap(() => openMention(context, room, mention));
    // Tapping a revealed spoiler (outside any link in it) hides it again.
    if (spoiler != null) return tap(() => onToggleSpoiler(spoiler));
    return null;
  }

  /// Plain text with bare URLs turned into links.
  List<InlineSpan> linkify(String text, TextStyle style) {
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in bareUrlPattern.allMatches(text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start)));
      }
      final url = m[0]!;
      final target = url.startsWith(RegExp('https?://', caseSensitive: false))
          ? url
          : 'https://$url';
      spans.add(
        TextSpan(
          text: url,
          style: TextStyle(
            color: linkColor,
            decoration: TextDecoration.underline,
            decorationColor: linkColor,
          ),
          mouseCursor: SystemMouseCursors.click,
          recognizer: tap(() => openLink(context, target)),
        ),
      );
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return spans;
  }

  Widget _codeBlock(String text) {
    final code = text.endsWith('\n')
        ? text.substring(0, text.length - 1)
        : text;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: colors.rail,
        border: Border.all(color: colors.divider),
        borderRadius: BorderRadius.circular(6),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(10),
        child: Text(
          code,
          softWrap: false,
          style: TextStyle(
            fontFamily: monoFamily,
            fontFamilyFallback: monoFallback,
            fontSize: 13.5,
            height: 1.4,
            color: colors.text,
          ),
        ),
      ),
    );
  }

  Widget _list(dom.Element el, _Fmt f, int depth) {
    final ordered = el.localName == 'ol';
    var n = int.tryParse(el.attributes['start'] ?? '') ?? 1;
    final rows = <Widget>[];
    for (final child in el.nodes) {
      if (child is dom.Text && child.text.trim().isEmpty) continue;
      final marker = ordered ? '${n++}.' : (depth > 3 ? '◦' : '•');
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: ordered ? 26 : 18,
              child: Text(
                marker,
                textAlign: ordered ? TextAlign.right : TextAlign.center,
                style: base.copyWith(color: colors.muted),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _column(
                child is dom.Element && child.localName == 'li'
                    ? _renderInner(child.nodes, f, depth + 1)
                    : _renderInner([child], f, depth + 1),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: _column(rows),
    );
  }

  Widget _table(dom.Element el, _Fmt f, int depth) {
    final rows = el.querySelectorAll('tr');
    if (rows.isEmpty) return const SizedBox.shrink();
    final width = rows
        .map((r) => r.children.where(_isCell).length)
        .fold<int>(0, (a, b) => a > b ? a : b);
    if (width == 0) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: colors.selected),
        children: [
          for (final r in rows)
            TableRow(
              children: [
                for (final cell in r.children.where(_isCell))
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: _column(
                      _renderInner(
                        cell.nodes,
                        cell.localName == 'th' ? f.copyWith(bold: true) : f,
                        depth + 1,
                      ),
                    ),
                  ),
                for (var i = r.children.where(_isCell).length; i < width; i++)
                  const SizedBox.shrink(),
              ],
            ),
        ],
      ),
    );
  }

  static bool _isCell(dom.Element e) =>
      e.localName == 'td' || e.localName == 'th';
}

/// Collects inline spans into paragraphs, and paragraphs and block widgets
/// into a list.
class _Blocks {
  final _Renderer r;
  final blocks = <Widget>[];
  var _spans = <InlineSpan>[];

  /// The last character added, for collapsing whitespace like HTML does.
  String _lastChar = '\n';

  _Blocks(this.r);

  void addText(String text, _Fmt f) {
    if (f.code) {
      // Inline code keeps its spaces.
      addRaw(text.replaceAll('\n', ' '), f);
      return;
    }
    var t = text.replaceAll(RegExp(r'\s+'), ' ');
    if (_lastChar == ' ' || _lastChar == '\n') t = t.trimLeft();
    if (t.isEmpty) return;
    addRaw(t, f);
  }

  void addRaw(String text, _Fmt f) {
    if (text.isEmpty) return;
    final recognizer = r.recognizerFor(f);
    final span = TextSpan(
      text: text,
      style: r.styleFor(f),
      recognizer: recognizer,
      mouseCursor: recognizer != null ? SystemMouseCursors.click : null,
    );
    // Code keeps its emoji at the code's size.
    _spans.addAll(f.code ? [span] : r.sizeEmoji(span, scale: f.scale));
    _lastChar = text[text.length - 1];
  }

  void addImage(dom.Element el, _Fmt f) {
    final src = el.attributes['src'];
    final mxc = src == null ? null : Uri.tryParse(src);
    final alt = el.attributes['alt'] ?? el.attributes['title'] ?? '';
    // The spec only allows mxc:// images; anything else shows its alt text.
    if (mxc == null || !mxc.isScheme('mxc')) {
      addText(alt, f);
      return;
    }
    final emote = el.attributes.containsKey('data-mx-emoticon');
    final requested = double.tryParse(el.attributes['height'] ?? '');
    Widget image(double height) => InlineMxcImage(
      client: r.room.client,
      mxc: mxc,
      height: height,
      alt: alt,
    );
    _spans.add(
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Tooltip(
          message: el.attributes['title'] ?? alt,
          // Custom emoji follow their own size setting (Settings ›
          // Reactions); other inline images keep the size they were sent at.
          child: emote
              ? TextEmoteSize(
                  scale: f.scale,
                  builder: (_, height) => image(height),
                )
              : image((requested ?? 64).clamp(16, 128).toDouble()),
        ),
      ),
    );
    _lastChar = 'x';
  }

  void flush() {
    if (_spans.isEmpty) return;
    // Drop trailing whitespace and line breaks at the end of a paragraph.
    while (_spans.isNotEmpty) {
      final last = _spans.last;
      if (last is! TextSpan) break;
      final trimmed = last.text!.trimRight();
      if (trimmed.isNotEmpty) {
        _spans.last = TextSpan(
          text: trimmed,
          style: last.style,
          recognizer: last.recognizer,
          mouseCursor: last.mouseCursor,
        );
        break;
      }
      _spans.removeLast();
    }
    if (_spans.isNotEmpty) {
      blocks.add(Text.rich(TextSpan(children: _spans)));
    }
    _spans = [];
    _lastChar = '\n';
  }

  void addBlock(Widget w) {
    flush();
    blocks.add(w);
  }
}

/// A small mxc:// image shown in a line of text, like a custom emote.
/// Animated emoji (GIFs) play while Settings › Media › "Play animated
/// emoji" is on (and, on Windows, as GIF playback allows).
class InlineMxcImage extends StatefulWidget {
  final Client client;
  final Uri mxc;
  final double height;
  final String alt;

  const InlineMxcImage({
    required this.client,
    required this.mxc,
    required this.height,
    required this.alt,
    super.key,
  });

  @override
  State<InlineMxcImage> createState() => _InlineMxcImageState();
}

class _InlineMxcImageState extends State<InlineMxcImage> {
  /// Waits before trying a failed emoji again (each after the download
  /// itself already retried). After the last, it stays as its alt text
  /// until it's built afresh.
  static const _retryAfter = [
    Duration(seconds: 10),
    Duration(seconds: 30),
    Duration(minutes: 2),
  ];

  late Future<Uint8List> _bytes;
  Timer? _retry;
  int _failures = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final future = _bytes = EmoteBytes.load(widget.client, widget.mxc);
    future.then<void>(
      (_) {},
      onError: (Object _) {
        if (!mounted || !identical(future, _bytes)) return;
        if (_failures >= _retryAfter.length) return;
        _retry?.cancel();
        _retry = Timer(_retryAfter[_failures++], () {
          if (mounted) setState(_load);
        });
      },
    );
  }

  @override
  void didUpdateWidget(InlineMxcImage old) {
    super.didUpdateWidget(old);
    if (old.mxc != widget.mxc) {
      _retry?.cancel();
      _failures = 0;
      _load();
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Never show the raw mxc:// address in place of a picture.
    final alt = widget.alt.startsWith('mxc://') ? '' : widget.alt;
    Widget fallback(BuildContext _) => alt.isEmpty
        ? Icon(
            Icons.broken_image_outlined,
            size: widget.height,
            color: Theme.of(context).disabledColor,
          )
        : Text(alt);
    return FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snap) {
        if (snap.hasError) return fallback(context);
        final bytes = snap.data;
        if (bytes == null) return SizedBox.square(dimension: widget.height);
        // On Windows, Settings › Media › GIF playback can hold emoji still
        // until the mouse is over them.
        return HoverToPlay(
          builder: (context, hovered) => ListenableBuilder(
            listenable: Listenable.merge([
              MediaPrefs.listenable(widget.client),
              GifPlayback.level,
            ]),
            builder: (context, _) => EmoteFrames(
              bytes: bytes,
              height: widget.height,
              animate:
                  MediaPrefs.listenable(widget.client).value.animateEmotes &&
                  (GifPlayback.emojiPlay || hovered),
              errorBuilder: fallback,
            ),
          ),
        );
      },
    );
  }
}

bool _hasBody(Event event) {
  if (event.redacted || event.type != EventTypes.Message) return true;
  final body = event.content['body'];
  return body is String && body.isNotEmpty;
}

/// Shown instead of the SDK's "Unknown message format of type ..." for a
/// message without a body.
String _noBody(Event event) {
  Logs().w(
    'Message ${event.eventId} has no body (status ${event.status}, '
    'msgtype ${event.messageType}, keys ${event.content.keys.toList()})',
  );
  if (event.status.isSending) return 'Sending…';
  return 'Empty message';
}
