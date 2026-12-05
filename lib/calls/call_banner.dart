import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'call_prejoin_page.dart';
import 'room_call.dart';
import 'rtc_membership.dart';

/// Rebuilds when the room's call members change, when our own call starts
/// or ends, and now and then so expired memberships drop off.
class CallStateBuilder extends StatefulWidget {
  final Room room;
  final Widget Function(
    BuildContext context,
    List<CallMember> members,
    RoomCall? ownCall,
  )
  builder;

  const CallStateBuilder({
    required this.room,
    required this.builder,
    super.key,
  });

  @override
  State<CallStateBuilder> createState() => _CallStateBuilderState();
}

class _CallStateBuilderState extends State<CallStateBuilder> {
  StreamSubscription<Object?>? _sub;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _subscribe();
    RoomCall.active.addListener(_changed);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _changed());
  }

  @override
  void didUpdateWidget(CallStateBuilder old) {
    super.didUpdateWidget(old);
    if (old.room.id != widget.room.id) {
      _sub?.cancel();
      _subscribe();
    }
  }

  void _subscribe() {
    _sub = widget.room.client.onRoomState.stream
        .where(
          (u) => u.roomId == widget.room.id && u.state.type == callMemberType,
        )
        .listen((_) => _changed());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    _timer?.cancel();
    RoomCall.active.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final own = RoomCall.active.value;
    return widget.builder(
      context,
      callMembersOf(widget.room),
      own != null && own.room.id == widget.room.id ? own : null,
    );
  }
}

/// Shown at the top of a room while a call is going on: who's in it, and a
/// button to join (or to go back to it if we're already in).
class CallBanner extends StatelessWidget {
  final Room room;
  const CallBanner({required this.room, super.key});

  @override
  Widget build(BuildContext context) {
    return CallStateBuilder(
      room: room,
      builder: (context, members, ownCall) {
        if (members.isEmpty && ownCall == null) return const SizedBox.shrink();
        final c = DampColors.of(context);
        final userIds = <String>{for (final m in members) m.userId}.toList();
        final inCall = ownCall != null;
        final count = userIds.length;
        return Material(
          color: c.accent.withValues(alpha: 0.14),
          child: InkWell(
            onTap: () => openCall(context, room),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.videocam, color: c.accent, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      inCall
                          ? "You're in this call"
                          : 'Video call in progress · $count '
                                '${count == 1 ? 'person' : 'people'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  for (final id in userIds.take(4))
                    Padding(
                      padding: const EdgeInsets.only(left: 2),
                      child: MxcAvatar(
                        client: room.client,
                        mxc: room
                            .unsafeGetUserFromMemoryOrFallback(id)
                            .avatarUrl,
                        name: room
                            .unsafeGetUserFromMemoryOrFallback(id)
                            .calcDisplayname(),
                        size: 22,
                      ),
                    ),
                  const SizedBox(width: 10),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: inCall
                          ? c.accent
                          : const Color(0xFF3BA55C),
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: canJoinCalls(room) || inCall
                        ? () => openCall(context, room)
                        : null,
                    child: Text(inCall ? 'Return' : 'Join'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The room header's call button: starts or joins the room's call. Hidden
/// when the user isn't allowed to take part in calls here.
class CallButton extends StatelessWidget {
  final Room room;
  const CallButton({required this.room, super.key});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return CallStateBuilder(
      room: room,
      builder: (context, members, ownCall) {
        if (!canJoinCalls(room) && ownCall == null) {
          return const SizedBox.shrink();
        }
        final ongoing = members.isNotEmpty || ownCall != null;
        return IconButton(
          tooltip: ownCall != null
              ? 'Return to call'
              : ongoing
              ? 'Join video call'
              : 'Start video call',
          icon: Icon(
            ongoing ? Icons.videocam : Icons.videocam_outlined,
            color: ongoing ? const Color(0xFF3BA55C) : c.muted,
          ),
          onPressed: () => openCall(context, room),
        );
      },
    );
  }
}
