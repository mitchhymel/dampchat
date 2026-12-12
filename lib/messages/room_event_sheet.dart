import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../moderation/report.dart';
import '../rooms/assign_role_page.dart' show roleName;
import '../theme/dampchat_theme.dart';
import 'message_row.dart';
import 'message_source.dart';
import 'pinned_messages.dart';
import '../widgets/mxc_avatar.dart';
import 'room_events.dart';

/// One field a room event changed, for the details view.
class RoomEventChange {
  final String label;

  /// Null when the field wasn't set before (or after).
  final String? before;
  final String? after;

  /// When the field is about a person (a role in power levels), their ID,
  /// so the row can open their profile.
  final String? userId;

  const RoomEventChange(this.label, this.before, this.after, {this.userId});
}

/// Power level keys in words.
const _powerLabels = {
  'ban': 'Ban people',
  'kick': 'Remove people',
  'invite': 'Invite people',
  'redact': 'Remove others’ messages',
  'events_default': 'Send messages',
  'state_default': 'Change settings',
  'users_default': 'Role of new members',
  'notifications.room': 'Notify everyone (@room)',
};

/// Event types in power levels' `events`, in words.
const _eventLabels = {
  EventTypes.RoomName: 'change the name',
  EventTypes.RoomTopic: 'change the topic',
  EventTypes.RoomAvatar: 'change the picture',
  EventTypes.RoomPowerLevels: 'change roles',
  EventTypes.RoomPinnedEvents: 'pin messages',
  EventTypes.RoomCanonicalAlias: 'change the address',
  EventTypes.HistoryVisibility: 'change who can read history',
  EventTypes.RoomJoinRules: 'change who can join',
  EventTypes.Encryption: 'turn on encryption',
  EventTypes.RoomTombstone: 'upgrade the room',
  EventTypes.SpaceChild: 'add rooms to the space',
  EventTypes.Reaction: 'react',
  EventTypes.Redaction: 'remove their own messages',
  'm.room.server_acl': 'change server access',
};

const _memberLabels = {
  'membership': 'Membership',
  'displayname': 'Display name',
  'avatar_url': 'Profile picture',
  'reason': 'Reason',
  'is_direct': 'Direct chat',
};

/// Content values flattened to dotted keys ("users.@bob:x" → "50"), two
/// levels deep. Lists become their items joined by commas.
Map<String, String> _flatten(Map<String, Object?>? m, [String prefix = '']) {
  final out = <String, String>{};
  if (m == null) return out;
  for (final MapEntry(:key, :value) in m.entries) {
    final k = prefix.isEmpty ? key : '$prefix.$key';
    if (value is Map && prefix.isEmpty) {
      out.addAll(_flatten(value.cast<String, Object?>(), k));
    } else if (value is List) {
      out[k] = value.map((v) => '$v').join(', ');
    } else if (value != null) {
      out[k] = value is Map ? '{…}' : '$value';
    }
  }
  return out;
}

/// What [event] changed, field by field, before → after (from its
/// `prev_content`). Fields that stayed the same are left out.
List<RoomEventChange> roomEventChanges(Event event) {
  final room = event.room;
  final type = event.type;
  final now = event.content;
  final prev = event.prevContent;

  if (type == EventTypes.RoomPinnedEvents) {
    final a = (now['pinned'] as List?)?.length ?? 0;
    final b = (prev?['pinned'] as List?)?.length ?? 0;
    return [
      RoomEventChange('Pinned messages', prev == null ? null : '$b', '$a'),
    ];
  }

  final after = _flatten(now);
  final before = _flatten(prev);
  final changes = <RoomEventChange>[];
  final isPower = type == EventTypes.RoomPowerLevels;
  final usersDefault = (now['users_default'] as int?) ?? 0;
  final prevUsersDefault = (prev?['users_default'] as int?) ?? 0;
  for (final key in {...before.keys, ...after.keys}) {
    var b = before[key];
    var a = after[key];
    if (a == b) continue;
    var label = key;
    String? userId;
    if (isPower) {
      if (key.startsWith('users.')) {
        userId = key.substring(6);
        label = room
            .unsafeGetUserFromMemoryOrFallback(userId)
            .calcDisplayname();
        // A user missing from the map has the default level.
        b = roleName(int.tryParse(b ?? '') ?? prevUsersDefault);
        a = roleName(int.tryParse(a ?? '') ?? usersDefault);
        if (a == b) continue;
      } else {
        if (key.startsWith('events.')) {
          final t = key.substring(7);
          label = 'Who can ${_eventLabels[t] ?? t}';
        } else {
          label = _powerLabels[key] ?? key;
        }
        String role(String? v) =>
            v == null ? 'default' : roleName(int.tryParse(v) ?? 0);
        b = prev == null ? null : role(b);
        a = role(a);
      }
    } else if (type == EventTypes.RoomMember) {
      label = _memberLabels[key] ?? key;
    } else {
      label = switch (key) {
        'name' => 'Name',
        'topic' => 'Topic',
        'url' => 'Picture',
        'alias' => 'Address',
        'alt_aliases' => 'Other addresses',
        'join_rule' => 'Who can join',
        'history_visibility' => 'Who can read history',
        'guest_access' => 'Guest access',
        'algorithm' => 'Encryption',
        'creator' => 'Creator',
        'room_version' => 'Room version',
        'replacement_room' => 'New room',
        'body' => 'Message',
        _ => key,
      };
    }
    // Pictures are mxc:// links: say whether there is one.
    if (key.endsWith('url') || key == 'url') {
      b = b == null ? null : 'Set';
      a = a == null ? null : (b == null ? 'Set' : 'Changed');
    }
    changes.add(RoomEventChange(label, b, a, userId: userId));
  }
  return changes;
}

/// Event IDs [event] (an `m.room.pinned_events` change) pinned and
/// unpinned, newest pin first.
({List<String> added, List<String> removed}) pinChanges(Event event) {
  List<String> ids(Map<String, Object?>? m) =>
      (m?['pinned'] as List?)?.whereType<String>().toList() ?? const [];
  final now = ids(event.content);
  final before = ids(event.prevContent);
  return (
    added: now.where((id) => !before.contains(id)).toList().reversed.toList(),
    removed: before.where((id) => !now.contains(id)).toList(),
  );
}

/// The picture before and after a room picture or profile picture
/// change, or null when [event] didn't change one.
(Uri?, Uri?)? pictureChange(Event event) {
  final key = switch (event.type) {
    EventTypes.RoomAvatar => 'url',
    EventTypes.RoomMember => 'avatar_url',
    _ => null,
  };
  if (key == null) return null;
  Uri? mxc(Map<String, Object?>? m) {
    final v = m?[key];
    return v is String && v.isNotEmpty ? Uri.tryParse(v) : null;
  }

  final before = mxc(event.prevContent);
  final after = mxc(event.content);
  if (before == after) return null;
  // A member who just joined with a picture didn't change it.
  if (event.type == EventTypes.RoomMember &&
      event.prevContent?['membership'] != 'join') {
    return null;
  }
  return (before, after);
}

/// Room event types that "Change it back" can restore from `prev_content`.
/// Membership, roles, creation, encryption and upgrades are left to their
/// own screens (or can't be undone at all).
const _revertible = {
  EventTypes.RoomName,
  EventTypes.RoomTopic,
  EventTypes.RoomAvatar,
  EventTypes.RoomJoinRules,
  EventTypes.HistoryVisibility,
  EventTypes.GuestAccess,
  EventTypes.RoomCanonicalAlias,
  EventTypes.RoomPinnedEvents,
};

/// Whether [event] is still the room's current value for its type and
/// state key (not overridden by a later change).
bool isCurrentState(Event event) {
  final key = event.stateKey;
  if (key == null) return false;
  final current = event.room.getState(event.type, key);
  return current is Event && current.eventId == event.eventId;
}

/// Whether the user may put the previous value back.
bool canRevert(Event event) =>
    _revertible.contains(event.type) &&
    event.prevContent != null &&
    isCurrentState(event) &&
    event.room.canChangeStateEvent(event.type);

String eventLink(Event event) =>
    'https://matrix.to/#/${Uri.encodeComponent(event.room.id)}/'
    '${Uri.encodeComponent(event.eventId)}';

/// Opens the details of a room event: what happened, who did it and when,
/// each field before and after, and what the user can do about it (open
/// the people involved, change it back, copy a link, view source, report,
/// remove).
Future<void> showRoomEventDetails(
  BuildContext context,
  Event event,
  MessageListScope scope,
) {
  final c = DampColors.of(context);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: c.sidebar,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) =>
        _RoomEventSheet(event: event, scope: scope, hostContext: context),
  );
}

class _RoomEventSheet extends StatelessWidget {
  final Event event;
  final MessageListScope scope;
  final BuildContext hostContext;

  const _RoomEventSheet({
    required this.event,
    required this.scope,
    required this.hostContext,
  });

  Room get room => event.room;

  void _snack(String text) {
    if (!hostContext.mounted) return;
    ScaffoldMessenger.of(hostContext)
        .showSnackBar(SnackBar(content: Text(text)));
  }

  void _closeThen(BuildContext context, void Function(BuildContext) action) {
    Navigator.pop(context);
    if (hostContext.mounted) action(hostContext);
  }

  Future<void> _copy(String text, String done) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) return;
    _snack(done);
  }

  Future<bool> _confirm(
    BuildContext host, {
    required String title,
    required String body,
    required String action,
    bool danger = false,
  }) async {
    final c = DampColors.of(host);
    final ok = await showDialog<bool>(
      context: host,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: danger
                ? FilledButton.styleFrom(backgroundColor: c.danger)
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _revert(BuildContext host) async {
    final ok = await _confirm(
      host,
      title: 'Change it back?',
      body:
          'This puts back what it was before this change, for everyone in '
          'the ${room.isSpace ? 'space' : 'room'}.',
      action: 'Change back',
    );
    if (!ok) return;
    try {
      await room.client.setRoomStateWithKey(
        room.id,
        event.type,
        event.stateKey ?? '',
        event.prevContent ?? const {},
      );
    } catch (e) {
      _snack("Couldn't change it back: $e");
    }
  }

  Future<void> _remove(BuildContext host) async {
    final current = isCurrentState(event);
    final ok = await _confirm(
      host,
      title: 'Remove this event?',
      body:
          'Its details are removed for everyone. '
          '${current ? 'It is still the current setting, so removing it can '
                    'also reset that setting. ' : ''}'
          "This can't be undone.",
      action: 'Remove',
      danger: true,
    );
    if (!ok) return;
    try {
      await event.redactEvent();
    } catch (e) {
      _snack("Couldn't remove the event: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final d = describeRoomEvent(event);
    final changes = roomEventChanges(event);
    final me = room.client.userID;
    final target = event.type == EventTypes.RoomMember ? event.stateKey : null;
    final spaceChild = event.type == EventTypes.SpaceChild
        ? room.client.getRoomById(event.stateKey ?? '')
        : event.type == EventTypes.SpaceParent
        ? room.client.getRoomById(event.stateKey ?? '')
        : null;
    final replacement = event.type == EventTypes.RoomTombstone
        ? event.content.tryGet<String>('replacement_room')
        : null;
    final small = TextStyle(color: c.muted, fontSize: 12.5);
    final pins = event.type == EventTypes.RoomPinnedEvents
        ? pinChanges(event)
        : (added: const <String>[], removed: const <String>[]);
    void jumpTo(String id) => _closeThen(context, (_) => scope.onJumpTo(id));

    Widget tile(
      IconData icon,
      String label,
      VoidCallback onTap, {
      Color? color,
    }) => ListTile(
      dense: true,
      leading: Icon(icon, color: color ?? c.text),
      title: Text(label, style: TextStyle(color: color ?? c.text)),
      onTap: onTap,
    );

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          color: c.muted,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    );

    Widget field(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 110, child: Text(label, style: small)),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(color: c.text, fontSize: 13),
            ),
          ),
        ],
      ),
    );

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (d != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(d.icon, size: 20, color: c.accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          d.text,
                          style: TextStyle(
                            color: c.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              MessageInfoHeader(
                event: event,
                scope: scope,
                onOpenSender: () => _closeThen(
                  context,
                  (host) => scope.showSender(host, event),
                ),
              ),
              if (pictureChange(event) case (final before, final after))
                _PictureChange(
                  client: room.client,
                  before: before,
                  after: after,
                  name: event.type == EventTypes.RoomMember
                      ? (event.content.tryGet<String>('displayname') ??
                            event.stateKey ??
                            '')
                      : room.getLocalizedDisplayname(),
                ),
              if (changes.isNotEmpty) ...[
                heading('What changed'),
                for (final ch in changes)
                  _ChangeRow(
                    change: ch,
                    onTap: ch.userId == null
                        ? null
                        : () => _closeThen(
                            context,
                            (host) => scope.showUser(host, room, ch.userId!),
                          ),
                  ),
              ],
              if (event.stateKey != null && isCurrentState(event) == false)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    'This has been changed again since.',
                    style: small.copyWith(fontStyle: FontStyle.italic),
                  ),
                ),
              for (final (label, ids) in [
                (
                  pins.added.length == 1 ? 'Pinned message' : 'Pinned messages',
                  pins.added,
                ),
                (
                  pins.removed.length == 1
                      ? 'Unpinned message'
                      : 'Unpinned messages',
                  pins.removed,
                ),
              ])
                if (ids.isNotEmpty) ...[
                  heading(label),
                  for (final id in ids)
                    _PinnedPreview(
                      key: ValueKey(id),
                      room: room,
                      eventId: id,
                      onTap: () => jumpTo(id),
                    ),
                ],
              heading('Details'),
              field('Type', event.type),
              if (event.stateKey case final key? when key.isNotEmpty)
                field('State key', key),
              field('Event ID', event.eventId),
              const Divider(height: 16),
              if (target != null && target != event.senderId)
                tile(
                  Icons.person_outline,
                  target == me
                      ? 'View your profile'
                      : 'View ${room.unsafeGetUserFromMemoryOrFallback(target).calcDisplayname()}’s profile',
                  () => _closeThen(
                    context,
                    (host) => scope.showUser(host, room, target),
                  ),
                ),
              if (spaceChild != null &&
                  spaceChild.membership == Membership.join &&
                  scope.onOpenRoom != null)
                tile(
                  Icons.open_in_new,
                  'Open ${spaceChild.getLocalizedDisplayname()}',
                  () => _closeThen(
                    context,
                    (_) => scope.onOpenRoom!(spaceChild.id),
                  ),
                ),
              if (replacement != null && scope.onOpenRoom != null)
                tile(
                  Icons.upgrade,
                  'Go to the new room',
                  () => _closeThen(
                    context,
                    (_) => scope.onOpenRoom!(replacement),
                  ),
                ),
              for (final id in [...pins.added, ...pins.removed])
                tile(
                  Icons.move_down,
                  pins.added.length + pins.removed.length == 1
                      ? (pins.added.contains(id)
                            ? 'Jump to pinned message'
                            : 'Jump to unpinned message')
                      : 'Jump to ${pins.added.contains(id) ? 'pinned' : 'unpinned'} '
                            'message ${[...pins.added, ...pins.removed].indexOf(id) + 1}',
                  () => jumpTo(id),
                ),
              if (canRevert(event))
                tile(
                  Icons.undo,
                  'Change it back',
                  () => _closeThen(context, _revert),
                ),
              tile(
                Icons.link,
                'Copy link to event',
                () => _closeThen(
                  context,
                  (_) => _copy(eventLink(event), 'Link copied'),
                ),
              ),
              tile(
                Icons.tag,
                'Copy event ID',
                () => _closeThen(
                  context,
                  (_) => _copy(event.eventId, 'Event ID copied'),
                ),
              ),
              tile(
                Icons.code,
                'View source',
                () => _closeThen(
                  context,
                  (host) => showMessageSource(host, event),
                ),
              ),
              if (event.senderId != me && event.status.isSent)
                tile(
                  Icons.flag_outlined,
                  'Report',
                  () => _closeThen(
                    context,
                    (host) => showReportDialog(host, ReportMessage(event)),
                  ),
                  color: c.danger,
                ),
              if (event.canRedact &&
                  event.type != EventTypes.RoomCreate &&
                  event.status.isSent)
                tile(
                  Icons.delete_outline,
                  'Remove',
                  () => _closeThen(context, _remove),
                  color: c.danger,
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChangeRow extends StatelessWidget {
  final RoomEventChange change;
  final VoidCallback? onTap;

  const _ChangeRow({required this.change, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final muted = TextStyle(color: c.muted, fontSize: 13);
    final value = TextStyle(color: c.text, fontSize: 13);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            change.label,
            style: TextStyle(
              color: onTap == null ? c.muted : c.link,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: change.before ?? 'not set',
                  style: change.before == null
                      ? muted.copyWith(fontStyle: FontStyle.italic)
                      : muted.copyWith(decoration: TextDecoration.lineThrough),
                ),
                TextSpan(text: '  →  ', style: muted),
                TextSpan(
                  text: change.after ?? 'not set',
                  style: change.after == null
                      ? muted.copyWith(fontStyle: FontStyle.italic)
                      : value,
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(
      onTap: onTap,
      mouseCursor: SystemMouseCursors.click,
      child: row,
    );
  }
}

/// The message a pin event is about, loaded from the server if it isn't in
/// the timeline. Tapping it jumps to it.
class _PinnedPreview extends StatefulWidget {
  final Room room;
  final String eventId;
  final VoidCallback onTap;

  const _PinnedPreview({
    required this.room,
    required this.eventId,
    required this.onTap,
    super.key,
  });

  @override
  State<_PinnedPreview> createState() => _PinnedPreviewState();
}

class _PinnedPreviewState extends State<_PinnedPreview> {
  late final Future<Event?> _event = widget.room
      .getEventById(widget.eventId)
      .then<Event?>((e) => e)
      .catchError((Object _) => null);

  @override
  Widget build(BuildContext context) => FutureBuilder<Event?>(
    future: _event,
    builder: (context, snap) => PinnedMessageTile(
      id: widget.eventId,
      event: snap.data,
      loading: snap.connectionState != ConnectionState.done,
      onTap: snap.data == null ? null : widget.onTap,
      onUnpin: null,
    ),
  );
}

/// The old and new picture side by side.
class _PictureChange extends StatelessWidget {
  final Client client;
  final Uri? before;
  final Uri? after;
  final String name;

  const _PictureChange({
    required this.client,
    required this.before,
    required this.after,
    required this.name,
  });

  static const _size = 112.0;

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    Widget picture(String label, Uri? mxc) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        mxc == null
            ? Container(
                width: _size,
                height: _size,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.input,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  'No picture',
                  style: TextStyle(color: c.muted, fontStyle: FontStyle.italic),
                ),
              )
            : MxcAvatar(
                key: ValueKey(mxc),
                client: client,
                mxc: mxc,
                name: name,
                size: _size,
                radius: 16,
              ),
        const SizedBox(height: 6),
        Text(label, style: TextStyle(color: c.muted, fontSize: 12.5)),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Semantics(label: 'Picture before', child: picture('Before', before)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Icon(Icons.arrow_forward, color: c.muted),
          ),
          Semantics(label: 'Picture after', child: picture('After', after)),
        ],
      ),
    );
  }
}
