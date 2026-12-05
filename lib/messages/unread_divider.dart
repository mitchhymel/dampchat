import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';

/// Where the "New" line goes: the id of the oldest shown message that came
/// after [fullyReadId] (the room's `m.fully_read` marker as it was when
/// the room was opened) and was sent by someone else. Messages you sent
/// after the marker are read by definition, so the line skips past them.
///
/// Null when there's nothing new, or when the marker isn't in the loaded
/// timeline yet (it shows up once scrolling back loads it).
String? firstUnreadEventId(
  Timeline timeline,
  List<Event> shown,
  String? fullyReadId,
) {
  if (fullyReadId == null || fullyReadId.isEmpty) return null;
  final events = timeline.events;
  final marker = events.indexWhere((e) => e.eventId == fullyReadId);
  if (marker < 0) return null;
  final shownIds = {for (final e in shown) e.eventId};
  final me = timeline.room.client.userID;
  // Newest first, so newer events have lower indexes. Walk from just
  // after the marker towards the newest.
  for (var i = marker - 1; i >= 0; i--) {
    final e = events[i];
    if (!shownIds.contains(e.eventId)) continue;
    if (e.senderId == me) continue;
    return e.eventId;
  }
  return null;
}

/// A line across the timeline with a small "New" label, between the last
/// message you'd read and the first one you hadn't.
class UnreadDivider extends StatelessWidget {
  const UnreadDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Semantics(
      label: 'New messages',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Row(
          children: [
            Expanded(child: Divider(color: c.danger, height: 1)),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: c.danger,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                'New',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
