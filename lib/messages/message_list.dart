import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../rooms/member_colors.dart';
import '../settings/appearance_settings.dart';
import 'message_row.dart';
import 'read_receipts.dart';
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
    return ListView.builder(
      controller: controller,
      reverse: true,
      padding: const EdgeInsets.only(bottom: 8),
      itemCount: events.length + 1,
      itemBuilder: (context, i) {
        if (i == events.length) return top;
        final event = events[i];
        final older = i + 1 < events.length ? events[i + 1] : null;
        final olderTime = older?.originServerTs ?? topTime;
        final newDay =
            olderTime == null || !sameDay(olderTime, event.originServerTs);
        final grouped =
            !newDay &&
            older != null &&
            older.senderId == event.senderId &&
            event.originServerTs.difference(older.originServerTs) < _groupGap &&
            // A reply shows who wrote it, under the quote.
            event.inReplyToEventId(includingFallback: false) == null;
        final readers = receipts[event.eventId];
        return Column(
          key: jumper.keyFor(event.eventId),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (newDay) DayDivider(date: event.originServerTs),
            if (event.eventId == firstUnreadId) const UnreadDivider(),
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
        );
      },
    );
  }
}
