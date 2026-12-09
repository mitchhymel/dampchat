import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import 'explore_rooms_page.dart';
import 'knocks.dart';

/// Room versions the server can create, newest first, and its default.
typedef RoomVersions = ({List<String> stable, String? defaultVersion});

/// Compares room versions numerically where they're numbers ("10" > "9").
int compareRoomVersions(String a, String b) {
  final na = int.tryParse(a), nb = int.tryParse(b);
  if (na != null && nb != null) return na.compareTo(nb);
  if (na != null) return -1;
  if (nb != null) return 1;
  return a.compareTo(b);
}

Future<RoomVersions> fetchRoomVersions(Client client) async {
  final caps = await client.getCapabilities();
  final versions = caps.mRoomVersions;
  final stable = [
    for (final e
        in versions?.available.entries ??
            <MapEntry<String, RoomVersionAvailable>>[])
      if (e.value == RoomVersionAvailable.stable) e.key,
  ]..sort((a, b) => compareRoomVersions(b, a));
  return (stable: stable, defaultVersion: versions?.default$);
}

/// The room this one was upgraded from (`predecessor` in `m.room.create`).
String? predecessorRoomId(Room room) {
  final p = room
      .getState(EventTypes.RoomCreate)
      ?.content
      .tryGetMap<String, Object?>('predecessor');
  return p?.tryGet<String>('room_id');
}

/// Whether the user can upgrade [room]: sending the tombstone is what the
/// power levels control.
bool canUpgradeRoom(Room room) =>
    room.membership == Membership.join &&
    room.canChangeStateEvent(EventTypes.RoomTombstone);

/// Joins (if needed) the room that replaced [room] and returns its ID.
Future<String> joinReplacementRoom(Room room) async {
  final tombstone = room.getState(EventTypes.RoomTombstone);
  final newId = room.extinctInformations?.replacementRoom ?? '';
  if (newId.isEmpty) throw Exception('No replacement room given');
  final existing = room.client.getRoomById(newId);
  if (existing?.membership == Membership.join) return newId;
  final via = <String>{
    ?tombstone?.senderId.domain,
    ?room.client.userID?.domain,
  }.toList();
  final id = await room.client.joinRoom(newId, via: via);
  await room.client.waitForRoomInSync(id, join: true);
  return id;
}

/// Asks which version to upgrade to, then upgrades [room]: the server
/// makes a new room with the same settings and closes the old one with a
/// tombstone that points to it. Optionally invites the old room's members
/// and swaps the room in its spaces. Returns the new room's ID.
Future<String?> showUpgradeRoomDialog(BuildContext context, Room room) async {
  final messenger = ScaffoldMessenger.of(context);
  RoomVersions versions;
  try {
    versions = await fetchRoomVersions(room.client);
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Could not get room versions: $e')),
    );
    return null;
  }
  if (!context.mounted) return null;
  final choice = await showDialog<_UpgradeChoice>(
    context: context,
    builder: (_) => _UpgradeDialog(room: room, versions: versions),
  );
  if (choice == null) return null;
  try {
    final newId = await room.client.upgradeRoom(room.id, choice.version);
    await room.client.waitForRoomInSync(newId, join: true);
    final newRoom = room.client.getRoomById(newId);
    if (choice.invite && newRoom != null) {
      final members = await room.requestParticipants([Membership.join]);
      for (final m in members) {
        if (m.id == room.client.userID) continue;
        try {
          await newRoom.invite(m.id);
        } catch (e) {
          Logs().w('Could not invite ${m.id} to the upgraded room', e);
        }
      }
    }
    if (choice.updateSpaces) {
      for (final parent in room.spaceParents) {
        final space = room.client.getRoomById(parent.roomId ?? '');
        if (space == null ||
            !space.isSpace ||
            !space.canChangeStateEvent(EventTypes.SpaceChild)) {
          continue;
        }
        final old = space.spaceChildren
            .where((c) => c.roomId == room.id)
            .firstOrNull;
        try {
          await space.setSpaceChild(
            newId,
            order: old?.order.isEmpty ?? true ? null : old!.order,
            suggested: old?.suggested,
          );
          await space.removeSpaceChild(room.id);
        } catch (e) {
          Logs().w('Could not move the upgraded room in ${space.id}', e);
        }
      }
    }
    messenger.showSnackBar(
      SnackBar(content: Text('Upgraded to version ${choice.version}')),
    );
    return newId;
  } on MatrixException catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Could not upgrade: ${e.errorMessage}')),
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not upgrade: $e')));
  }
  return null;
}

class _UpgradeChoice {
  final String version;
  final bool invite;
  final bool updateSpaces;
  const _UpgradeChoice(this.version, this.invite, this.updateSpaces);
}

class _UpgradeDialog extends StatefulWidget {
  final Room room;
  final RoomVersions versions;

  const _UpgradeDialog({required this.room, required this.versions});

  @override
  State<_UpgradeDialog> createState() => _UpgradeDialogState();
}

class _UpgradeDialogState extends State<_UpgradeDialog> {
  late String? _version;
  late bool _invite;
  bool _updateSpaces = true;

  Room get room => widget.room;

  @override
  void initState() {
    super.initState();
    final current = room.roomVersion;
    final newer = widget.versions.stable.where(
      (v) => current == null || compareRoomVersions(v, current) > 0,
    );
    final def = widget.versions.defaultVersion;
    _version = def != null && newer.contains(def)
        ? def
        : newer.firstOrNull ?? widget.versions.stable.firstOrNull;
    // Members of a public room can just join the new one; private rooms
    // need invites.
    _invite = room.joinRules != JoinRules.public;
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final noun = room.isSpace ? 'space' : 'room';
    final hasSpaces = room.spaceParents.isNotEmpty;
    return AlertDialog(
      title: Text('Upgrade $noun'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Upgrading makes a new $noun on a newer version with the same '
              'name, settings and roles, and closes this one with a link to '
              'it. Messages stay here and aren\'t copied. Everyone has to '
              'join the new $noun. This can\'t be undone.',
            ),
            const SizedBox(height: 12),
            Text(
              'Current version: ${room.roomVersion ?? 'unknown'}',
              style: TextStyle(color: c.muted),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _version,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'New version',
              ),
              items: [
                for (final v in widget.versions.stable)
                  DropdownMenuItem(
                    value: v,
                    child: Text(
                      v == widget.versions.defaultVersion
                          ? '$v (recommended)'
                          : v,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _version = v),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _invite,
              onChanged: (v) => setState(() => _invite = v ?? false),
              title: const Text('Invite everyone to the new one'),
            ),
            if (hasSpaces)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _updateSpaces,
                onChanged: (v) => setState(() => _updateSpaces = v ?? false),
                title: const Text('Swap it in for this one in its spaces'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.danger),
          onPressed: _version == null
              ? null
              : () => Navigator.pop(
                  context,
                  _UpgradeChoice(
                    _version!,
                    _invite,
                    _updateSpaces && hasSpaces,
                  ),
                ),
          child: const Text('Upgrade'),
        ),
      ],
    );
  }
}

/// Takes the composer's place in a room that was upgraded (it has a
/// tombstone): says so, with a button to the new room.
class ReplacedRoomBanner extends StatefulWidget {
  final Room room;
  final ValueChanged<String>? onOpenRoom;

  const ReplacedRoomBanner({required this.room, this.onOpenRoom, super.key});

  @override
  State<ReplacedRoomBanner> createState() => _ReplacedRoomBannerState();
}

class _ReplacedRoomBannerState extends State<ReplacedRoomBanner> {
  bool _busy = false;

  Future<void> _go() async {
    setState(() => _busy = true);
    try {
      final id = await joinReplacementRoom(widget.room);
      widget.onOpenRoom?.call(id);
    } on MatrixException catch (e) {
      if (e.error != MatrixError.M_FORBIDDEN || !mounted) rethrow;
      await _notAllowed();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not join the new room: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The new room didn't let us in: upgrades copy the join rule, so an
  /// invite-only or knock room stays closed to people who weren't invited.
  /// Offer to ask to join where the rule allows it.
  Future<void> _notAllowed() async {
    final client = widget.room.client;
    final newId = widget.room.extinctInformations?.replacementRoom ?? '';
    final preview = await fetchRoomPreview(client, newId);
    if (!mounted) return;
    if (preview != null && isKnockable(preview.joinRule)) {
      final id = await showRoomPreviewSheet(context, client, preview);
      if (id != null) widget.onOpenRoom?.call(id);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'The new room is invite-only. Ask someone in it to invite you.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final info = widget.room.extinctInformations;
    final reason = info?.body.trim() ?? '';
    final joined =
        widget.room.client
            .getRoomById(info?.replacementRoom ?? '')
            ?.membership ==
        Membership.join;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.input,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.divider),
      ),
      child: Row(
        children: [
          Icon(Icons.upgrade, color: c.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This ${widget.room.isSpace ? 'space' : 'room'} has been '
                  'replaced and is no longer active.',
                  style: TextStyle(color: c.text, fontWeight: FontWeight.w600),
                ),
                if (reason.isNotEmpty)
                  Text(reason, style: TextStyle(color: c.muted, fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            onPressed: _busy || widget.onOpenRoom == null ? null : _go,
            child: Text(joined ? 'Go to new room' : 'Join new room'),
          ),
        ],
      ),
    );
  }
}
