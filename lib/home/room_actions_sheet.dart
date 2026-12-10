import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../messages/mark_unread.dart';
import '../moderation/report.dart';
import '../rooms/invite_dialog.dart';
import '../rooms/room_settings_page.dart';
import 'invites.dart';
import '../settings/notification_settings.dart';
import '../settings/privacy_settings.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';

/// Room actions shown from the bottom of the screen when a room in the list
/// is long-pressed (or right-clicked): favourite, read state, notification
/// level, room settings and leave.
Future<void> showRoomActionsSheet(
  BuildContext context,
  Room room, {
  required VoidCallback onOpen,
  required VoidCallback onLeft,
  VoidCallback? onOpenSettings,
}) {
  final c = DampColors.of(context);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: c.sidebar,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _RoomActionsSheet(
      room: room,
      onOpen: onOpen,
      onLeft: onLeft,
      onOpenSettings: onOpenSettings,
      // Used for dialogs, pages and snackbars once the sheet has closed.
      hostContext: context,
    ),
  );
}

class _RoomActionsSheet extends StatefulWidget {
  final Room room;
  final VoidCallback onOpen;
  final VoidCallback onLeft;
  final BuildContext hostContext;

  /// Opens room settings somewhere else (e.g. a side panel). Null pushes
  /// the settings page.
  final VoidCallback? onOpenSettings;

  const _RoomActionsSheet({
    this.onOpenSettings,
    required this.room,
    required this.onOpen,
    required this.onLeft,
    required this.hostContext,
  });

  @override
  State<_RoomActionsSheet> createState() => _RoomActionsSheetState();
}

class _RoomActionsSheetState extends State<_RoomActionsSheet> {
  PushRuleState? _pendingPush;

  Room get room => widget.room;

  void _snack(String text) {
    final host = widget.hostContext;
    if (!host.mounted) return;
    ScaffoldMessenger.of(host).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Closes the sheet, then runs [action] and reports a failure.
  Future<void> _closeThen(
    String failure,
    Future<void> Function() action,
  ) async {
    Navigator.pop(context);
    try {
      await action();
    } catch (e) {
      _snack('$failure: $e');
    }
  }

  Future<void> _setPush(PushRuleState state) async {
    setState(() => _pendingPush = state);
    try {
      await room.setPushRuleState(state);
    } catch (e) {
      _snack('Could not change notifications: $e');
      if (mounted) setState(() => _pendingPush = null);
    }
  }

  Future<void> _markRead() async {
    final last = room.lastEvent;
    if (room.markedUnread) await room.markUnread(false);
    await clearUnreadFrom(room);
    if (last != null) {
      await room.setReadMarker(
        last.eventId,
        mRead: last.eventId,
        public: PrivacyPrefs.of(room.client).readReceipts,
      );
    }
  }

  Future<void> _decline({required bool ignore}) async {
    final host = widget.hostContext;
    Navigator.pop(context);
    if (ignore) {
      final sure = await confirmDeclineAndIgnore(host, room);
      if (sure != true || !host.mounted) return;
    }
    if (await declineInvite(host, room, ignore: ignore)) widget.onLeft();
  }

  Future<void> _leave() async {
    final host = widget.hostContext;
    Navigator.pop(context);
    final invite = room.membership == Membership.invite;
    final ok = invite || await confirmLeaveRoom(host, room);
    if (!ok) return;
    try {
      await room.leave();
      widget.onLeft();
    } catch (e) {
      _snack('Could not leave: $e');
    }
  }

  void _report() {
    final host = widget.hostContext;
    Navigator.pop(context);
    if (host.mounted) showReportDialog(host, ReportRoom(room));
  }

  void _openSettings() {
    final host = widget.hostContext;
    Navigator.pop(context);
    final open = widget.onOpenSettings;
    if (open != null) return open();
    Navigator.of(host).push(
      MaterialPageRoute(
        builder: (_) => RoomSettingsPage(room: room, onLeft: widget.onLeft),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final name = room.getLocalizedDisplayname();
    final invite = room.membership == Membership.invite;
    final push = _pendingPush ?? room.pushRuleState;
    final unread = room.isUnread || room.markedUnread;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Row(
                children: [
                  MxcAvatar(
                    client: room.client,
                    mxc: room.avatar,
                    name: name,
                    size: 44,
                    radius: room.isDirectChat ? null : 12,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.text,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          room.canonicalAlias.isNotEmpty
                              ? room.canonicalAlias
                              : room.isDirectChat
                              ? (room.directChatMatrixID ?? 'Direct message')
                              : '${room.summary.mJoinedMemberCount ?? 0} members',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.divider),
            if (invite) ...[
              _Action(
                icon: Icons.check_circle_outline,
                label: 'Accept invite',
                onTap: () => _closeThen('Could not join', () async {
                  await room.join();
                  widget.onOpen();
                }),
              ),
              _Action(
                icon: Icons.close,
                label: 'Decline invite',
                color: c.danger,
                onTap: () => _decline(ignore: false),
              ),
              if (inviterId(room) != null)
                _Action(
                  icon: Icons.block,
                  label: 'Decline and ignore sender',
                  color: c.danger,
                  onTap: () => _decline(ignore: true),
                ),
              _Action(
                icon: Icons.flag_outlined,
                label: 'Report ${room.isSpace ? 'space' : 'room'}',
                color: c.danger,
                onTap: _report,
              ),
            ] else ...[
              _Action(
                icon: room.isFavourite ? Icons.star : Icons.star_outline,
                label: room.isFavourite
                    ? 'Remove from favorites'
                    : 'Mark as favorite',
                onTap: () => _closeThen(
                  'Could not change favorite',
                  () => room.setFavourite(!room.isFavourite),
                ),
              ),
              _Action(
                icon: unread
                    ? Icons.mark_chat_read_outlined
                    : Icons.mark_chat_unread_outlined,
                label: unread ? 'Mark as read' : 'Mark as unread',
                onTap: () => _closeThen(
                  'Could not change read state',
                  unread ? _markRead : () => room.markUnread(true),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                child: Text(
                  'NOTIFICATIONS',
                  style: TextStyle(
                    color: c.muted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<PushRuleState>(
                  showSelectedIcon: false,
                  segments: [
                    for (final s in PushRuleState.values)
                      ButtonSegment(
                        value: s,
                        icon: Icon(pushRuleStateIcon(s), size: 18),
                        label: Text(
                          pushRuleStateLabel(s),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  selected: {push},
                  onSelectionChanged: (s) => _setPush(s.single),
                ),
              ),
              const SizedBox(height: 8),
              if (canInviteTo(room))
                _Action(
                  icon: Icons.person_add_alt_1_outlined,
                  label: 'Invite people',
                  onTap: () {
                    final host = widget.hostContext;
                    Navigator.pop(context);
                    showInviteDialog(host, room);
                  },
                ),
              _Action(
                icon: Icons.settings_outlined,
                label: 'Room settings',
                onTap: _openSettings,
              ),
              if (!room.isDirectChat)
                _Action(
                  icon: Icons.flag_outlined,
                  label: 'Report ${room.isSpace ? 'space' : 'room'}',
                  color: c.danger,
                  onTap: _report,
                ),
              _Action(
                icon: Icons.logout,
                label: room.isDirectChat ? 'Leave chat' : 'Leave room',
                color: c.danger,
                onTap: _leave,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  const _Action({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Icon(icon, color: color ?? c.muted),
      title: Text(
        label,
        style: TextStyle(color: color ?? c.text, fontSize: 15.5),
      ),
      onTap: onTap,
    );
  }
}

/// Asks before leaving, with a stronger warning when the room is private
/// (you'd need a new invite to get back in).
Future<bool> confirmLeaveRoom(BuildContext context, Room room) async {
  final name = room.getLocalizedDisplayname();
  final private = room.joinRules != JoinRules.public;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Leave $name?'),
      content: Text(
        private
            ? "This ${room.isSpace ? 'space' : 'room'} isn't public, so "
                  "you'll need a new invite to rejoin."
            : 'You can rejoin this ${room.isSpace ? 'space' : 'room'} later.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: DampColors.of(context).danger,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Leave'),
        ),
      ],
    ),
  );
  return ok ?? false;
}
