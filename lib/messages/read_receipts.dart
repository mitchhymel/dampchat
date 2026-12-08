import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import '../widgets/hover_ink.dart';

/// Who has read up to each shown message: every other member's latest read
/// receipt, moved back to the nearest message the timeline shows (receipts
/// can sit on reactions, edits or thread replies, which have no row).
/// Keys are event ids from [shown]; newest reader first.
Map<String, List<Receipt>> readReceiptsByEvent(
  Timeline timeline,
  List<Event> shown,
) {
  final room = timeline.room;
  final events = timeline.events;
  final index = <String, int>{
    for (var i = 0; i < events.length; i++) events[i].eventId: i,
  };
  final shownIds = {for (final e in shown) e.eventId};

  // Each user's newest receipt across the unthreaded and main timeline.
  final latest = <String, (int, LatestReceiptStateData)>{};
  final state = room.receiptState;
  for (final timelineState in [state.global, ?state.mainThread]) {
    timelineState.otherUsers.forEach((userId, data) {
      final i = index[data.eventId];
      if (i == null) return; // Older than what's loaded.
      final seen = latest[userId];
      if (seen == null || i < seen.$1) latest[userId] = (i, data);
    });
  }

  final result = <String, List<Receipt>>{};
  final me = room.client.userID;
  latest.forEach((userId, entry) {
    if (userId == me) return;
    final user = room.unsafeGetUserFromMemoryOrFallback(userId);
    if (user.membership == Membership.leave ||
        user.membership == Membership.ban) {
      return;
    }
    // Timeline is newest first, so older events have higher indexes.
    for (var i = entry.$1; i < events.length; i++) {
      final id = events[i].eventId;
      if (shownIds.contains(id)) {
        (result[id] ??= []).add(Receipt(user, entry.$2.timestamp));
        break;
      }
    }
  });
  for (final list in result.values) {
    list.sort((a, b) => b.time.compareTo(a.time));
  }
  return result;
}

const _avatarSize = 16.0;
const _maxAvatars = 5;

/// Small overlapping avatars under a message: the people whose latest read
/// receipt is here. Tap for names and times.
class ReadReceiptRow extends StatelessWidget {
  final Client client;
  final List<Receipt> receipts;

  const ReadReceiptRow({
    required this.client,
    required this.receipts,
    super.key,
  });

  String get _summary {
    final names = receipts.map((r) => r.user.calcDisplayname()).toList();
    if (names.length <= 3) return 'Seen by ${names.join(', ')}';
    return 'Seen by ${names.take(3).join(', ')} and '
        '${names.length - 3} others';
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final shown = receipts.take(_maxAvatars).toList();
    final extra = receipts.length - shown.length;
    const step = _avatarSize * 0.7;
    final stackWidth = _avatarSize + step * (shown.length - 1) + 2;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 1, 16, 2),
      child: Align(
        alignment: Alignment.centerRight,
        child: Tooltip(
          message: _summary,
          child: HoverInk(
            borderRadius: BorderRadius.circular(_avatarSize),
            onTap: () => _showReaders(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (extra > 0)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Text(
                        '+$extra',
                        style: TextStyle(color: c.muted, fontSize: 11),
                      ),
                    ),
                  SizedBox(
                    width: stackWidth,
                    height: _avatarSize + 2,
                    child: Stack(
                      children: [
                        // Newest reader on top, at the right.
                        for (var i = shown.length - 1; i >= 0; i--)
                          Positioned(
                            right: step * i,
                            child: Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: c.chat, width: 1),
                              ),
                              child: MxcAvatar(
                                client: client,
                                mxc: shown[i].user.avatarUrl,
                                name: shown[i].user.calcDisplayname(),
                                size: _avatarSize,
                              ),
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
    );
  }

  void _showReaders(BuildContext context) {
    final c = DampColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'Seen by',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              for (final r in receipts)
                ListTile(
                  leading: MxcAvatar(
                    client: client,
                    mxc: r.user.avatarUrl,
                    name: r.user.calcDisplayname(),
                    size: 32,
                  ),
                  title: Text(r.user.calcDisplayname()),
                  subtitle: Text(r.user.id),
                  trailing: Text(
                    _when(context, r.time),
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _when(BuildContext context, DateTime t) {
    final time = TimeOfDay.fromDateTime(t).format(context);
    final now = DateTime.now();
    if (t.year == now.year && t.month == now.month && t.day == now.day) {
      return time;
    }
    return '${MaterialLocalizations.of(context).formatCompactDate(t)} $time';
  }
}
