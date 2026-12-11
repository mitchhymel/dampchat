import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../encryption/key_verification_dialog.dart';
import '../moderation/report.dart';
import '../presence/presence.dart';
import '../rooms/mutual_rooms.dart';
import '../rooms/assign_role_page.dart';
import '../rooms/kick_dialog.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/hover_ink.dart';
import '../widgets/motion.dart';
import '../widgets/mxc_avatar.dart';

/// Opens a bottom sheet about [userId] as a member of [room]: their name,
/// avatar, Matrix ID, role and verification, and what you can do to them
/// here. Moderation actions only show when your power level allows them
/// (and the other person's level is below yours).
///
/// [onMention] puts a mention of them in the composer, [onOpenRoom] opens
/// a room (a direct chat with them) and [timeline] supplies their recent
/// messages for "Remove recent messages". Each action is hidden when its
/// callback or timeline is missing.
Future<void> showUserSheet(
  BuildContext context, {
  required Room room,
  required String userId,
  Timeline? timeline,
  ValueChanged<User>? onMention,
  ValueChanged<String>? onOpenRoom,
}) {
  final c = DampColors.of(context);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: c.sidebar,
    showDragHandle: true,
    isScrollControlled: true,
    // Full width even when opened from a side panel's own navigator
    // (room settings on wide windows).
    useRootNavigator: true,
    builder: (_) => _UserSheet(
      room: room,
      userId: userId,
      timeline: timeline,
      onMention: onMention,
      onOpenRoom: onOpenRoom,
      hostContext: context,
    ),
  );
}

class _UserSheet extends StatefulWidget {
  final Room room;
  final String userId;
  final Timeline? timeline;
  final ValueChanged<User>? onMention;
  final ValueChanged<String>? onOpenRoom;

  /// Used for dialogs and snackbars once the sheet has closed.
  final BuildContext hostContext;

  const _UserSheet({
    required this.room,
    required this.userId,
    required this.timeline,
    required this.onMention,
    required this.onOpenRoom,
    required this.hostContext,
  });

  @override
  State<_UserSheet> createState() => _UserSheetState();
}

class _UserSheetState extends State<_UserSheet> {
  late User _user;
  List<Room>? _mutual;
  bool _showAllMutual = false;
  // Collapsed by default: only the count shows until it's tapped.
  bool _mutualOpen = false;

  Room get room => widget.room;
  Client get client => room.client;
  String get userId => widget.userId;
  bool get _isMe => userId == client.userID;

  @override
  void initState() {
    super.initState();
    _user = room.unsafeGetUserFromMemoryOrFallback(userId);
    _load();
    if (!_isMe) {
      mutualRooms(client, userId).then((rooms) {
        if (mounted) setState(() => _mutual = rooms);
      });
    }
  }

  void _openRoom(Room r) {
    final open = widget.onOpenRoom;
    if (open == null) return;
    Navigator.pop(context);
    open(r.id);
  }

  Widget _mutualSection(DampColors c) {
    final rooms = _mutual;
    if (rooms == null || rooms.isEmpty) return const SizedBox.shrink();
    final shown = _showAllMutual ? rooms : rooms.take(5).toList();
    // Instant when Settings › Appearance › Reduce motion (or the system's
    // setting) is on.
    final anim = Motion.of(context, Motion.quick);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: HoverInk(
            onTap: () => setState(() => _mutualOpen = !_mutualOpen),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      rooms.length == 1
                          ? '1 room in common'
                          : '${rooms.length} rooms in common',
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _mutualOpen ? 0.5 : 0,
                    duration: anim,
                    child: Icon(Icons.expand_more, size: 20, color: c.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: anim,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_mutualOpen
              ? const SizedBox(width: double.infinity)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final r in shown)
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                        ),
                        leading: MxcAvatar(
                          client: client,
                          mxc: r.avatar,
                          name: r.getLocalizedDisplayname(),
                          size: 28,
                          radius: r.isSpace ? 7 : null,
                        ),
                        title: Text(
                          r.getLocalizedDisplayname(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.text),
                        ),
                        subtitle: r.isSpace
                            ? Text('Space', style: TextStyle(color: c.muted))
                            : r.isDirectChat
                            ? Text(
                                'Direct message',
                                style: TextStyle(color: c.muted),
                              )
                            : null,
                        onTap: widget.onOpenRoom == null || r.isSpace
                            ? null
                            : () => _openRoom(r),
                      ),
                    if (rooms.length > shown.length)
                      TextButton(
                        onPressed: () => setState(() => _showAllMutual = true),
                        child: Text('Show all ${rooms.length}'),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  /// Rooms lazy-load members, so the member event may not be here yet.
  Future<void> _load() async {
    try {
      final user = await room.requestUser(userId, ignoreErrors: true);
      if (user != null && mounted) setState(() => _user = user);
    } catch (_) {}
    // Fetch their devices so verification state is current.
    if (client.encryptionEnabled) {
      try {
        await client.updateUserDeviceKeys(additionalUsers: {userId});
        if (mounted) setState(() {});
      } catch (_) {}
    }
  }

  BuildContext get _host => widget.hostContext;

  void _snack(String text) {
    if (!_host.mounted) return;
    ScaffoldMessenger.of(_host).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Closes the sheet, then runs [action] and reports a failure.
  Future<void> _closeThen(
    String failure,
    Future<void> Function() action, {
    String? success,
  }) async {
    Navigator.pop(context);
    try {
      await action();
      if (success != null) _snack(success);
    } catch (e) {
      _snack('$failure: $e');
    }
  }

  int get _own => room.ownPowerLevel.level;
  int get _level => room.getPowerLevelByUserId(userId).level;
  bool get _isOwner => _level == PowerLevel.ownerPowerLevel;

  /// The spec only lets you kick, ban or change the level of members whose
  /// power level is below your own.
  bool get _outranked => !_isMe && !_isOwner && _level < _own;

  String get _name => _user.calcDisplayname();

  // ---- Actions ----

  Future<void> _message() async {
    final open = widget.onOpenRoom!;
    await _closeThen('Could not open a chat', () async {
      final existing = client.getDirectChatFromUserId(userId);
      final roomId =
          existing ??
          await client.startDirectChat(userId, enableEncryption: true);
      open(roomId);
    });
  }

  void _mention() {
    Navigator.pop(context);
    widget.onMention!(_user);
  }

  void _copyId() {
    Clipboard.setData(ClipboardData(text: userId));
    Navigator.pop(context);
    _snack('Copied $userId');
  }

  Future<void> _verify() async {
    final host = _host;
    Navigator.pop(context);
    try {
      final keys = client.userDeviceKeys[userId];
      if (keys == null) throw Exception('No encryption keys for $userId');
      final request = await keys.startVerification(
        newDirectChatEnableEncryption: true,
      );
      if (!host.mounted) return;
      await KeyVerificationDialog.show(host, request);
    } catch (e) {
      _snack('Could not start verification: $e');
    }
  }

  Future<void> _changeRole() async {
    Navigator.pop(context);
    final level = await showModalBottomSheet<int>(
      context: _host,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => RoleSheet(
        room: room,
        user: _user,
        current: _level,
        own: _own,
        isMe: false,
      ),
    );
    if (level == null) return;
    try {
      await _setLevel(level);
      _snack('$_name is now ${roleName(level)}');
    } catch (e) {
      _snack('Could not change role: $e');
    }
  }

  /// Writes their level to m.room.power_levels. The default level removes
  /// their entry instead of storing it, so they drop off "Members with a
  /// role" (and banned people don't linger there).
  Future<void> _setLevel(int level) async {
    final current = room.getState(EventTypes.RoomPowerLevels)?.content ?? {};
    final content = Map<String, Object?>.from(current);
    final users = Map<String, Object?>.from(
      content['users'] as Map? ?? const {},
    );
    final usersDefault = content.tryGet<int>('users_default') ?? 0;
    if (level == usersDefault) {
      users.remove(userId);
    } else {
      users[userId] = level;
    }
    content['users'] = users;
    await client.setRoomStateWithKey(
      room.id,
      EventTypes.RoomPowerLevels,
      '',
      content,
    );
  }

  /// Their messages in the loaded timeline that can still be removed.
  List<Event> get _recent => [
    for (final e in widget.timeline?.events ?? const <Event>[])
      if (e.senderId == userId &&
          e.stateKey == null &&
          !e.redacted &&
          e.type != EventTypes.Redaction &&
          e.status.isSent)
        e,
  ];

  Future<void> _removeRecent() async {
    final events = _recent;
    Navigator.pop(context);
    final n = events.length;
    final reason = await _askReason(
      _host,
      title: 'Remove recent messages?',
      body:
          'Removes $n ${n == 1 ? 'message' : 'messages'} from $_name loaded '
          'in this room, for everyone. This can\'t be undone.',
      action: 'Remove $n',
    );
    if (reason == null) return;
    var done = 0;
    for (final e in events) {
      try {
        await e.redactEvent(reason: reason.isEmpty ? null : reason);
        done++;
      } catch (err) {
        Logs().w('Could not remove ${e.eventId}', err);
      }
    }
    _snack(
      done == n
          ? 'Removed $n ${n == 1 ? 'message' : 'messages'}'
          : 'Removed $done of $n messages',
    );
  }

  Future<void> _kick() async {
    final membership = _user.membership;
    Navigator.pop(context);
    if (!_host.mounted) return;
    await confirmKick(
      _host,
      room: room,
      userId: userId,
      name: _name,
      membership: membership,
    );
  }

  Future<void> _ban() async {
    Navigator.pop(context);
    final reason = await _askReason(
      _host,
      title: 'Ban $_name?',
      body:
          '$_name will be removed and can\'t rejoin until someone unbans '
          'them.',
      action: 'Ban',
    );
    if (reason == null) return;
    try {
      await client.ban(room.id, userId, reason: reason.isEmpty ? null : reason);
      _snack('Banned $_name');
    } catch (e) {
      _snack('Could not ban $_name: $e');
    }
  }

  Future<void> _unban() => _closeThen(
    'Could not unban $_name',
    () => client.unban(room.id, userId),
    success: 'Unbanned $_name',
  );

  Future<void> _ignore() async {
    Navigator.pop(context);
    final ok = await showDialog<bool>(
      context: _host,
      builder: (context) => AlertDialog(
        title: Text('Ignore $_name?'),
        content: const Text(
          "You won't see their messages or invites anywhere. They aren't "
          'told. dampchat reloads your chats from the server afterwards, '
          'which can take a moment.',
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
            child: const Text('Ignore'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await client.ignoreUser(userId, leaveRooms: false);
      _snack('Ignored $_name');
    } catch (e) {
      _snack('Could not ignore $_name: $e');
    }
  }

  void _report() {
    Navigator.pop(context);
    if (!_host.mounted) return;
    showReportDialog(_host, ReportUser(client, userId, displayName: _name));
  }

  Future<void> _unignore() => _closeThen(
    'Could not stop ignoring $_name',
    () => client.unignoreUser(userId),
    success: 'No longer ignoring $_name',
  );

  // ---- UI ----

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final name = _name;
    final membership = _user.membership;
    final ignored = client.ignoredUsers.contains(userId);
    final joined = room.membership == Membership.join;
    final keys = client.encryptionEnabled
        ? client.userDeviceKeys[userId]
        : null;
    final verified = keys?.verified == UserVerifiedStatus.verified;
    final sessions = keys?.deviceKeys.values.where((d) => !d.blocked).length;
    final recent = widget.timeline != null && room.canRedact ? _recent : null;
    final outranked = _outranked;

    final status = switch (membership) {
      Membership.invite => 'Invited',
      Membership.ban => 'Banned',
      Membership.leave => 'Not in this room',
      Membership.knock => 'Asked to join',
      Membership.join => null,
    };

    final moderation = <Widget>[
      if (membership == Membership.knock && room.canInvite)
        _Action(
          icon: Icons.check_circle_outline,
          label: 'Let them in',
          onTap: () => _closeThen(
            'Could not let $name in',
            () => room.invite(userId),
            success: 'Invited $name',
          ),
        ),
      if (outranked && room.canChangePowerLevel)
        _Action(
          icon: Icons.shield_outlined,
          label: 'Change role',
          onTap: _changeRole,
        ),
      if (recent != null && recent.isNotEmpty && (outranked || _isMe))
        _Action(
          icon: Icons.delete_sweep_outlined,
          label: 'Remove recent messages (${recent.length})',
          color: c.danger,
          onTap: _removeRecent,
        ),
      if (outranked &&
          room.canKick &&
          (membership == Membership.join ||
              membership == Membership.invite ||
              membership == Membership.knock))
        _Action(
          icon: Icons.person_remove_outlined,
          label: membership == Membership.invite
              ? 'Cancel invite'
              : membership == Membership.knock
              ? 'Deny request to join'
              : 'Remove from ${room.isSpace ? 'space' : 'room'}',
          color: c.danger,
          onTap: _kick,
        ),
      if (outranked && room.canBan && membership != Membership.ban)
        _Action(icon: Icons.block, label: 'Ban', color: c.danger, onTap: _ban),
      // Unbanning is a leave sent by you: it needs the ban and kick levels
      // and a level above theirs.
      if (outranked &&
          room.canBan &&
          room.canKick &&
          membership == Membership.ban)
        _Action(icon: Icons.undo, label: 'Unban', onTap: _unban),
    ];

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                children: [
                  AvatarWithPresence(
                    client: client,
                    userId: userId,
                    size: 80,
                    showOffline: true,
                    child: MxcAvatar(
                      client: client,
                      mxc: _user.avatarUrl,
                      name: name,
                      size: 80,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    _isMe ? '$name (you)' : name,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: c.text,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  SelectableText(
                    userId,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.muted, fontSize: 13.5),
                  ),
                  PresenceBuilder(
                    client: client,
                    userId: userId,
                    fetch: true,
                    builder: (context, p) {
                      final text = presenceText(p);
                      final status = p?.statusMsg?.trim();
                      if (text == null && (status == null || status.isEmpty)) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          children: [
                            if (status != null && status.isNotEmpty)
                              Text(
                                status,
                                textAlign: TextAlign.center,
                                style: TextStyle(color: c.text, fontSize: 14),
                              ),
                            if (text != null)
                              Text(
                                text,
                                style: TextStyle(
                                  color: presenceLook(p) == PresenceLook.online
                                      ? c.success
                                      : c.muted,
                                  fontSize: 12.5,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _Chip(
                        icon: Icons.shield_outlined,
                        label: roleName(_level),
                      ),
                      if (status != null)
                        _Chip(icon: Icons.info_outline, label: status),
                      if (ignored)
                        _Chip(
                          icon: Icons.visibility_off_outlined,
                          label: 'Ignored',
                          color: c.danger,
                        ),
                      if (keys != null && !_isMe)
                        _Chip(
                          icon: verified
                              ? Icons.verified_user
                              : Icons.gpp_maybe_outlined,
                          label: verified
                              ? 'Verified'
                              : sessions == 0
                              ? 'No encryption sessions'
                              : 'Not verified',
                          color: verified
                              ? DampColors.of(context).success
                              : null,
                        ),
                      if (sessions != null && sessions > 0)
                        _Chip(
                          icon: Icons.devices_outlined,
                          label:
                              '$sessions ${sessions == 1 ? 'session' : 'sessions'}',
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.divider),
            if (!_isMe && widget.onOpenRoom != null && !ignored)
              _Action(
                icon: Icons.chat_bubble_outline,
                label: 'Send message',
                onTap: _message,
              ),
            if (!_isMe &&
                widget.onMention != null &&
                joined &&
                room.canSendDefaultMessages)
              _Action(
                icon: Icons.alternate_email,
                label: 'Mention',
                onTap: _mention,
              ),
            if (!_isMe &&
                keys != null &&
                !verified &&
                (sessions ?? 0) > 0 &&
                !ignored)
              _Action(
                icon: Icons.verified_user_outlined,
                label: 'Verify $name',
                onTap: _verify,
              ),
            _Action(icon: Icons.copy, label: 'Copy user ID', onTap: _copyId),
            if (!_isMe)
              ignored
                  ? _Action(
                      icon: Icons.visibility_outlined,
                      label: 'Stop ignoring',
                      onTap: _unignore,
                    )
                  : _Action(
                      icon: Icons.visibility_off_outlined,
                      label: 'Ignore',
                      color: c.danger,
                      onTap: _ignore,
                    ),
            if (!_isMe)
              _Action(
                icon: Icons.flag_outlined,
                label: 'Report',
                color: c.danger,
                onTap: _report,
              ),
            _mutualSection(c),
            if (moderation.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 2),
                child: Text(
                  'MODERATION',
                  style: TextStyle(
                    color: c.muted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              ...moderation,
            ],
          ],
        ),
      ),
    );
  }
}

/// Inserts a mention of [user] (`@name`, which becomes a pill when sent)
/// at the cursor of a composer, with spaces around it as needed.
void insertMention(TextEditingController controller, User user) {
  final value = controller.value;
  final sel = value.selection.isValid
      ? value.selection
      : TextSelection.collapsed(offset: value.text.length);
  final before = value.text.substring(0, sel.start);
  final lead = before.isEmpty || before.endsWith(' ') || before.endsWith('\n')
      ? ''
      : ' ';
  final text = '$lead${user.mention} ';
  controller.value = TextEditingValue(
    text: value.text.replaceRange(sel.start, sel.end, text),
    selection: TextSelection.collapsed(offset: sel.start + text.length),
  );
}

/// Asks to confirm a moderation action, with an optional reason. Returns
/// the reason ('' for none), or null when cancelled.
Future<String?> _askReason(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
}) {
  if (!context.mounted) return Future.value();
  return showDialog<String>(
    context: context,
    builder: (_) => _ReasonDialog(title: title, body: body, action: action),
  );
}

class _ReasonDialog extends StatefulWidget {
  final String title;
  final String body;
  final String action;

  const _ReasonDialog({
    required this.title,
    required this.body,
    required this.action,
  });

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _confirm() => Navigator.pop(context, _reason.text.trim());

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.body),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            textCapitalization: TextCapitalization.sentences,
            onSubmitted: (_) => _confirm(),
            decoration: const InputDecoration(labelText: 'Reason (optional)'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.danger),
          onPressed: _confirm,
          child: Text(widget.action),
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;

  const _Chip({required this.icon, required this.label, this.color});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final fg = color ?? c.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: c.selected.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: color ?? c.text,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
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
