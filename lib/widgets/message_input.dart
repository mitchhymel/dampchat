import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;

import '../emotes/image_packs.dart';
import '../emotes/word_emoji.dart';
import '../formatting/formatted_body.dart';
import '../formatting/links.dart';
import '../formatting/markdown_editing.dart';

import '../media/attachment_sender.dart';
import '../media/clipboard_files.dart';
import '../media/clipboard_image.dart';
import '../media/gif_picker.dart';
import '../media/pending_attachments.dart';
import '../messages/emoji_picker.dart';
import '../messages/recent_emoji.dart';
import '../settings/emoji_picker_prefs.dart';
import '../shortcuts/shortcut_bindings.dart';
import '../theme/dampchat_theme.dart';
import 'composer_picker.dart';
import 'mention_suggestions.dart';
import 'hover_ink.dart';
import 'motion.dart';
import 'tap_dismisses_keyboard.dart';

/// Composer at the bottom of a room. Text is Markdown, previewed live by
/// [MarkdownEditingController]; the "Aa" button shows a formatting toolbar,
/// and Ctrl/Cmd shortcuts (B, I, U, Shift+X, E, Shift+S, K) format the
/// selection. On desktop and web Enter sends and Shift+Enter starts a new
/// line; on phones Enter is a new line and the button sends.
class MessageInput extends StatefulWidget {
  final TextEditingController controller;
  final VoidCallback onSend;
  final String hint;

  /// Opens a picker of the given kind and attaches what's picked to the
  /// message being written. Null hides the attach button.
  final void Function(AttachmentKind kind)? onAttach;

  /// Starts a poll from the attach menu. Null leaves it out.
  final VoidCallback? onPoll;

  /// Makes a shared list from the attach menu. Null leaves it out.
  final VoidCallback? onList;

  /// Throws away what's being written (text, files, reply). Offered in the
  /// "+" menu while there's text, a file or [replying]; null hides it.
  final VoidCallback? onDiscardDraft;

  /// A reply is set, which counts as a draft for [onDiscardDraft].
  final bool replying;

  /// Sends an image the keyboard inserted (Android GIF and sticker
  /// keyboards) or that was pasted (iOS, Windows). Null turns both off.
  final Future<void> Function(Uint8List bytes, String name)? onImage;

  /// Attaches files pasted into the composer (copied in Explorer on Windows,
  /// or any file or screenshot pasted in the browser). Null turns file
  /// paste off.
  final Future<void> Function(List<AttachmentSource> files)? onFiles;

  /// Sends a GIF picked from the GIF button's search. Null hides the
  /// button.
  final Future<void> Function(PickedGif gif)? onGif;

  /// Shown above the text, e.g. who's being replied to.
  final Widget? header;

  /// Files attached to the message being written, shown as thumbnails
  /// above the text. Send sends them with the text as their caption.
  final PendingAttachments? attachments;

  /// Lets the room focus the text field (after choosing Reply). The input
  /// makes its own when null.
  final FocusNode? focusNode;

  /// Escape pressed in the text field, e.g. to cancel a reply.
  final VoidCallback? onEscape;

  /// The room the message goes to. Its custom emoji (and its spaces') show
  /// in the emoji button and in the suggestions while typing `:name`.
  final Room? room;

  /// Up arrow in an empty composer (desktop), e.g. to edit the user's last
  /// message. Null turns it off.
  final VoidCallback? onEditLast;

  /// Editing a sent message: the send button saves instead.
  final bool editing;

  const MessageInput({
    required this.controller,
    required this.onSend,
    this.hint = 'Message',
    this.onAttach,
    this.onPoll,
    this.onList,
    this.onDiscardDraft,
    this.replying = false,
    this.onImage,
    this.onFiles,
    this.onGif,
    this.header,
    this.attachments,
    this.focusNode,
    this.onEscape,
    this.room,
    this.onEditLast,
    this.editing = false,
    super.key,
  });

  @override
  State<MessageInput> createState() => _MessageInputState();
}

class _MessageInputState extends State<MessageInput> {
  FocusNode? _ownFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());
  bool _toolbar = false;

  /// Whether the text field has focus. On narrow screens the emoji, GIF
  /// and formatting buttons only show (in a row above the text) then.
  late bool _focused = _focus.hasFocus;

  final _textScroll = ScrollController();

  /// Set as a finger lands on the text, before [_swipeScrollsText] is asked.
  bool _textTouched = false;

  /// Whether a swipe down from where the finger just landed scrolls back
  /// through a text too long for the box, rather than hiding the keyboard.
  bool _swipeScrollsText() {
    final onText = _textTouched;
    _textTouched = false;
    if (!onText || !_textScroll.hasClients) return false;
    final position = _textScroll.position;
    return position.pixels > position.minScrollExtent;
  }

  /// Whether the emoji or GIF picker is open. It takes focus from the
  /// field, but the button row should stay put meanwhile.
  bool _pickerOpen = false;

  /// The composer box, so the wide-window picker popover can sit just
  /// above it, right-aligned.
  final _pickerLink = LayerLink();
  final _pickerAnchor = GlobalKey();

  /// Emoji matching the `:name` being typed, shown above the text.
  List<PickerItem> _suggestions = const [];

  /// The emoji picked by Left/Right (Enter and Tab insert it).
  int _emojiIndex = 0;

  /// The `:name` the emoji row was last built for.
  String? _emojiQuery;

  /// Whether the emoji row is for a plain word (no `:`). Then only Tab
  /// inserts; Enter sends and the arrow keys move the cursor as usual, so
  /// normal typing is never taken over.
  bool _wordMode = false;

  /// Where the plain word that Escape hid starts, so it stays hidden while
  /// that word is typed on.
  int? _dismissedWordAt;

  /// Plain-word suggestions wait for a short pause in typing, so a fast
  /// typist flowing through words never sees the row flash up and no
  /// lookup runs on those keystrokes. Restarted on each keystroke.
  Timer? _wordTimer;

  /// Where the word that the pause timer fired for starts. Once the row
  /// is up for a word, further letters update it straight away.
  int? _wordPausedAt;

  static const _wordPause = Duration(milliseconds: 350);

  /// Room members matching the `@name` being typed, shown above the text.
  List<MentionOption> _mentions = const [];

  /// The mention row picked by Up/Down (Enter and Tab insert it).
  int _mentionIndex = 0;

  /// The `@name` the mention list was last built for.
  String? _mentionQuery;

  /// The room whose full member list was requested, so it's asked once.
  Room? _membersRequested;

  /// Where the `:name` or `@name` being completed starts in the text.
  int _queryStart = 0;

  /// The query the user dismissed with Escape, so it stays dismissed.
  String? _dismissed;

  TextEditingController get _controller => widget.controller;

  /// Whether the clipboard holds an image, so the text field's menu can
  /// offer "Paste image". Checked when the field is focused or tapped.
  bool _clipboardHasImage = false;

  /// Whether the clipboard holds copied files, for "Paste files".
  bool _clipboardHasFiles = false;

  /// Stops the browser paste listener (web).
  late final VoidCallback _stopPasteListener;

  /// Stops listening for iOS keyboard pastes.
  late final VoidCallback _stopKeyboardPaste;

  @override
  void initState() {
    super.initState();
    _stopPasteListener = listenForPastedFiles(_onBrowserPaste);
    _stopKeyboardPaste = listenForKeyboardPaste(_onKeyboardPaste);
    _controller.addListener(_updateSuggestions);
    _controller.addListener(_updateEmpty);
    _focus.addListener(_onFocusChange);
    // Sort the emoji names now rather than on the first keystroke.
    if (EmojiPickerPrefs.suggestWithoutColon.value) warmWordEmojiIndex();
  }

  /// Whether the text is empty, which turns Up arrow into "edit last".
  late bool _empty = _controller.text.isEmpty;

  void _updateEmpty() {
    final empty = _controller.text.isEmpty;
    if (empty != _empty) setState(() => _empty = empty);
  }

  void _onFocusChange() {
    if (_focus.hasFocus) _checkClipboard();
    if (_focus.hasFocus != _focused) {
      setState(() => _focused = _focus.hasFocus);
    }
  }

  Future<void> _checkClipboard() async {
    final files = widget.onFiles != null && await clipboardHasFiles();
    final image =
        widget.onImage != null &&
        ClipboardImages.supported &&
        await ClipboardImages.hasImage();
    if (mounted &&
        (image != _clipboardHasImage || files != _clipboardHasFiles)) {
      setState(() {
        _clipboardHasImage = image;
        _clipboardHasFiles = files;
      });
    }
  }

  /// Files pasted in the browser: sent if this composer has focus.
  bool _onBrowserPaste(List<AttachmentSource> files) {
    final onFiles = widget.onFiles;
    if (onFiles == null || !_focus.hasFocus) return false;
    onFiles(files);
    return true;
  }

  /// An image or files pasted by iOS itself, such as from the keyboard's
  /// paste suggestion: [files] when iOS handed them over, otherwise read
  /// from the clipboard like Ctrl+V. Taken if this composer has focus.
  bool _onKeyboardPaste(List<AttachmentSource>? files) {
    if (!_focus.hasFocus) return false;
    if (files == null) {
      _pasteImage(evenWithText: true);
      return true;
    }
    final onFiles = widget.onFiles;
    if (onFiles != null) {
      onFiles(files);
      return true;
    }
    // A composer without attachments (editing) still takes a single image
    // when it sends images right away.
    final onImage = widget.onImage;
    if (onImage == null || files.length != 1) return false;
    final file = files.single;
    file.read().then((bytes) => onImage(bytes, file.name));
    return true;
  }

  /// Content the keyboard inserts (Android): a GIF or sticker, or an image
  /// or file tapped in the keyboard's clipboard bar (Gboard's "recently
  /// copied" chip). While the clipboard holds a copied image or file, it's
  /// taken as that paste and waits above the composer like other pastes;
  /// otherwise GIFs and stickers send right away as before.
  Future<void> _onContentInserted(KeyboardInsertedContent content) async {
    final data = content.data;
    if (data == null || data.isEmpty) {
      Logs().w('Keyboard content had no data (${content.mimeType})');
      return;
    }
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final mime = content.mimeType.toLowerCase();
    final onFiles = widget.onFiles;
    if (onFiles != null &&
        (!mime.startsWith('image/') || await clipboardHasFiles())) {
      final name = _insertedName(content.uri, mime, stamp);
      Logs().i('Keyboard content from the clipboard: $mime');
      await onFiles([AttachmentSource.bytes(name, data)]);
      return;
    }
    final onImage = widget.onImage;
    if (onImage == null || !mime.startsWith('image/')) return;
    final ext = switch (mime) {
      'image/gif' => 'gif',
      'image/png' => 'png',
      'image/webp' => 'webp',
      'image/jpeg' || 'image/jpg' => 'jpg',
      'image/bmp' => 'bmp',
      'image/tiff' => 'tiff',
      _ => 'img',
    };
    final kind = ext == 'gif' ? 'gif' : 'image';
    await onImage(data, '$kind-$stamp.$ext');
  }

  /// A file name for keyboard content: the URI's own name when it has one
  /// (Gboard's include the copied file's), else one from the type.
  static String _insertedName(String uri, String mime, int stamp) {
    final parsed = Uri.tryParse(uri);
    final candidates = <String>[
      if (parsed?.queryParameters['fileName'] case final String name) name,
      if (parsed != null && parsed.pathSegments.isNotEmpty)
        parsed.pathSegments.last,
    ];
    for (final candidate in candidates) {
      final base = p.basename(candidate);
      if (p.extension(base).length > 1 && !base.startsWith('.')) return base;
    }
    final ext = extensionFromMime(mime);
    final kind = mime.startsWith('image/') ? 'image' : 'file';
    return ext == null ? '$kind-$stamp' : '$kind-$stamp.$ext';
  }

  /// Sends the clipboard's files or image, or pastes a GIF link as text.
  /// False when the clipboard has neither, so ordinary text paste runs.
  Future<bool> _pasteImage({bool evenWithText = false}) async {
    final onFiles = widget.onFiles;
    if (onFiles != null) {
      final files = await readClipboardFiles();
      if (files.isNotEmpty) {
        await onFiles(files);
        return true;
      }
    }
    final onImage = widget.onImage;
    if (onImage == null) return false;
    final pasted = await ClipboardImages.read(evenWithText: evenWithText);
    switch (pasted) {
      case PastedImageFile(:final bytes, :final name):
        // A copied image gets the same preview as files when this
        // composer takes files; keyboard stickers still send right away.
        if (onFiles != null) {
          await onFiles([AttachmentSource.bytes(name, bytes)]);
        } else {
          await onImage(bytes, name);
        }
        return true;
      case PastedGifLink(:final url):
        _insertText(url);
        return true;
      case null:
        return false;
    }
  }

  void _insertText(String text) {
    final value = _controller.value;
    final sel = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    _controller.value = TextEditingValue(
      text: value.text.replaceRange(sel.start, sel.end, text),
      selection: TextSelection.collapsed(offset: sel.start + text.length),
    );
  }

  Widget _contextMenu(BuildContext context, EditableTextState state) {
    final files = _clipboardHasFiles && widget.onFiles != null;
    final image = _clipboardHasImage && widget.onImage != null;
    if (!files && !image) {
      return AdaptiveTextSelectionToolbar.editableText(
        editableTextState: state,
      );
    }
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: state.contextMenuAnchors,
      buttonItems: [
        ...state.contextMenuButtonItems,
        ContextMenuButtonItem(
          label: files ? 'Paste files' : 'Paste image',
          onPressed: () {
            state.hideToolbar();
            final messenger = ScaffoldMessenger.maybeOf(this.context);
            _pasteImage(evenWithText: true).then((ok) {
              if (!ok && mounted) {
                setState(() {
                  _clipboardHasImage = false;
                  _clipboardHasFiles = false;
                });
                messenger?.showSnackBar(
                  SnackBar(
                    content: Text(
                      files
                          ? 'No files on the clipboard'
                          : 'No image on the clipboard',
                    ),
                  ),
                );
              }
            });
          },
        ),
      ],
    );
  }

  @override
  void didUpdateWidget(MessageInput old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_updateSuggestions);
      old.controller.removeListener(_updateEmpty);
      widget.controller.addListener(_updateSuggestions);
      widget.controller.addListener(_updateEmpty);
    }
  }

  static const _insertableTypes = [
    ...kDefaultContentInsertionMimeTypes,
    'image/*',
    'video/*',
    'audio/*',
    'application/*',
  ];

  static final _queryPattern = RegExp(r'(?:^|\s)(:[-\w]{2,})$');
  static final _mentionPattern = RegExp(r'(?:^|\s)(@[^\s@]*)$');

  void _updateSuggestions() {
    final value = _controller.value;
    final sel = value.selection;
    var next = const <PickerItem>[];
    var mentions = const <MentionOption>[];
    String? mentionQuery;
    String? emojiQuery;
    var wordMode = false;
    final room = widget.room;
    if (sel.isValid && sel.isCollapsed) {
      final before = value.text.substring(0, sel.baseOffset);
      final query =
          _queryPattern.firstMatch(before)?.group(1) ??
          (room == null ? null : _mentionPattern.firstMatch(before)?.group(1));
      if (query != null && query != _dismissed) {
        _queryStart = sel.baseOffset - query.length;
        if (query.startsWith('@')) {
          _loadMembers(room!);
          mentionQuery = query;
          mentions = matchMentions(room, query.substring(1));
        } else {
          emojiQuery = query;
          next = _match(query.substring(1).toLowerCase(), room);
        }
      } else if (query == null) {
        _dismissed = null;
        final word = EmojiPickerPrefs.suggestWithoutColon.value
            ? wordBeforeCursor(value.text, sel.baseOffset)
            : null;
        if (word == null) {
          _dismissedWordAt = null;
          _wordPausedAt = null;
          _wordTimer?.cancel();
        } else if (word.start != _dismissedWordAt) {
          _dismissedWordAt = null;
          final showing = _wordMode && _suggestions.isNotEmpty;
          if (showing || _wordPausedAt == word.start) {
            next = matchWordEmoji(word.word, _customItems(room));
            if (next.isNotEmpty) {
              _queryStart = word.start;
              emojiQuery = word.word;
              wordMode = true;
            }
          } else {
            _wordPausedAt = null;
            _wordTimer?.cancel();
            _wordTimer = Timer(_wordPause, () {
              if (!mounted || !_focus.hasFocus) return;
              _wordPausedAt = word.start;
              _updateSuggestions();
            });
          }
        }
      }
    }
    if (next.isEmpty &&
        _suggestions.isEmpty &&
        mentions.isEmpty &&
        _mentions.isEmpty) {
      return;
    }
    setState(() {
      _suggestions = next;
      _wordMode = wordMode;
      if (emojiQuery != _emojiQuery) _emojiIndex = 0;
      _emojiQuery = emojiQuery;
      if (_emojiIndex >= next.length) _emojiIndex = 0;
      // A new query starts again from the best match.
      if (mentionQuery != _mentionQuery) _mentionIndex = 0;
      _mentionQuery = mentionQuery;
      _mentions = mentions;
      if (_mentionIndex >= mentions.length) _mentionIndex = 0;
    });
  }

  /// Big rooms load members lazily, so fetch them all the first time `@`
  /// is typed, then refresh the list.
  void _loadMembers(Room room) {
    if (_membersRequested == room || room.participantListComplete) return;
    _membersRequested = room;
    room.requestParticipants().then((_) {
      if (mounted) _updateSuggestions();
    }, onError: (Object e) => Logs().w('Could not load room members', e));
  }

  /// Replaces the `@name` being typed with [option]'s mention text.
  void _completeMention(MentionOption option) {
    final value = _controller.value;
    final end = value.selection.baseOffset;
    final text = '${option.insert} ';
    _controller.value = TextEditingValue(
      text: value.text.replaceRange(_queryStart, end, text),
      selection: TextSelection.collapsed(offset: _queryStart + text.length),
    );
    _focus.requestFocus();
  }

  void _moveMention(int delta) {
    if (_mentions.isEmpty) return;
    setState(() => _mentionIndex = (_mentionIndex + delta) % _mentions.length);
  }

  void _moveEmoji(int delta) {
    if (_suggestions.isEmpty) return;
    setState(() => _emojiIndex = (_emojiIndex + delta) % _suggestions.length);
  }

  /// Every custom emoji usable in [room].
  static List<PickerItem> _customItems(Room? room) => room == null
      ? const <PickerItem>[]
      : [for (final s in packSections(availablePacks(room))) ...s.items];

  /// Custom emoji first, then Unicode emoji, whose shortcode starts with
  /// [q] (or, failing that, contains it).
  static List<PickerItem> _match(String q, Room? room) {
    final custom = _customItems(room);
    final unicode = [for (final s in unicodeSections()) ...s.items];
    String name(PickerItem i) => i.label.replaceAll(':', '').toLowerCase();
    final seen = <String>{};
    final starts = [
      for (final i in [...custom, ...unicode])
        if (name(i).startsWith(q) && seen.add(i.key)) i,
    ];
    // Then by any word of the emoji's name ("thumb" finds 👍 :+1:).
    final words = q.replaceAll(RegExp(r'[_-]'), ' ');
    final contains = [
      for (final i in [...custom, ...unicode])
        if ((name(i).contains(q) || i.search.contains(words)) &&
            seen.add(i.key))
          i,
    ];
    return [...starts, ...contains].take(20).toList();
  }

  /// Replaces the `:name` being typed with [item].
  void _complete(PickerItem item) {
    final value = _controller.value;
    final end = value.selection.baseOffset;
    final text = '${item.insert ?? item.key} ';
    _controller.value = TextEditingValue(
      text: value.text.replaceRange(_queryStart, end, text),
      selection: TextSelection.collapsed(offset: _queryStart + text.length),
    );
    _focus.requestFocus();
    _recordCustomUse(item);
  }

  /// Custom emoji count as used when inserted, so the picker can put the
  /// recently used ones first.
  void _recordCustomUse(PickerItem item) {
    final client = widget.room?.client;
    if (client != null && item.image != null) {
      recordEmojiUse(client, item.key);
    }
  }

  /// Inserts [item] at the cursor (from the emoji button).
  void _insert(PickerItem item) {
    final value = _controller.value;
    final sel = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    final needsSpace =
        item.insert != null &&
        sel.start > 0 &&
        !RegExp(r'\s').hasMatch(value.text[sel.start - 1]);
    final text =
        '${needsSpace ? ' ' : ''}${item.insert ?? item.key}'
        '${item.insert != null ? ' ' : ''}';
    _controller.value = TextEditingValue(
      text: value.text.replaceRange(sel.start, sel.end, text),
      selection: TextSelection.collapsed(offset: sel.start + text.length),
    );
    _focus.requestFocus();
    _recordCustomUse(item);
  }

  bool get _usePopover =>
      MediaQuery.sizeOf(context).width >= composerPopoverMinWidth;

  /// Wide windows: one popover above the composer with GIF and emoji tabs.
  Future<void> _openPopover(ComposerPickerTab tab) async {
    final room = widget.room;
    if (room == null) return;
    final onGif = widget.onGif;
    setState(() => _pickerOpen = true);
    try {
      final pick = await showComposerPicker(
        context,
        link: _pickerLink,
        anchorKey: _pickerAnchor,
        client: room.client,
        packs: availablePacks(room),
        tab: tab,
        gifs: onGif != null,
      );
      if (!mounted) return;
      switch (pick) {
        case EmojiPick(:final item):
          _insert(item);
        case GifPick(:final gif):
          await onGif?.call(gif);
        case null:
          break;
      }
    } finally {
      if (mounted) {
        setState(() => _pickerOpen = false);
        _focus.requestFocus();
      }
    }
  }

  Future<void> _openEmojiPicker() async {
    final room = widget.room;
    if (room == null) return;
    if (_usePopover) return _openPopover(ComposerPickerTab.emoji);
    setState(() => _pickerOpen = true);
    final PickerItem? item;
    try {
      item = await showEmojiPicker(
        context,
        client: room.client,
        packs: availablePacks(room),
      );
    } finally {
      if (mounted) setState(() => _pickerOpen = false);
    }
    if (!mounted) return;
    if (item == null) {
      _focus.requestFocus();
      return;
    }
    _insert(item);
  }

  Future<void> _openGifPicker() async {
    final room = widget.room;
    final onGif = widget.onGif;
    if (room == null || onGif == null) return;
    if (_usePopover) return _openPopover(ComposerPickerTab.gifs);
    setState(() => _pickerOpen = true);
    try {
      final picked = await showGifPicker(context, client: room.client);
      if (!mounted) return;
      if (picked != null) await onGif(picked);
    } finally {
      if (mounted) {
        setState(() => _pickerOpen = false);
        _focus.requestFocus();
      }
    }
  }

  void _dismissSuggestions() {
    final value = _controller.value;
    if (_wordMode) {
      _dismissedWordAt = _queryStart;
    } else {
      _dismissed = value.text.substring(
        _queryStart,
        value.selection.baseOffset,
      );
    }
    setState(() {
      _suggestions = const [];
      _mentions = const [];
    });
  }

  static bool get _apple =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  static bool get _touchFirst =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void dispose() {
    _wordTimer?.cancel();
    _controller.removeListener(_updateSuggestions);
    _controller.removeListener(_updateEmpty);
    _focus.removeListener(_onFocusChange);
    _stopPasteListener();
    _stopKeyboardPaste();
    _ownFocus?.dispose();
    _textScroll.dispose();
    super.dispose();
  }

  void _format(MdFormat format) {
    if (format == MdFormat.link) {
      _insertLink();
      return;
    }
    _controller.value = applyFormat(_controller.value, format);
    _focus.requestFocus();
  }

  Future<void> _insertLink() async {
    final value = _controller.value;
    final sel = value.selection;
    final selected = sel.isValid ? sel.textInside(value.text) : '';
    final looksLikeUrl = bareUrlPattern.hasMatch(selected);
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _LinkDialog(
        label: looksLikeUrl ? '' : selected,
        url: looksLikeUrl ? selected : '',
      ),
    );
    if (result == null || !mounted) {
      _focus.requestFocus();
      return;
    }
    var url = result.$2.trim();
    if (!url.contains(':')) url = 'https://$url';
    _controller.value = insertLink(value, result.$1, url);
    _focus.requestFocus();
  }

  void _newline() {
    final value = _controller.value;
    final sel = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    _controller.value = TextEditingValue(
      text: value.text.replaceRange(sel.start, sel.end, '\n'),
      selection: TextSelection.collapsed(offset: sel.start + 1),
    );
  }

  Map<ShortcutActivator, VoidCallback> get _shortcuts => {
    for (final f in MdFormat.values)
      if (ShortcutAction.forFormat(f) case final action?)
        BoundShortcut(action): () => _format(f),
    if (_mentions.isNotEmpty) ...{
      // Up/Down pick a person, Tab (and Enter on desktop) inserts them,
      // Escape closes the list.
      const SingleActivator(LogicalKeyboardKey.arrowUp): () => _moveMention(-1),
      const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
          _moveMention(1),
      const SingleActivator(LogicalKeyboardKey.tab): () =>
          _completeMention(_mentions[_mentionIndex]),
      const SingleActivator(LogicalKeyboardKey.escape): _dismissSuggestions,
      if (!_touchFirst) ...{
        const SingleActivator(LogicalKeyboardKey.enter): () =>
            _completeMention(_mentions[_mentionIndex]),
        const SingleActivator(LogicalKeyboardKey.numpadEnter): () =>
            _completeMention(_mentions[_mentionIndex]),
      },
    } else if (_suggestions.isNotEmpty && _wordMode) ...{
      // A plain word: only Tab inserts the highlighted emoji and Escape
      // hides the row. Enter, Left and Right keep doing what they do.
      const SingleActivator(LogicalKeyboardKey.tab): () =>
          _complete(_suggestions[_emojiIndex]),
      const SingleActivator(LogicalKeyboardKey.escape): _dismissSuggestions,
    } else if (_suggestions.isNotEmpty) ...{
      // Left/Right pick an emoji, Tab (and Enter on desktop) inserts it,
      // Escape closes the row.
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _moveEmoji(-1),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () => _moveEmoji(1),
      const SingleActivator(LogicalKeyboardKey.tab): () =>
          _complete(_suggestions[_emojiIndex]),
      const SingleActivator(LogicalKeyboardKey.escape): _dismissSuggestions,
      if (!_touchFirst) ...{
        const SingleActivator(LogicalKeyboardKey.enter): () =>
            _complete(_suggestions[_emojiIndex]),
        const SingleActivator(LogicalKeyboardKey.numpadEnter): () =>
            _complete(_suggestions[_emojiIndex]),
      },
    } else if (widget.onEscape != null)
      const SingleActivator(LogicalKeyboardKey.escape): widget.onEscape!,
    if (widget.onAttach != null)
      const BoundShortcut(ShortcutAction.uploadFile): () =>
          widget.onAttach!(AttachmentKind.file),
    if (!_touchFirst &&
        _empty &&
        _mentions.isEmpty &&
        widget.onEditLast != null)
      const BoundShortcut(ShortcutAction.editLast): widget.onEditLast!,
    if (!_touchFirst &&
        (_suggestions.isEmpty || _wordMode) &&
        _mentions.isEmpty) ...{
      const SingleActivator(LogicalKeyboardKey.enter): widget.onSend,
      const SingleActivator(LogicalKeyboardKey.numpadEnter): widget.onSend,
      const SingleActivator(LogicalKeyboardKey.enter, shift: true): _newline,
    },
  };

  /// Ctrl/Cmd+V sends copied files or an image on the clipboard instead of
  /// pasting text.
  /// Always wrapped (with no actions when off), so turning image paste off
  /// while editing a message doesn't rebuild the field and drop its focus.
  Widget _withImagePaste(Widget field) => Actions(
    actions: {
      if ((widget.onImage != null && ClipboardImages.supported) ||
          (widget.onFiles != null && clipboardFilesSupported))
        PasteTextIntent: _ImagePasteAction(_pasteImage),
    },
    child: field,
  );

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final controller = _controller;
    if (controller is MarkdownEditingController) {
      final room = widget.room;
      controller
        ..mutedColor = c.muted
        ..codeBackground = c.rail
        ..linkColor = c.link
        ..emojiColor = c.highlight
        // Rebuilt on each keystroke, like the suggestion row's packs.
        ..emotePacks = room == null
            ? const {}
            : flatEmotePacks(availablePacks(room));
    }
    return LayoutBuilder(
      builder: (context, constraints) =>
          _buildComposer(context, c, controller, constraints.maxWidth),
    );
  }

  /// Below this width (phones, narrow windows) the emoji, GIF and
  /// formatting buttons move to a row above the text that only shows while
  /// the text field has focus, so the field gets the full width.
  static const _compactWidth = 600.0;

  Widget _buildComposer(
    BuildContext context,
    DampColors c,
    TextEditingController controller,
    double width,
  ) {
    final compact = width < _compactWidth;
    final showTools = !compact || _focused || _pickerOpen;
    final tools = <Widget>[
      if (widget.room != null)
        TextFieldTapRegion(
          child: IconButton(
            tooltip: 'Emoji',
            icon: Icon(Icons.emoji_emotions_outlined, color: c.muted),
            onPressed: _openEmojiPicker,
          ),
        ),
      if (widget.room != null && widget.onGif != null)
        TextFieldTapRegion(
          child: IconButton(
            tooltip: 'GIF',
            icon: Icon(Icons.gif_box_outlined, color: c.muted),
            onPressed: _openGifPicker,
          ),
        ),
      TextFieldTapRegion(
        child: IconButton(
          tooltip: _toolbar ? 'Hide formatting' : 'Formatting',
          isSelected: _toolbar,
          icon: Icon(Icons.text_format, color: _toolbar ? c.accent : c.muted),
          onPressed: () {
            setState(() => _toolbar = !_toolbar);
            _focus.requestFocus();
          },
        ),
      ),
    ];
    return SwipeDownDismissesKeyboard(
      blocked: _swipeScrollsText,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: CompositedTransformTarget(
            link: _pickerLink,
            // The whole composer counts as the text field, so tapping any of
            // it (the reply bar, the attach button) keeps the keyboard up.
            child: TextFieldTapRegion(
              child: Container(
                key: _pickerAnchor,
                decoration: BoxDecoration(
                  color: c.input,
                  borderRadius: BorderRadius.circular(
                    DampStyle.of(context).scaled(10),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The reply / edit bar slides open and closed rather than
                    // popping in, so the messages above move smoothly.
                    AnimatedSize(
                      duration: Motion.of(context, Motion.quick),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.bottomCenter,
                      child: AnimatedSwitcher(
                        duration: Motion.of(context, Motion.quick),
                        child:
                            widget.header ??
                            const SizedBox(width: double.infinity),
                      ),
                    ),
                    if (widget.attachments case final pending?)
                      TextFieldTapRegion(
                        child: ExcludeFocus(
                          child: PendingAttachmentStrip(
                            pending: pending,
                            onAddMore: widget.onAttach == null
                                ? null
                                : () => widget.onAttach!(AttachmentKind.file),
                          ),
                        ),
                      ),
                    if (_mentions.isNotEmpty && widget.room != null)
                      TextFieldTapRegion(
                        child: ExcludeFocus(
                          child: MentionSuggestions(
                            items: _mentions,
                            selected: _mentionIndex,
                            client: widget.room!.client,
                            onPick: _completeMention,
                          ),
                        ),
                      ),
                    if (_suggestions.isNotEmpty)
                      TextFieldTapRegion(
                        child: ExcludeFocus(
                          child: _EmojiSuggestions(
                            items: _suggestions,
                            selected: _emojiIndex,
                            tabHint: _wordMode && !_touchFirst,
                            client: widget.room?.client,
                            onPick: _complete,
                          ),
                        ),
                      ),
                    if (compact)
                      AnimatedSize(
                        duration: const Duration(milliseconds: 120),
                        alignment: Alignment.bottomCenter,
                        child: showTools
                            ? TextFieldTapRegion(
                                child: ExcludeFocus(
                                  child: Padding(
                                    padding: const EdgeInsets.only(
                                      left: 4,
                                      top: 2,
                                    ),
                                    child: Row(children: tools),
                                  ),
                                ),
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                    if (_toolbar && showTools)
                      // Counts as part of the text field, so tapping a button
                      // doesn't take focus (and the keyboard) away from it.
                      // ExcludeFocus keeps focus (and the selection) in the field.
                      TextFieldTapRegion(
                        child: ExcludeFocus(
                          child: _FormatToolbar(
                            apple: _apple,
                            onFormat: _format,
                          ),
                        ),
                      ),
                    Padding(
                      padding: EdgeInsets.only(
                        left: widget.onAttach == null ? 16 : 4,
                        right: 4,
                      ),
                      child: Row(
                        children: [
                          if (widget.onAttach != null)
                            ListenableBuilder(
                              listenable: Listenable.merge([
                                controller,
                                ?widget.attachments,
                              ]),
                              builder: (context, _) {
                                final draft =
                                    !widget.editing &&
                                    (widget.replying ||
                                        controller.text.trim().isNotEmpty ||
                                        (widget.attachments?.isNotEmpty ??
                                            false));
                                return _AttachButton(
                                  onAttach: widget.onAttach!,
                                  onPoll: widget.onPoll,
                                  onList: widget.onList,
                                  onDiscard: draft
                                      ? widget.onDiscardDraft
                                      : null,
                                );
                              },
                            ),
                          // Keyed, so the field (and its focus) survives the
                          // buttons around it coming and going while editing.
                          Expanded(
                            key: const ValueKey('composer-text'),
                            child: CallbackShortcuts(
                              bindings: _shortcuts,
                              child: _withImagePaste(
                                Listener(
                                  onPointerDown: (_) => _textTouched = true,
                                  child: TextField(
                                    contentInsertionConfiguration:
                                        widget.onImage == null &&
                                            widget.onFiles == null
                                        ? null
                                        : ContentInsertionConfiguration(
                                            onContentInserted:
                                                _onContentInserted,
                                            // Files too, so a keyboard's clipboard
                                            // bar can hand over a copied video,
                                            // PDF or other file. No text types.
                                            allowedMimeTypes: _insertableTypes,
                                          ),
                                    contextMenuBuilder: _contextMenu,
                                    onTap: _checkClipboard,
                                    controller: controller,
                                    scrollController: _textScroll,
                                    focusNode: _focus,
                                    minLines: 1,
                                    maxLines: 8,
                                    keyboardType: TextInputType.multiline,
                                    textInputAction: TextInputAction.newline,
                                    textCapitalization:
                                        TextCapitalization.sentences,
                                    style: TextStyle(
                                      color: c.text,
                                      fontSize: 15,
                                    ),
                                    cursorColor: c.accent,
                                    decoration: InputDecoration(
                                      hintText: widget.hint,
                                      hintStyle: TextStyle(color: c.muted),
                                      border: InputBorder.none,
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            vertical: 13,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (!compact) ...tools,
                          TextFieldTapRegion(
                            child: IconButton(
                              tooltip: widget.editing ? 'Save edit' : 'Send',
                              icon: Icon(
                                widget.editing
                                    ? Icons.check
                                    : Icons.send_rounded,
                                color: widget.editing ? c.accent : c.muted,
                              ),
                              onPressed: widget.onSend,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Emoji matching what's being typed after a colon. Tap one, or pick one
/// with Left/Right and press Enter or Tab.
class _EmojiSuggestions extends StatefulWidget {
  final List<PickerItem> items;
  final int selected;
  final Client? client;
  final ValueChanged<PickerItem> onPick;

  /// Shows "Tab" at the end of the row, for suggestions on a plain word,
  /// where Tab is the only key that inserts.
  final bool tabHint;

  const _EmojiSuggestions({
    required this.items,
    required this.selected,
    this.tabHint = false,
    required this.client,
    required this.onPick,
  });

  @override
  State<_EmojiSuggestions> createState() => _EmojiSuggestionsState();
}

class _EmojiSuggestionsState extends State<_EmojiSuggestions> {
  final _scroll = ScrollController();

  /// The selected chip, so it can be scrolled into view.
  final _selectedKey = GlobalKey();

  @override
  void didUpdateWidget(_EmojiSuggestions old) {
    super.didUpdateWidget(old);
    if (old.selected == widget.selected) return;
    if (widget.selected == 0) {
      // Wrapped round (or a new query): back to the start.
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return;
    }
    // Chips vary in width, so scroll to the chip after layout. The next
    // chip along is always built (the list builds a bit past its edge).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _selectedKey.currentContext;
      if (ctx != null && ctx.mounted) {
        Scrollable.ensureVisible(
          ctx,
          alignmentPolicy: widget.selected > old.selected
              ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
              : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        );
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final items = widget.items;
    final client = widget.client;
    return Container(
      height: 44,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.selected)),
      ),
      child: Row(
        children: [
          Expanded(child: _list(c, items, client)),
          if (widget.tabHint)
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  border: Border.all(color: c.selected),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'Tab',
                  style: TextStyle(color: c.muted, fontSize: 11),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _list(DampColors c, List<PickerItem> items, Client? client) =>
      ListView.separated(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 2),
        itemBuilder: (context, i) {
          final item = items[i];
          final image = item.image;
          final selected = i == widget.selected;
          return Tooltip(
            key: selected ? _selectedKey : null,
            message: item.label,
            waitDuration: const Duration(milliseconds: 400),
            child: HoverInk(
              borderRadius: BorderRadius.circular(6),
              onTap: () => widget.onPick(item),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: selected
                    ? BoxDecoration(
                        color: c.selected,
                        borderRadius: BorderRadius.circular(6),
                      )
                    : null,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (image != null && client != null)
                      InlineMxcImage(
                        client: client,
                        mxc: image,
                        height: 22,
                        alt: item.label,
                      )
                    else
                      Text(item.key, style: const TextStyle(fontSize: 20)),
                    const SizedBox(width: 6),
                    Text(
                      item.label,
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
}

/// A scrollable row of formatting buttons above the text.
class _FormatToolbar extends StatelessWidget {
  final bool apple;
  final void Function(MdFormat) onFormat;

  const _FormatToolbar({required this.apple, required this.onFormat});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    Widget button(MdFormat f) {
      final action = ShortcutAction.forFormat(f);
      var shortcut = action == null ? null : shortcutLabel(action);
      // Without a selection, Ctrl/⌘+K opens the quick switcher.
      if (shortcut != null && f == MdFormat.link) {
        shortcut = '$shortcut with text selected';
      }
      return IconButton(
        tooltip: shortcut == null ? f.label : '${f.label} ($shortcut)',
        visualDensity: VisualDensity.compact,
        iconSize: 20,
        color: c.muted,
        onPressed: () => onFormat(f),
        icon: Icon(f.icon),
      );
    }

    Widget divider() => Container(
      width: 1,
      height: 20,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: c.selected,
    );

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.selected)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final f in [
              MdFormat.bold,
              MdFormat.italic,
              MdFormat.underline,
              MdFormat.strike,
            ])
              button(f),
            divider(),
            for (final f in [MdFormat.link, MdFormat.code, MdFormat.spoiler])
              button(f),
            divider(),
            for (final f in [
              MdFormat.quote,
              MdFormat.codeBlock,
              MdFormat.bullets,
              MdFormat.numbers,
            ])
              button(f),
          ],
        ),
      ),
    );
  }
}

/// Asks for a link's text and address.
class _LinkDialog extends StatefulWidget {
  final String label;
  final String url;

  const _LinkDialog({required this.label, required this.url});

  @override
  State<_LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<_LinkDialog> {
  late final _label = TextEditingController(text: widget.label);
  late final _url = TextEditingController(text: widget.url);

  @override
  void dispose() {
    _label.dispose();
    _url.dispose();
    super.dispose();
  }

  void _submit() {
    if (_url.text.trim().isEmpty) return;
    Navigator.pop(context, (_label.text, _url.text));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add a link'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _label,
              autofocus: widget.label.isEmpty,
              decoration: const InputDecoration(labelText: 'Text'),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _url,
              autofocus: widget.label.isNotEmpty,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Link',
                hintText: 'https://',
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add link')),
      ],
    );
  }
}

/// The round "+" at the left of the composer, like Discord's.
class _AttachButton extends StatelessWidget {
  final void Function(AttachmentKind kind) onAttach;
  final VoidCallback? onPoll;
  final VoidCallback? onList;
  final VoidCallback? onDiscard;

  const _AttachButton({
    required this.onAttach,
    this.onPoll,
    this.onList,
    this.onDiscard,
  });

  static const _poll = 'poll';
  static const _list = 'list';
  static const _discard = 'discard';

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return PopupMenuButton<Object>(
      tooltip: 'Attach',
      onSelected: (v) => switch (v) {
        final AttachmentKind kind => onAttach(kind),
        _poll => onPoll?.call(),
        _list => onList?.call(),
        _discard => onDiscard?.call(),
        _ => null,
      },
      position: PopupMenuPosition.over,
      // Opens upwards, above the button: 48 per item.
      offset: Offset(
        0,
        -14.0 -
            48 *
                (2 +
                    (onPoll == null ? 0 : 1) +
                    (onList == null ? 0 : 1) +
                    (onDiscard == null ? 0 : 1)),
      ),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: AttachmentKind.media,
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.photo_library_outlined),
            title: Text('Photo or video'),
          ),
        ),
        PopupMenuItem(
          value: AttachmentKind.file,
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.attach_file),
            title: Text('File'),
          ),
        ),
        if (onPoll != null)
          const PopupMenuItem(
            value: _poll,
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.poll_outlined),
              title: Text('Poll'),
            ),
          ),
        if (onList != null)
          const PopupMenuItem(
            value: _list,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              mouseCursor: MouseCursor.defer,
              leading: Icon(Icons.checklist),
              title: Text('List'),
            ),
          ),
        if (onDiscard != null)
          PopupMenuItem(
            value: _discard,
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.delete_outline, color: c.danger),
              title: Text('Discard draft', style: TextStyle(color: c.danger)),
            ),
          ),
      ],
      child: ClickCursor(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(color: c.muted, shape: BoxShape.circle),
            child: Icon(Icons.add, size: 18, color: c.input),
          ),
        ),
      ),
    );
  }
}

/// Overrides the text field's paste: if the clipboard holds an image it's
/// sent, otherwise the field pastes text as usual.
class _ImagePasteAction extends ContextAction<PasteTextIntent> {
  final Future<bool> Function() pasteImage;

  _ImagePasteAction(this.pasteImage);

  @override
  void invoke(PasteTextIntent intent, [BuildContext? context]) {
    // Only set while this runs, so keep it for after the clipboard check.
    final fallback = callingAction;
    pasteImage().then((handled) {
      if (handled) return;
      if (context != null && !context.mounted) return;
      if (fallback is ContextAction<PasteTextIntent>) {
        fallback.invoke(intent, context);
      } else {
        fallback?.invoke(intent);
      }
    });
  }
}
