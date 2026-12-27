import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../desktop/background_pause.dart';
import '../rooms/member_colors.dart';
import '../settings/appearance_settings.dart';
import '../widgets/motion.dart';
import '../widgets/tap_dismisses_keyboard.dart';
import 'message_row.dart';
import 'read_receipts.dart';
import 'room_events.dart';
import 'unread_divider.dart';

/// Messages from the same sender this close together share one header.
const _groupGap = Duration(minutes: 7);

/// Event types the main timeline shows as messages.
const timelineEventTypes = {
  EventTypes.Message,
  EventTypes.Encrypted, // Still encrypted = we lack the keys to read it.
  EventTypes.Sticker,
  PollEventContent.startType,
};

/// Finds a message's row on screen so the list can scroll to it.
class MessageJumper {
  final _keys = <String, GlobalKey>{};

  GlobalKey keyFor(String eventId) => _keys.putIfAbsent(eventId, GlobalKey.new);

  /// Scrolls [scroll] (a reversed list) until [eventId]'s row is built,
  /// then centres it. Returns false if it never showed up.
  Future<bool> scrollTo(ScrollController scroll, String eventId) async {
    if (!scroll.hasClients) return false;
    BuildContext? target() => _keys[eventId]?.currentContext;
    if (target() == null) {
      // Rows only exist near the viewport. Start from the newest message
      // and step towards older ones until the row is built.
      scroll.jumpTo(0);
      await WidgetsBinding.instance.endOfFrame;
      for (var i = 0; i < 300 && target() == null; i++) {
        final pos = scroll.position;
        if (pos.pixels >= pos.maxScrollExtent) break;
        scroll.jumpTo(
          (pos.pixels + pos.viewportDimension * 0.8).clamp(
            0,
            pos.maxScrollExtent,
          ),
        );
        await WidgetsBinding.instance.endOfFrame;
      }
    }
    final context = target();
    if (context == null || !context.mounted) return false;
    await Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
    return true;
  }
}

/// A reversed list of messages (newest at the bottom) with day dividers and
/// grouping by sender. [top] sits above the oldest message: the room's
/// start, a history spinner or a thread's root.
class MessageList extends StatelessWidget {
  /// Newest first.
  final List<Event> events;
  final MessageListScope scope;
  final ScrollController controller;
  final MessageJumper jumper;
  final Widget top;
  final String? highlightedId;

  /// The first unread message: a "New" line goes above it (see
  /// [firstUnreadEventId]).
  final String? firstUnreadId;

  /// Other members whose latest read receipt is at a message, by event id
  /// (see [readReceiptsByEvent]). Shown as avatars under it.
  final Map<String, List<Receipt>> receipts;

  /// When [top] is a message, its time: the oldest message only gets a
  /// day divider if it's from a different day.
  final DateTime? topTime;

  const MessageList({
    required this.events,
    required this.scope,
    required this.controller,
    required this.jumper,
    required this.top,
    this.highlightedId,
    this.firstUnreadId,
    this.topTime,
    this.receipts = const {},
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    // Rebuilt when the style, the card tint setting or a space's member
    // colors change.
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppearancePrefs.messageListStyle,
        AppearancePrefs.tintCards,
        if (events.firstOrNull?.room.client case final client?)
          MemberColors.listenable(client),
      ]),
      builder: (context, _) => _list(
        AppearancePrefs.messageListStyle.value == MessageListStyle.cards,
      ),
    );
  }

  Widget _list(bool cards) {
    final items = _items();
    // GIFs hold still while the list moves (Settings > Media).
    return PauseWhileScrolling(
      child: DragDownDismissesKeyboard(child: _listView(items, cards)),
    );
  }

  Widget _listView(List<List<Event>> items, bool cards) {
    return ListView.builder(
      controller: controller,
      reverse: true,
      padding: const EdgeInsets.only(bottom: 8),
      itemCount: items.length + 1,
      itemBuilder: (context, i) {
        if (i == items.length) return top;
        final item = items[i];
        final event = item.first;
        final isRoomEvent = roomEventTypes.contains(event.type);
        final older = i + 1 < items.length ? items[i + 1].first : null;
        final olderTime = older?.originServerTs ?? topTime;
        final oldest = item.last;
        final newDay =
            olderTime == null || !sameDay(olderTime, oldest.originServerTs);
        final grouped =
            !newDay &&
            older != null &&
            !roomEventTypes.contains(older.type) &&
            older.senderId == event.senderId &&
            event.originServerTs.difference(older.originServerTs) < _groupGap &&
            // A reply shows who wrote it, under the quote.
            event.inReplyToEventId(includingFallback: false) == null;
        final readers = item.length == 1
            ? receipts[event.eventId]
            : [for (final e in item) ...?receipts[e.eventId]];
        return MessageArrival(
          key: jumper.keyFor(event.eventId),
          event: event,
          // Only the newest few rows can be ones that just arrived.
          eligible: i < 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (newDay) DayDivider(date: oldest.originServerTs),
              if (event.eventId == firstUnreadId) const UnreadDivider(),
              if (item.length > 1)
                RoomEventGroup(events: item, scope: scope)
              else if (isRoomEvent)
                RoomEventLine(event: event, scope: scope)
              else
                MessageRow(
                  event: event,
                  showHeader: !grouped,
                  scope: scope,
                  highlighted: event.eventId == highlightedId,
                  card: cards,
                ),
              if (readers != null && readers.isNotEmpty)
                ReadReceiptRow(client: event.room.client, receipts: readers),
            ],
          ),
        );
      },
    );
  }

  /// [events] as list rows, newest first: one message each, with runs of
  /// [_foldRun] or more room events in a row on the same day folded into
  /// one row.
  List<List<Event>> _items() {
    final items = <List<Event>>[];
    var run = <Event>[];
    void flush() {
      if (run.length >= _foldRun) {
        items.add(run);
      } else {
        for (final e in run) {
          items.add([e]);
        }
      }
      run = [];
    }

    for (final e in events) {
      if (!roomEventTypes.contains(e.type)) {
        flush();
        items.add([e]);
        continue;
      }
      if (run.isNotEmpty &&
          !sameDay(run.last.originServerTs, e.originServerTs)) {
        flush();
      }
      run.add(e);
    }
    flush();
    return items;
  }
}

/// This many room events in a row fold into one line.
const _foldRun = 3;

/// Lets a message that just arrived (sent or received while the room is
/// open) grow in at the bottom of the list and fade in, so the messages
/// above glide up instead of jumping. Older messages, ones scrolled back
/// into view and ones that were already shown (a sent message keeps its
/// transaction id when the server's copy replaces it) appear at once.
class MessageArrival extends StatefulWidget {
  final Event event;
  final bool eligible;
  final Widget child;

  const MessageArrival({
    required this.event,
    required this.eligible,
    required this.child,
    super.key,
  });

  /// Messages newer than this are "just arrived". Allows for some clock
  /// difference between this device and the homeserver.
  static const fresh = Duration(seconds: 8);

  /// Event and transaction ids already shown, so each message animates at
  /// most once.
  static final _seen = <String>{};

  static bool _markSeen(Event e) {
    final txn = e.transactionId;
    final already =
        _seen.contains(e.eventId) || (txn != null && _seen.contains(txn));
    if (_seen.length > 400) _seen.clear();
    _seen.add(e.eventId);
    if (txn != null) _seen.add(txn);
    return already;
  }

  @override
  State<MessageArrival> createState() => _MessageArrivalState();
}

class _MessageArrivalState extends State<MessageArrival>
    with SingleTickerProviderStateMixin {
  AnimationController? _c;
  CurvedAnimation? _curve;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c != null) return;
    final e = widget.event;
    final seen = MessageArrival._markSeen(e);
    final age = DateTime.now().difference(e.originServerTs);
    final animate =
        widget.eligible &&
        !seen &&
        age < MessageArrival.fresh &&
        !Motion.reduced(context) &&
        // Nobody's watching a window in the background: just show it.
        !BackgroundPause.paused.value;
    final c = _c = AnimationController(
      vsync: this,
      duration: Motion.quick,
      value: animate ? 0 : 1,
    );
    _curve = CurvedAnimation(parent: c, curve: Curves.easeOutCubic);
    if (animate) c.forward();
  }

  @override
  void dispose() {
    _curve?.dispose();
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = _curve!;
    // Align rather than SizeTransition: no clipping, so hover toolbars and
    // avatars that poke out of a row aren't cut off.
    return AnimatedBuilder(
      animation: t,
      child: FadeTransition(opacity: t, child: widget.child),
      builder: (context, child) => Align(
        alignment: Alignment.topCenter,
        heightFactor: t.value,
        child: child,
      ),
    );
  }
}
