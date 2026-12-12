import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../calls/rtc_membership.dart';
import '../rooms/assign_role_page.dart' show roleName;
import '../theme/dampchat_theme.dart';
import '../widgets/hover_ink.dart';
import 'message_row.dart';
import 'room_event_sheet.dart';

/// Event types that the timeline can show as room events (when Settings ›
/// Appearance › Show room events is on): things that happened in the room
/// that aren't messages.
const roomEventTypes = {
  EventTypes.RoomCreate,
  EventTypes.RoomMember,
  EventTypes.RoomName,
  EventTypes.RoomTopic,
  EventTypes.RoomAvatar,
  EventTypes.RoomPowerLevels,
  EventTypes.RoomPinnedEvents,
  EventTypes.Encryption,
  EventTypes.RoomJoinRules,
  EventTypes.HistoryVisibility,
  EventTypes.GuestAccess,
  EventTypes.RoomCanonicalAlias,
  EventTypes.RoomTombstone,
  EventTypes.SpaceChild,
  EventTypes.SpaceParent,
  'm.room.server_acl',
  'im.ponies.room_emotes',
  'm.image_pack',
  callMemberType,
  EventTypes.CallInvite,
};

/// Whether [event] shows as a room event line: one of [roomEventTypes]
/// that actually changed something worth saying.
bool isShownRoomEvent(Event event) =>
    roomEventTypes.contains(event.type) &&
    !event.redacted &&
    describeRoomEvent(event) != null;

/// What a room event line says, and its icon.
class RoomEventText {
  final String text;
  final IconData icon;

  const RoomEventText(this.text, this.icon);
}

String _name(Room room, String userId) =>
    room.unsafeGetUserFromMemoryOrFallback(userId).calcDisplayname();

String _quote(String s) {
  final oneLine = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return '“${oneLine.length > 120 ? '${oneLine.substring(0, 119)}…' : oneLine}”';
}

String? _str(Map<String, Object?>? m, String key) {
  final v = m?[key];
  return v is String && v.isNotEmpty ? v : null;
}

String _withReason(String text, Map<String, Object?> content) {
  final reason = _str(content, 'reason');
  return reason == null ? text : '$text: ${_quote(reason)}';
}

/// Describes [event] in a sentence ("Sam renamed the room to “Plans”"), or
/// null when it's not a room event or changed nothing visible (a member
/// event that only refreshed the same name and picture, say).
RoomEventText? describeRoomEvent(Event event) {
  final room = event.room;
  final sender = _name(room, event.senderId);
  final content = event.content;
  final prev = event.prevContent;
  final place = room.isSpace ? 'space' : 'room';
  switch (event.type) {
    case EventTypes.RoomCreate:
      return RoomEventText('$sender created the $place', Icons.flag_outlined);
    case EventTypes.RoomMember:
      return _member(event, sender);
    case EventTypes.RoomName:
      final name = _str(content, 'name');
      return RoomEventText(
        name == null
            ? '$sender removed the $place name'
            : '$sender renamed the $place to ${_quote(name)}',
        Icons.edit_outlined,
      );
    case EventTypes.RoomTopic:
      final topic = _str(content, 'topic');
      return RoomEventText(
        topic == null
            ? '$sender removed the topic'
            : '$sender changed the topic to ${_quote(topic)}',
        Icons.short_text,
      );
    case EventTypes.RoomAvatar:
      return RoomEventText(
        _str(content, 'url') == null
            ? '$sender removed the $place picture'
            : '$sender changed the $place picture',
        Icons.image_outlined,
      );
    case EventTypes.RoomPowerLevels:
      return _powerLevels(event, sender, place);
    case EventTypes.RoomPinnedEvents:
      final now = (content['pinned'] as List?)?.cast<Object?>() ?? const [];
      final before = (prev?['pinned'] as List?)?.cast<Object?>() ?? const [];
      final added = now.where((e) => !before.contains(e)).length;
      final removed = before.where((e) => !now.contains(e)).length;
      if (added == 0 && removed == 0) return null;
      final String text;
      if (removed == 0) {
        text = added == 1
            ? '$sender pinned a message'
            : '$sender pinned $added messages';
      } else if (added == 0) {
        text = removed == 1
            ? '$sender unpinned a message'
            : '$sender unpinned $removed messages';
      } else {
        text = '$sender changed the pinned messages';
      }
      return RoomEventText(text, Icons.push_pin_outlined);
    case EventTypes.Encryption:
      return RoomEventText(
        '$sender turned on end-to-end encryption',
        Icons.lock_outline,
      );
    case EventTypes.RoomJoinRules:
      final rule = _str(content, 'join_rule');
      if (rule == _str(prev, 'join_rule')) return null;
      final what = switch (rule) {
        'public' => 'made the $place public: anyone can join',
        'invite' => 'made the $place invite only',
        'knock' => 'let people ask to join the $place',
        'restricted' => 'let members of a space join the $place',
        'knock_restricted' =>
          'let members of a space join and others ask to join',
        _ => 'changed who can join the $place',
      };
      return RoomEventText('$sender $what', Icons.door_front_door_outlined);
    case EventTypes.HistoryVisibility:
      final who = switch (_str(content, 'history_visibility')) {
        'world_readable' => 'anyone',
        'shared' => 'all members, including new ones',
        'invited' => 'members, from when they were invited',
        'joined' => 'members, from when they joined',
        _ => null,
      };
      return RoomEventText(
        who == null
            ? '$sender changed who can read past messages'
            : '$sender made past messages visible to $who',
        Icons.history,
      );
    case EventTypes.GuestAccess:
      return RoomEventText(
        _str(content, 'guest_access') == 'can_join'
            ? '$sender let guests join'
            : '$sender stopped guests from joining',
        Icons.person_outline,
      );
    case EventTypes.RoomCanonicalAlias:
      final alias = _str(content, 'alias');
      if (alias == _str(prev, 'alias')) {
        return RoomEventText(
          '$sender changed the $place’s other addresses',
          Icons.alternate_email,
        );
      }
      return RoomEventText(
        alias == null
            ? '$sender removed the $place address'
            : '$sender set the $place address to $alias',
        Icons.alternate_email,
      );
    case EventTypes.RoomTombstone:
      return RoomEventText(
        '$sender upgraded the $place to a new version',
        Icons.upgrade,
      );
    case EventTypes.SpaceChild:
      final child = event.stateKey;
      if (child == null) return null;
      final childRoom = room.client.getRoomById(child);
      final childName = childRoom == null
          ? 'a room'
          : _quote(childRoom.getLocalizedDisplayname());
      final added =
          content['via'] is List && (content['via'] as List).isNotEmpty;
      final wasAdded =
          prev?['via'] is List && (prev!['via'] as List).isNotEmpty;
      if (added == wasAdded) return null;
      return RoomEventText(
        added
            ? '$sender added $childName to the space'
            : '$sender removed $childName from the space',
        Icons.workspaces_outline,
      );
    case EventTypes.SpaceParent:
      final parent = event.stateKey;
      if (parent == null) return null;
      final parentRoom = room.client.getRoomById(parent);
      final parentName = parentRoom == null
          ? 'a space'
          : _quote(parentRoom.getLocalizedDisplayname());
      final linked =
          content['via'] is List && (content['via'] as List).isNotEmpty;
      return RoomEventText(
        linked
            ? '$sender listed this room in $parentName'
            : '$sender unlisted this room from $parentName',
        Icons.workspaces_outline,
      );
    case 'm.room.server_acl':
      return RoomEventText(
        '$sender changed which servers can take part',
        Icons.dns_outlined,
      );
    case 'im.ponies.room_emotes':
    case 'm.image_pack':
      return RoomEventText(
        '$sender updated the $place’s custom emoji',
        Icons.emoji_emotions_outlined,
      );
    case EventTypes.CallInvite:
      return RoomEventText('$sender started a call', Icons.call_outlined);
    case callMemberType:
      bool inCall(Map<String, Object?>? c) {
        if (c == null || c.isEmpty) return false;
        final list = c['memberships'];
        if (list is List) return list.isNotEmpty;
        return true;
      }
      final now = inCall(content);
      if (now == inCall(prev)) return null;
      return RoomEventText(
        now ? '$sender joined the call' : '$sender left the call',
        now ? Icons.videocam_outlined : Icons.videocam_off_outlined,
      );
  }
  return null;
}

RoomEventText? _member(Event event, String sender) {
  final room = event.room;
  final content = event.content;
  final prev = event.prevContent;
  final target = event.stateKey ?? event.senderId;
  final now = _str(content, 'membership');
  final before = _str(prev, 'membership') ?? 'leave';
  final self = target == event.senderId;
  // The name they have after this event, or had before it.
  final name =
      _str(content, 'displayname') ??
      _str(prev, 'displayname') ??
      _name(room, target);
  switch (now) {
    case 'join':
      if (before != 'join') {
        return RoomEventText('$name joined', Icons.login);
      }
      final oldName = _str(prev, 'displayname');
      final newName = _str(content, 'displayname');
      final nameChanged = oldName != newName;
      final avatarChanged =
          _str(prev, 'avatar_url') != _str(content, 'avatar_url');
      if (!nameChanged && !avatarChanged) return null;
      final parts = <String>[];
      if (nameChanged) {
        if (newName == null) {
          parts.add('removed their display name');
        } else if (oldName == null) {
          parts.add('set their name to $newName');
        } else {
          parts.add('changed their name to $newName');
        }
      }
      if (avatarChanged) {
        parts.add(
          _str(content, 'avatar_url') == null
              ? 'removed their profile picture'
              : 'changed their profile picture',
        );
      }
      final who = nameChanged ? (oldName ?? target) : name;
      return RoomEventText('$who ${parts.join(' and ')}', Icons.badge_outlined);
    case 'invite':
      if (before == 'invite') return null;
      return RoomEventText(
        _withReason('$sender invited $name', content),
        Icons.person_add_alt,
      );
    case 'knock':
      return RoomEventText(
        _withReason('$name asked to join', content),
        Icons.front_hand_outlined,
      );
    case 'ban':
      return RoomEventText(
        _withReason('$sender banned $name', content),
        Icons.block,
      );
    case 'leave':
      final String text;
      if (self) {
        text = switch (before) {
          'invite' => '$name declined the invite',
          'knock' => '$name withdrew their request to join',
          'leave' => '',
          _ => '$name left',
        };
        if (text.isEmpty) return null;
      } else {
        text = switch (before) {
          'ban' => '$sender unbanned $name',
          'invite' => '$sender withdrew $name’s invite',
          'knock' => '$sender turned down $name’s request to join',
          'leave' => '',
          _ => '$sender removed $name',
        };
        if (text.isEmpty) return null;
      }
      return RoomEventText(_withReason(text, content), Icons.logout);
  }
  return null;
}

RoomEventText _powerLevels(Event event, String sender, String place) {
  final room = event.room;
  final content = event.content;
  final prev = event.prevContent;
  int asInt(Object? v, int fallback) => v is int ? v : fallback;
  Map<String, Object?> users(Map<String, Object?>? m) =>
      (m?['users'] as Map?)?.cast<String, Object?>() ?? const {};
  final nowDefault = asInt(content['users_default'], 0);
  final beforeDefault = asInt(prev?['users_default'], 0);
  final nowUsers = users(content);
  final beforeUsers = users(prev);
  final changes = <String>[];
  for (final id in {...beforeUsers.keys, ...nowUsers.keys}) {
    final was = asInt(beforeUsers[id], beforeDefault);
    final is_ = asInt(nowUsers[id], nowDefault);
    if (was == is_) continue;
    changes.add('${_name(room, id)} ${_article(roleName(is_))}');
  }
  if (prev == null && changes.length > 1) {
    // The room's first power levels: list nobody.
    return RoomEventText(
      '$sender set up roles for the $place',
      Icons.shield_outlined,
    );
  }
  if (changes.isEmpty) {
    return RoomEventText(
      '$sender changed what each role can do',
      Icons.shield_outlined,
    );
  }
  final String list;
  if (changes.length == 1) {
    list = changes.single;
  } else if (changes.length <= 3) {
    list =
        '${changes.sublist(0, changes.length - 1).join(', ')} and '
        '${changes.last}';
  } else {
    list = '${changes.take(2).join(', ')} and ${changes.length - 2} others';
  }
  return RoomEventText('$sender made $list', Icons.shield_outlined);
}

String _article(String role) =>
    RegExp('^[AEIOU]').hasMatch(role) ? 'an $role' : 'a $role';

/// One room event, as a small muted centered line between messages.
/// Tapping it opens its details (see [showRoomEventDetails]).
class RoomEventLine extends StatelessWidget {
  final Event event;
  final MessageListScope scope;

  const RoomEventLine({required this.event, required this.scope, super.key});

  @override
  Widget build(BuildContext context) {
    final d = describeRoomEvent(event);
    if (d == null) return const SizedBox.shrink();
    return _TappableLine(
      onTap: () => showRoomEventDetails(context, event, scope),
      child: _Line(icon: d.icon, text: d.text, time: event.originServerTs),
    );
  }
}

/// A line with a hover highlight that hugs its text.
class _TappableLine extends StatelessWidget {
  final VoidCallback onTap;
  final Widget child;
  final String? semanticsLabel;
  final bool? expanded;

  const _TappableLine({
    required this.onTap,
    required this.child,
    this.semanticsLabel,
    this.expanded,
  });

  @override
  Widget build(BuildContext context) => Center(
    child: Semantics(
      button: true,
      expanded: expanded,
      label: semanticsLabel,
      child: HoverInk(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        onSecondaryTapUp: (_) => onTap(),
        child: child,
      ),
    ),
  );
}

/// A run of room events in a row, folded into one line ("Sam joined, Alex
/// changed their name and 3 more") that opens into one line each.
class RoomEventGroup extends StatefulWidget {
  /// Newest first, like the timeline.
  final List<Event> events;
  final MessageListScope scope;

  const RoomEventGroup({required this.events, required this.scope, super.key});

  @override
  State<RoomEventGroup> createState() => _RoomEventGroupState();
}

class _RoomEventGroupState extends State<RoomEventGroup> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final oldestFirst = widget.events.reversed.toList();
    final described = [
      for (final e in oldestFirst)
        if (describeRoomEvent(e) case final d?) (e, d),
    ];
    final c = DampColors.of(context);
    final more = described.length - 2;
    final summary = more <= 0
        ? described.map((x) => x.$2.text).join(', ')
        : '${described.take(2).map((x) => x.$2.text).join(', ')} '
              'and $more more';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TappableLine(
          onTap: () => setState(() => _open = !_open),
          expanded: _open,
          semanticsLabel: _open
              ? 'Hide ${described.length} room events'
              : '${described.length} room events. $summary',
          child: ExcludeSemantics(
            child: _Line(
              icon: _open ? Icons.unfold_less : Icons.unfold_more,
              text: _open
                  ? '${described.length} room events'
                  : '${described.length} room events: $summary',
              time: widget.events.first.originServerTs,
              iconColor: c.accent,
            ),
          ),
        ),
        if (_open)
          for (final (e, d) in described)
            _TappableLine(
              onTap: () => showRoomEventDetails(context, e, widget.scope),
              child: _Line(icon: d.icon, text: d.text, time: e.originServerTs),
            ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  final IconData icon;
  final String text;
  final DateTime time;
  final Color? iconColor;

  const _Line({
    required this.icon,
    required this.text,
    required this.time,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final clock = TimeOfDay.fromDateTime(time).format(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 14, color: iconColor ?? c.muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted, fontSize: 12.5),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            clock,
            style: TextStyle(
              color: c.muted.withValues(alpha: 0.7),
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}
