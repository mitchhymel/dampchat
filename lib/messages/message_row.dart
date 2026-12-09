import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';

import 'polls.dart';

import '../emotes/big_emoji.dart';
import '../encryption/encryption_page.dart';
import '../formatting/formatted_body.dart';
import '../formatting/links.dart';
import '../media/gif_links.dart';
import '../media/link_preview_card.dart';
import '../media/link_previews.dart';
import '../media/linked_gif.dart';
import '../media/media_info.dart';
import '../media/message_media.dart';
import '../media/music_card.dart';
import '../media/music_links.dart';
import '../media/post_embed_card.dart';
import '../media/post_embeds.dart';
import '../media/youtube_card.dart';
import '../media/youtube_links.dart';
import '../rooms/member_colors.dart';
import '../settings/appearance_settings.dart';
import '../settings/media_settings.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'failed_message.dart';
import 'message_actions_sheet.dart';
import 'message_editing.dart';
import 'message_text.dart';
import 'quick_reaction.dart';
import 'reactions.dart';
import 'threads.dart';
import 'user_sheet.dart';
import '../widgets/hover_ink.dart';

/// What the messages in a list can do, supplied by the room or thread view
/// that shows them.
class MessageListScope {
  final Timeline timeline;

  /// Starts a reply to a message in the composer.
  final ValueChanged<Event> onReply;

  /// Opens a message's thread, starting one if it has none. Null inside a
  /// thread, where messages can't start threads of their own.
  final void Function(Event root)? onOpenThread;

  /// Scrolls to a message (from a reply quote).
  final ValueChanged<String> onJumpTo;

  /// Puts a mention of a user in the composer. Null hides "Mention" in the
  /// profile sheet.
  final ValueChanged<User>? onMention;

  /// Opens a room, e.g. a direct chat started from the profile sheet. Null
  /// hides "Send message" there.
  final ValueChanged<String>? onOpenRoom;

  /// Puts one of the user's own messages in the composer to edit. Null
  /// hides "Edit".
  final ValueChanged<Event>? onEdit;

  const MessageListScope({
    required this.timeline,
    required this.onReply,
    required this.onOpenThread,
    required this.onJumpTo,
    this.onMention,
    this.onOpenRoom,
    this.onEdit,
  });

  /// Whether "Edit" is offered for [event].
  bool canEdit(Event event) => onEdit != null && canEditMessage(event);

  /// Opens the profile sheet of a message's sender.
  void showSender(BuildContext context, Event event) => showUserSheet(
    context,
    room: event.room,
    userId: event.senderId,
    timeline: timeline,
    onMention: onMention,
    onOpenRoom: onOpenRoom,
  );

  bool get inThread => onOpenThread == null;
}

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Phones and tablets: long press opens the actions sheet and text isn't
/// selectable (Copy text is in the sheet instead).
bool get touchFirst =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// Whether [event] can be the root of a new thread: the spec doesn't allow
/// threads off events that already relate to another one.
bool canStartThread(Event event) =>
    event.relationshipType == null &&
    event.status.isSent &&
    event.type != EventTypes.Encrypted;

/// One message. The first in a group shows avatar, name and time; the rest
/// line up under it and reveal their time on hover. Below the text come
/// reactions and, on thread roots, a summary of the thread. With [card] set
/// (Settings › Appearance › Cards) the message sits in its own rounded card.
class MessageRow extends StatefulWidget {
  final Event event;
  final bool showHeader;
  final MessageListScope scope;

  /// Briefly tinted after jumping to it.
  final bool highlighted;

  /// Wrap the message in a card of its own instead of a flat row.
  final bool card;

  const MessageRow({
    required this.event,
    required this.showHeader,
    required this.scope,
    this.highlighted = false,
    this.card = false,
    super.key,
  });

  @override
  State<MessageRow> createState() => _MessageRowState();
}

class _MessageRowState extends State<MessageRow> {
  bool _hover = false;

  /// The pointer is over the hover toolbar. The toolbar is drawn in the
  /// overlay, so the message above can't paint over it; that puts it
  /// outside this row's MouseRegion, so moving onto it keeps it up.
  bool _toolbarHover = false;
  final _toolbarLink = LayerLink();
  final _toolbarPortal = OverlayPortalController();

  String _headerTime(BuildContext context, DateTime ts) {
    final time = TimeOfDay.fromDateTime(ts).format(context);
    final now = DateTime.now();
    if (sameDay(ts, now)) return 'Today at $time';
    if (sameDay(ts, now.subtract(const Duration(days: 1)))) {
      return 'Yesterday at $time';
    }
    return '${MaterialLocalizations.of(context).formatCompactDate(ts)} $time';
  }

  /// Where and when the current pointer went down, and where and when the
  /// last tap ended: double taps are spotted from raw pointer events, so
  /// they work over selectable text too and single taps (links, spoilers)
  /// aren't held back waiting for a possible second tap.
  (Offset, Duration)? _tapDown;
  (Offset, Duration)? _lastTap;

  static const _tapSlop = 18.0;
  static const _doubleTapTimeout = Duration(milliseconds: 350);

  void _onPointerUp(PointerUpEvent e) {
    final down = _tapDown;
    _tapDown = null;
    if (down == null) return;
    final isTap =
        (e.position - down.$1).distance < _tapSlop &&
        e.timeStamp - down.$2 < const Duration(milliseconds: 300);
    if (!isTap) {
      _lastTap = null;
      return;
    }
    final last = _lastTap;
    if (last != null &&
        (e.position - last.$1).distance < _tapSlop * 2 &&
        e.timeStamp - last.$2 < _doubleTapTimeout) {
      _lastTap = null;
      _quickReact();
    } else {
      _lastTap = (e.position, e.timeStamp);
    }
  }

  /// Double tap: react with the user's chosen reaction (Settings ›
  /// Reactions). Adds it only; tapping the chip takes it back.
  void _quickReact() {
    final event = widget.event;
    if (!event.status.isSent || !event.room.canSendEvent(EventTypes.Reaction)) {
      return;
    }
    final quick = QuickReaction.of(event.room.client);
    if (!quick.enabled) return;
    toggleReaction(
      context,
      event,
      widget.scope.timeline,
      quick.key,
      shortcode: quick.shortcode,
      addOnly: true,
    );
  }

  /// Makes [child] (the sender's avatar or name) open their profile sheet.
  Widget _openSender(Widget child) => MouseRegion(
    cursor: SystemMouseCursors.click,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => widget.scope.showSender(context, widget.event),
      child: child,
    ),
  );

  void _openActions() {
    final event = widget.event;
    if (event.status.isError) {
      showFailedMessageActions(context, event);
      return;
    }
    if (!event.status.isSent) return;
    showMessageActions(context, event, widget.scope);
  }

  bool _isGifOnly(Event display) {
    if (!MediaPrefs.of(display.room.client).inlineGifs) return false;
    final plain = copyableText(display);
    if (plain == null) return false;
    return gifLinksIn(plain).length == 1 &&
        plain.replaceFirst(bareUrlPattern, '').trim().isEmpty;
  }

  static const _cardAvatar = 36.0;

  /// The space the name line takes in Cards style. A text card starts a
  /// few pixels above the avatar's bottom, so the avatar overlaps its top
  /// left corner, but the card's own top padding keeps the text clear of
  /// it. Media and lone GIFs start below the avatar instead.
  static const _cardOverlap = 5.0;

  /// Width of the chat-coloured ring around the avatar in Cards style.
  static const _cardRing = 2.0;

  /// Cards style: no avatar column. Name and time sit next to the avatar,
  /// and the message takes [AppearancePrefs.cardWidth] of the width underneath, the avatar
  /// overlapping the top corner of its card. Other people's messages sit on
  /// the left with the avatar at the card's top left; the user's own sit
  /// on the right, mirrored, with the avatar at the top right.
  Widget _cardContent(
    BuildContext context, {
    required Event event,
    required String name,
    required Uri? avatarUrl,
    required String? replyId,
    required Widget header,
    required Widget body,
    required List<Widget> trailing,
    required bool overlapCard,
    required ThreadInfo? thread,
    required bool own,
  }) {
    final c = DampColors.of(context);
    final side = own ? Alignment.centerRight : Alignment.centerLeft;
    Widget toSide(Widget child) => Align(alignment: side, child: child);
    final scope = widget.scope;
    final showHeader = widget.showHeader;
    // Card text sits 7px below the card's top (its padding), which is more
    // than the avatar plus its ring reach into the card.
    final headerHeight = overlapCard
        ? _cardAvatar - _cardOverlap
        : _cardAvatar + _cardRing + 4;
    final column = Column(
      crossAxisAlignment: own
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (showHeader)
          SizedBox(
            height: headerHeight,
            child: Padding(
              padding: own
                  ? const EdgeInsets.only(right: _cardAvatar + 8)
                  : const EdgeInsets.only(left: _cardAvatar + 8),
              child: Align(
                alignment: side,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: header,
                ),
              ),
            ),
          ),
        // The hover toolbar hangs off this row's top corner, next to the card.
        CompositedTransformTarget(
          link: _toolbarLink,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: body),
              ...trailing,
            ],
          ),
        ),
        toSide(ReactionRow(event: event, timeline: scope.timeline)),
        if (thread != null && thread.count > 0)
          ThreadSummary(
            root: event,
            info: thread,
            onTap: () => scope.onOpenThread?.call(event),
          ),
      ],
    );
    final message = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (replyId != null)
          Padding(
            padding: own
                ? const EdgeInsets.only(bottom: 4)
                : const EdgeInsets.only(left: 20, bottom: 4),
            child: toSide(
              ReplyQuote(
                replyId: replyId,
                timeline: scope.timeline,
                onTap: scope.onJumpTo,
              ),
            ),
          ),
        if (!showHeader)
          column
        else
          Stack(
            clipBehavior: Clip.none,
            children: [
              column,
              // Painted after the card so it sits on top, ringed in the
              // chat background so the overlap reads cleanly.
              Positioned(
                left: own ? null : -_cardRing,
                right: own ? -_cardRing : null,
                top: -_cardRing,
                child: Container(
                  padding: const EdgeInsets.all(_cardRing),
                  decoration: BoxDecoration(
                    color: c.chat,
                    shape: BoxShape.circle,
                  ),
                  child: _openSender(
                    MxcAvatar(
                      client: event.room.client,
                      mxc: avatarUrl,
                      name: name,
                      size: _cardAvatar,
                    ),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
    return ValueListenableBuilder<double>(
      valueListenable: AppearancePrefs.cardWidth,
      child: message,
      builder: (context, cardWidth, message) => LayoutBuilder(
        builder: (context, constraints) {
          // Room beside the card for the hover toolbar? Read when the
          // toolbar is shown, which is always after this layout.
          _toolbarBesideCard =
              constraints.maxWidth * (1 - cardWidth) >= _toolbarRoom;
          return Align(
            alignment: side,
            child: FractionallySizedBox(widthFactor: cardWidth, child: message),
          );
        },
      ),
    );
  }

  /// Width the hover toolbar needs beside a card, with a small gap.
  static const _toolbarRoom = 200.0;

  /// Set while laying out a card: whether the space beside it fits the
  /// hover toolbar.
  bool _toolbarBesideCard = true;

  /// The hover toolbar, above everything else in the list.
  ///
  /// Flat style: at the row's top right (a little above it for a follow-up
  /// message).
  ///
  /// Cards style: right next to the card, level with its top, in the space
  /// the card leaves free: after the card for other people's messages
  /// (left-aligned), before it for the user's own ([own], right-aligned).
  /// If the window is too narrow for that, it sits just above the card's
  /// top corner on that side instead, clear of the text.
  Widget _toolbarOverlay(
    bool startsGroup, {
    bool card = false,
    bool own = false,
  }) {
    final Alignment target;
    final Alignment follower;
    final Offset offset;
    if (!card) {
      target = Alignment.topRight;
      follower = Alignment.topRight;
      offset = Offset(-16, startsGroup ? 0 : -14);
    } else if (_toolbarBesideCard) {
      target = own ? Alignment.topLeft : Alignment.topRight;
      follower = own ? Alignment.topRight : Alignment.topLeft;
      offset = Offset(own ? -6 : 6, 0);
    } else {
      target = own ? Alignment.topLeft : Alignment.topRight;
      follower = own ? Alignment.bottomLeft : Alignment.bottomRight;
      offset = Offset(own ? 8 : -8, 6);
    }
    return Positioned(
      left: 0,
      top: 0,
      child: CompositedTransformFollower(
        link: _toolbarLink,
        targetAnchor: target,
        followerAnchor: follower,
        offset: offset,
        child: MouseRegion(
          onEnter: (_) => setState(() => _toolbarHover = true),
          onExit: (_) => setState(() => _toolbarHover = false),
          child: _HoverToolbar(
            event: widget.event,
            scope: widget.scope,
            onMore: _openActions,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final scope = widget.scope;
    final timeline = scope.timeline;
    final event = widget.event;
    // The latest edit's content, under the original event's id.
    final display = event.getDisplayEvent(timeline);
    final sender = event.senderFromMemoryOrFallback;
    final name = sender.calcDisplayname();
    final ts = event.originServerTs;
    final pinned = event.room.pinnedEventIds.contains(event.eventId);
    final replyId = event.inReplyToEventId(includingFallback: false);
    final thread = scope.inThread ? null : threadInfo(event, timeline);

    final startsGroup = widget.showHeader || replyId != null;
    final card = widget.card;
    final media = isMediaEvent(display);
    // Cards style puts the user's own messages on the right.
    final own = card && event.senderId == event.room.client.userID;
    final memberColor = card && AppearancePrefs.tintCards.value
        ? MemberColors.colorFor(event.room, event.senderId)
        : null;

    // Pinned / edited / failed markers after the text.
    final trailing = <Widget>[
      if (pinned && !widget.showHeader)
        Tooltip(
          message: 'Pinned',
          child: Icon(Icons.push_pin, size: 13, color: c.muted),
        ),
      if (latestEdit(event, timeline) case final edit?)
        Tooltip(
          message: 'Edited ${_editedTime(context, edit.originServerTs)}',
          child: Padding(
            padding: const EdgeInsets.only(left: 4, top: 3),
            child: Text(
              '(edited)',
              style: TextStyle(color: c.muted, fontSize: 11),
            ),
          ),
        ),
      // Attachments show upload progress instead.
      if (event.status.isSending && !media)
        Tooltip(
          message: 'Sending…',
          child: Padding(
            padding: const EdgeInsets.only(left: 4, top: 2),
            child: Icon(Icons.schedule, size: 14, color: c.muted),
          ),
        ),
      if (event.status.isError)
        Tooltip(
          message: 'Not sent: tap for options',
          child: InkWell(
            mouseCursor: clickCursor,
            customBorder: const CircleBorder(),
            onTap: () => showFailedMessageActions(context, event),
            child: Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Icon(Icons.error_outline, size: 18, color: c.danger),
            ),
          ),
        ),
    ];

    // Cards style: only the text (or a media caption) goes in the card.
    // Avatar, name, media,
    // GIFs, link previews, reactions and threads stay outside it. No time
    // appears on hover: adding it inside the card reflowed the text.
    Widget inCard(Widget text) => _MessageCard(
      hover: _hover,
      highlighted: widget.highlighted,
      tint: memberColor,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: text),
          ...trailing,
        ],
      ),
    );
    final textInCard = card && !media;
    // A caption sent with an image, video or file goes in a card too.
    final captionInCard =
        card &&
        media &&
        display.type != EventTypes.Encrypted &&
        display.mediaCaption != null;
    // A message that's just a GIF link shows the GIF alone, with no card.
    final gifOnly = textInCard && _isGifOnly(display);
    // Nothing but a few emoji: shown big with no card, like a sticker.
    final bigEmoji =
        textInCard &&
        display.type != EventTypes.Encrypted &&
        bigEmojiParts(display) != null;

    final body = isPollStart(display)
        ? Align(
            alignment: own ? Alignment.centerRight : Alignment.centerLeft,
            child: PollCard(event: display, timeline: timeline),
          )
        : display.type == EventTypes.Encrypted
        ? (card
              ? inCard(UndecryptableBody(event: display))
              : UndecryptableBody(event: display))
        : media
        ? Align(
            alignment: own ? Alignment.centerRight : Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: MessageMedia(
                event: display,
                selectable: !touchFirst,
                // Cards style puts a caption in a card, like a text
                // message, with the media under it.
                wrapCaption: card ? inCard : null,
                alignEnd: own,
              ),
            ),
          )
        : bigEmoji
        ? Align(
            alignment: own ? Alignment.centerRight : Alignment.centerLeft,
            child: FormattedBody(event: display, selectable: false),
          )
        : TextWithGifs(
            event: display,
            wrapText: card ? inCard : null,
            alignEnd: own,
          );

    // Always set a colour: switching between a colour and null adds or
    // removes a widget, which would rebuild the message (losing revealed
    // spoilers, playing videos and in-progress taps). With cards, the card
    // shows hover and the jump highlight instead, except on media.
    final background = widget.highlighted && (!card || media || bigEmoji)
        ? c.accent.withValues(alpha: 0.14)
        : _hover && !card
        ? c.hover.withValues(alpha: 0.6)
        : c.hover.withValues(alpha: 0);
    final padding = card
        // A gap between cards in a group, a bigger one between groups.
        ? EdgeInsets.fromLTRB(16, startsGroup ? 12 : 2, 16, 2)
        : EdgeInsets.fromLTRB(16, startsGroup ? 12 : 1, 16, 1);

    final senderName = Flexible(
      child: _openSender(
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: nameColor(context, event.room, event.senderId, name),
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
      ),
    );
    final time = Text(
      _headerTime(context, ts),
      style: TextStyle(color: c.muted, fontSize: 12),
    );
    final pin = Tooltip(
      message: 'Pinned',
      child: Icon(Icons.push_pin, size: 13, color: c.muted),
    );
    // Own messages sit on the right with the avatar at the top right, so the
    // header is mirrored too: pin, time, then the name next to the avatar.
    final header = Row(
      mainAxisAlignment: own ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: own
          ? [
              if (pinned) ...[pin, const SizedBox(width: 6)],
              time,
              const SizedBox(width: 8),
              senderName,
            ]
          : [
              senderName,
              const SizedBox(width: 8),
              time,
              if (pinned) ...[const SizedBox(width: 6), pin],
            ],
    );

    final content = card
        ? _cardContent(
            context,
            event: event,
            name: name,
            avatarUrl: sender.avatarUrl,
            replyId: replyId,
            header: header,
            body: body,
            trailing: (textInCard && !bigEmoji) || captionInCard
                ? const []
                : trailing,
            overlapCard: (textInCard && !gifOnly && !bigEmoji) || captionInCard,
            thread: thread,
            own: own,
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (replyId != null)
                Padding(
                  padding: const EdgeInsets.only(left: 20, bottom: 2),
                  child: ReplyQuote(
                    replyId: replyId,
                    timeline: timeline,
                    onTap: scope.onJumpTo,
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 56,
                    child: widget.showHeader
                        ? Align(
                            alignment: Alignment.topLeft,
                            child: _openSender(
                              MxcAvatar(
                                client: event.room.client,
                                mxc: sender.avatarUrl,
                                name: name,
                                size: 40,
                              ),
                            ),
                          )
                        : _hover
                        ? Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              TimeOfDay.fromDateTime(ts).format(context),
                              style: TextStyle(color: c.muted, fontSize: 10.5),
                            ),
                          )
                        : null,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (widget.showHeader)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: header,
                          ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: body),
                            if (!textInCard) ...trailing,
                          ],
                        ),
                        ReactionRow(event: event, timeline: timeline),
                        if (thread != null && thread.count > 0)
                          ThreadSummary(
                            root: event,
                            info: thread,
                            onTap: () => scope.onOpenThread?.call(event),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          );

    final showToolbar =
        (_hover || _toolbarHover) && !touchFirst && event.status.isSent;
    if (showToolbar != _toolbarPortal.isShowing) {
      // Can't change the overlay mid-build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final show =
            (_hover || _toolbarHover) &&
            !touchFirst &&
            widget.event.status.isSent;
        show ? _toolbarPortal.show() : _toolbarPortal.hide();
      });
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Listener(
        // Right-click opens the same actions as a long press.
        onPointerDown: (e) {
          if (e.kind == PointerDeviceKind.mouse &&
              e.buttons == kSecondaryMouseButton) {
            _openActions();
            return;
          }
          _tapDown = (e.position, e.timeStamp);
        },
        onPointerUp: _onPointerUp,
        child: GestureDetector(
          onLongPress: _openActions,
          child: OverlayPortal(
            controller: _toolbarPortal,
            overlayChildBuilder: (_) =>
                _toolbarOverlay(startsGroup, card: card, own: own),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              color: background,
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Faded until the server has it.
                  Opacity(
                    opacity: event.status.isSent ? 1 : 0.5,
                    // Cards place the toolbar's anchor on the card itself.
                    child: card
                        ? content
                        : CompositedTransformTarget(
                            link: _toolbarLink,
                            child: content,
                          ),
                  ),
                  // Why it failed, with Retry and Delete, not faded.
                  if (event.status.isError)
                    Padding(
                      padding: EdgeInsets.only(left: card ? 0 : 56),
                      child: SendFailureBar(event: event, alignEnd: own),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A text message, followed by the GIFs it links to and cards for music
/// links (Spotify, Apple Music, YouTube Music), YouTube videos and X and
/// Reddit posts when Settings › Media says to show them, and preview cards
/// for other website links. A message that is nothing but one GIF link
/// shows only the GIF (or the link, if the GIF can't be loaded).
class TextWithGifs extends StatelessWidget {
  final Event event;

  /// Wraps the text alone (not the GIFs or link cards), e.g. in a card.
  final Widget Function(Widget text)? wrapText;

  /// Lines GIFs and link cards up on the right, under the user's own
  /// messages in Cards style.
  final bool alignEnd;

  const TextWithGifs({
    required this.event,
    this.wrapText,
    this.alignEnd = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final formatted = FormattedBody(event: event, selectable: !touchFirst);
    final text = wrapText?.call(formatted) ?? formatted;
    final client = event.room.client;
    return ValueListenableBuilder<MediaPrefs>(
      valueListenable: MediaPrefs.listenable(client),
      builder: (context, prefs, _) {
        final websites = prefs.linkPreviewsIn(event.room);
        if (!prefs.inlineGifs &&
            !prefs.musicPreviews &&
            !prefs.youtubePreviews &&
            !prefs.tweetPreviews &&
            !prefs.redditPreviews &&
            !websites) {
          return text;
        }
        final plain = copyableText(event);
        if (plain == null) return text;
        final links = prefs.inlineGifs ? gifLinksIn(plain) : const <String>[];
        final music = prefs.musicPreviews
            ? musicLinksIn(plain)
            : const <MusicLink>[];
        final videos = prefs.youtubePreviews
            ? youtubeLinksIn(plain)
            : const <YoutubeLink>[];
        final posts = postEmbedsIn(
          plain,
          x: prefs.tweetPreviews,
          reddit: prefs.redditPreviews,
        );
        final pages = websites
            ? previewLinksIn(
                plain,
                xPosts: prefs.tweetPreviews,
                redditPosts: prefs.redditPreviews,
              )
            : const <Uri>[];
        if (links.isEmpty &&
            music.isEmpty &&
            videos.isEmpty &&
            posts.isEmpty &&
            pages.isEmpty) {
          return text;
        }
        final onlyLink =
            music.isEmpty &&
            videos.isEmpty &&
            posts.isEmpty &&
            pages.isEmpty &&
            links.length == 1 &&
            plain.replaceFirst(bareUrlPattern, '').trim().isEmpty;
        return Column(
          crossAxisAlignment: alignEnd
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            if (!onlyLink) text,
            for (final link in links)
              LinkedGif(
                key: ValueKey(link),
                client: client,
                link: link,
                fallback: onlyLink ? text : null,
              ),
            for (final m in music) MusicCard(key: ValueKey(m.url), link: m),
            for (final v in videos) YoutubeCard(key: ValueKey(v.url), link: v),
            for (final p in posts)
              PostEmbedCard(
                key: ValueKey('post ${p.site.name} ${p.id}'),
                post: p,
                // If the embed can't load (deleted, private, no webview),
                // show the homeserver's website preview like other links.
                fallback: websites
                    ? LinkPreviewCard(client: client, url: Uri.parse(p.url))
                    : null,
              ),
            for (final u in pages)
              LinkPreviewCard(key: ValueKey(u), client: client, url: u),
          ],
        );
      },
    );
  }
}

/// Settings › Appearance › Cards: the rounded card around a message's text.
class _MessageCard extends StatelessWidget {
  final bool hover;
  final bool highlighted;

  /// The color a space gave the sender, to tint the card with.
  final Color? tint;
  final Widget child;

  const _MessageCard({
    required this.hover,
    required this.highlighted,
    required this.child,
    this.tint,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    // A step lighter than the chat background in dark mode (a step darker
    // in light mode), so each card stands out.
    final dark = c.isDark;
    final plain = c.card;
    final base = tint == null
        ? plain
        : tintedCardFill(plain, tint!, c.text, c.muted);
    final fill = hover
        ? Color.lerp(base, dark ? c.muted : c.selected, dark ? 0.1 : 0.5)!
        : base;
    final edge = Color.lerp(base, c.muted, 0.25)!;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
      decoration: BoxDecoration(
        color: highlighted
            ? Color.alphaBlend(c.accent.withValues(alpha: 0.18), fill)
            : fill,
        borderRadius: BorderRadius.circular(DampStyle.of(context).scaled(10)),
        border: Border.all(
          color: highlighted
              ? c.accent.withValues(alpha: 0.5)
              : edge.withValues(alpha: 0.6),
        ),
      ),
      child: child,
    );
  }
}

/// When a message was edited, e.g. "today at 14:05" or "3 Dec at 09:12".
String _editedTime(BuildContext context, DateTime time) {
  final local = MaterialLocalizations.of(context);
  final t = local.formatTimeOfDay(TimeOfDay.fromDateTime(time));
  final now = DateTime.now();
  if (sameDay(time, now)) return 'today at $t';
  return '${local.formatShortMonthDay(time)} at $t';
}

/// Quick actions shown beside a hovered message (see _toolbarOverlay).
class _HoverToolbar extends StatelessWidget {
  final Event event;
  final MessageListScope scope;
  final VoidCallback onMore;

  const _HoverToolbar({
    required this.event,
    required this.scope,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final room = event.room;
    Widget button(String tooltip, IconData icon, VoidCallback onPressed) =>
        IconButton(
          tooltip: tooltip,
          visualDensity: VisualDensity.compact,
          iconSize: 19,
          color: c.muted,
          onPressed: onPressed,
          icon: Icon(icon),
        );
    return Material(
      color: c.sidebar,
      elevation: 2,
      borderRadius: BorderRadius.circular(DampStyle.of(context).scaled(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (room.canSendEvent(EventTypes.Reaction))
            button(
              'Add reaction',
              Icons.add_reaction_outlined,
              () => pickReaction(context, event, scope.timeline),
            ),
          if (room.canSendDefaultMessages)
            button('Reply', Icons.reply, () => scope.onReply(event)),
          if (scope.canEdit(event))
            button('Edit', Icons.edit_outlined, () => scope.onEdit!(event)),
          if (scope.onOpenThread != null &&
              canStartThread(event) &&
              room.canSendDefaultMessages)
            button(
              'Reply in thread',
              Icons.forum_outlined,
              () => scope.onOpenThread!(event),
            ),
          button('More', Icons.more_horiz, onMore),
        ],
      ),
    );
  }
}

/// The quoted message above a reply: who wrote it and its first line.
/// Tapping it scrolls to the original.
class ReplyQuote extends StatefulWidget {
  final String replyId;
  final Timeline timeline;
  final ValueChanged<String> onTap;

  const ReplyQuote({
    required this.replyId,
    required this.timeline,
    required this.onTap,
    super.key,
  });

  @override
  State<ReplyQuote> createState() => _ReplyQuoteState();
}

class _ReplyQuoteState extends State<ReplyQuote> {
  late Future<Event?> _event;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ReplyQuote old) {
    super.didUpdateWidget(old);
    if (old.replyId != widget.replyId) _load();
  }

  void _load() {
    _event = widget.timeline.getEventById(widget.replyId).catchError((_) {
      return null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return FutureBuilder<Event?>(
      future: _event,
      builder: (context, snap) {
        final loaded = snap.data?.getDisplayEvent(widget.timeline);
        final done = snap.connectionState == ConnectionState.done;
        final name = loaded?.senderFromMemoryOrFallback.calcDisplayname();
        return HoverInk(
          onTap: loaded == null ? null : () => widget.onTap(widget.replyId),
          borderRadius: BorderRadius.circular(4),
          child: Row(
            children: [
              // The elbow from the reply's avatar up to the quote.
              Container(
                width: 26,
                height: 10,
                margin: const EdgeInsets.only(top: 8, right: 6),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(color: c.selected, width: 2),
                    top: BorderSide(color: c.selected, width: 2),
                  ),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(6),
                  ),
                ),
              ),
              if (loaded != null) ...[
                MxcAvatar(
                  client: loaded.room.client,
                  mxc: loaded.senderFromMemoryOrFallback.avatarUrl,
                  name: name!,
                  size: 16,
                ),
                const SizedBox(width: 5),
                Text(
                  name,
                  style: TextStyle(
                    color: nameColor(
                      context,
                      loaded.room,
                      loaded.senderId,
                      name,
                    ),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  loaded != null
                      ? eventSnippet(loaded)
                      : done
                      ? 'Original message could not be loaded'
                      : 'Loading…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.muted,
                    fontSize: 13,
                    fontStyle: loaded == null ? FontStyle.italic : null,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class DayDivider extends StatelessWidget {
  final DateTime date;

  const DayDivider({required this.date, super.key});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final label = MaterialLocalizations.of(context).formatFullDate(date);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Row(
        children: [
          Expanded(child: Divider(color: c.selected, height: 1)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              label,
              style: TextStyle(
                color: c.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(child: Divider(color: c.selected, height: 1)),
        ],
      ),
    );
  }
}

/// Stands in for a message this session can't decrypt yet. Tapping it
/// either sends the user to verify this session (the usual fix for older
/// messages on a new device) or asks other sessions for the key again.
class UndecryptableBody extends StatelessWidget {
  final Event event;

  const UndecryptableBody({required this.event, super.key});

  Future<void> _onTap(BuildContext context) async {
    final client = event.room.client;
    final messenger = ScaffoldMessenger.of(context);
    final state = await client.getCryptoIdentityState();
    if (!context.mounted) return;
    if (!state.connected) {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => EncryptionPage(client: client)));
      return;
    }
    if (!event.canRequestSessionKey) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            "This message's key isn't available to request. It may have "
            'been sent before this account had a key backup.',
          ),
        ),
      );
      return;
    }
    await event.requestKey();
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Checked your key backup and asked your other sessions.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontStyle: FontStyle.italic,
      color: DampColors.of(context).muted,
    );
    return HoverInk(
      borderRadius: BorderRadius.circular(4),
      onTap: () => _onTap(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Icon(Icons.lock_clock, size: 14, color: style.color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                "Waiting for this message's key. Tap to fix.",
                style: style,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
