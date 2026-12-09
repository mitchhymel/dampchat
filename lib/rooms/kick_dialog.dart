import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';

/// Whether you can remove [userId] from [room]: you need the kick level and
/// a power level above theirs, and they must be in the room, invited or
/// asking to join.
bool canKickUser(Room room, String userId, Membership? membership) {
  final me = room.client.userID;
  if (userId == me || room.membership != Membership.join) return false;
  if (!room.canKick) return false;
  final theirs = room.getPowerLevelByUserId(userId).level;
  if (theirs == PowerLevel.ownerPowerLevel) return false;
  if (theirs >= room.ownPowerLevel.level) return false;
  return membership == Membership.join ||
      membership == Membership.invite ||
      membership == Membership.knock;
}

/// Asks to confirm removing [userId] from [room], with an optional reason,
/// then kicks them and reports the outcome in a snackbar on [context].
///
/// For a space, the dialog also lists the rooms inside it (and inside its
/// sub-spaces) that they're in and you can remove them from, all ticked, so
/// one confirmation can take them out of the whole space.
Future<void> confirmKick(
  BuildContext context, {
  required Room room,
  required String userId,
  required String name,
  required Membership membership,
}) async {
  // Captured now: the tile that opened this may be gone once they're out.
  final messenger = ScaffoldMessenger.maybeOf(context);
  final invited = membership == Membership.invite;
  final noun = room.isSpace ? 'space' : 'room';
  final result = await showDialog<_KickResult>(
    context: context,
    builder: (_) => _KickDialog(
      room: room,
      userId: userId,
      title: invited ? 'Cancel invite?' : 'Remove $name from this $noun?',
      body: invited
          ? '$name won\'t be able to join ${room.getLocalizedDisplayname()} '
                'with this invite.'
          : '$name will be removed from ${room.getLocalizedDisplayname()}. '
                'They can rejoin if the $noun lets them or they get invited '
                'again.',
      action: invited ? 'Cancel invite' : 'Remove',
      offerChildren: room.isSpace && !invited,
    ),
  );
  if (result == null) return;
  final reason = result.reason.isEmpty ? null : result.reason;
  final client = room.client;

  void snack(String text) =>
      messenger?.showSnackBar(SnackBar(content: Text(text)));

  try {
    await client.kick(room.id, userId, reason: reason);
  } catch (e) {
    snack('Could not remove $name: $e');
    return;
  }
  var failed = 0;
  for (final r in result.rooms) {
    try {
      await client.kick(r.id, userId, reason: reason);
    } catch (e) {
      failed++;
      Logs().w('Could not remove $userId from ${r.id}', e);
    }
  }
  final n = result.rooms.length;
  if (invited) {
    snack('Invite cancelled');
  } else if (n == 0) {
    snack('Removed $name');
  } else if (failed == 0) {
    snack('Removed $name from the space and $n ${n == 1 ? 'room' : 'rooms'}');
  } else {
    snack(
      'Removed $name from the space and ${n - failed} of $n rooms '
      '($failed failed)',
    );
  }
}

class _KickResult {
  final String reason;
  final List<Room> rooms;
  const _KickResult(this.reason, this.rooms);
}

/// The rooms and sub-spaces under [space], at any depth, that you've joined.
List<Room> _descendants(Room space) {
  final client = space.client;
  final seen = <String>{space.id};
  final out = <Room>[];
  final queue = [space];
  while (queue.isNotEmpty) {
    final s = queue.removeAt(0);
    for (final child in s.spaceChildren) {
      final id = child.roomId;
      if (id == null || !seen.add(id)) continue;
      final r = client.getRoomById(id);
      if (r == null || r.membership != Membership.join) continue;
      out.add(r);
      if (r.isSpace) queue.add(r);
    }
  }
  return out;
}

class _KickDialog extends StatefulWidget {
  final Room room;
  final String userId;
  final String title;
  final String body;
  final String action;
  final bool offerChildren;

  const _KickDialog({
    required this.room,
    required this.userId,
    required this.title,
    required this.body,
    required this.action,
    required this.offerChildren,
  });

  @override
  State<_KickDialog> createState() => _KickDialogState();
}

class _KickDialogState extends State<_KickDialog> {
  final _reason = TextEditingController();

  /// Rooms in the space they're in that you can remove them from; null
  /// while loading.
  List<Room>? _children;
  final _picked = <String>{};

  @override
  void initState() {
    super.initState();
    if (widget.offerChildren) {
      _loadChildren();
    } else {
      _children = const [];
    }
  }

  /// Member lists are lazy-loaded, so ask each room for their membership.
  Future<void> _loadChildren() async {
    final out = <Room>[];
    for (final r in _descendants(widget.room)) {
      try {
        final user = await r.requestUser(widget.userId, ignoreErrors: true);
        if (canKickUser(r, widget.userId, user?.membership)) out.add(r);
      } catch (_) {}
    }
    out.sort(
      (a, b) => a.getLocalizedDisplayname().toLowerCase().compareTo(
        b.getLocalizedDisplayname().toLowerCase(),
      ),
    );
    if (!mounted) return;
    setState(() {
      _children = out;
      _picked.addAll(out.map((r) => r.id));
    });
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _confirm() => Navigator.pop(
    context,
    _KickResult(_reason.text.trim(), [
      for (final r in _children ?? const <Room>[])
        if (_picked.contains(r.id)) r,
    ]),
  );

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final children = _children;
    return AlertDialog(
      title: Text(widget.title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.body),
              const SizedBox(height: 12),
              TextField(
                controller: _reason,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _confirm(),
                decoration: const InputDecoration(
                  labelText: 'Reason (optional)',
                ),
              ),
              if (widget.offerChildren) ...[
                const SizedBox(height: 16),
                if (children == null)
                  Row(
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Checking rooms in this space…',
                        style: TextStyle(color: c.muted),
                      ),
                    ],
                  )
                else if (children.isNotEmpty) ...[
                  Text(
                    'Also remove from rooms in this space',
                    style: TextStyle(
                      color: c.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final r in children)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _picked.contains(r.id),
                      title: Text(
                        r.getLocalizedDisplayname(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: r.isSpace ? const Text('Space') : null,
                      onChanged: (v) => setState(
                        () => v == true
                            ? _picked.add(r.id)
                            : _picked.remove(r.id),
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.danger),
          // Wait for the room list so the choice is the one shown.
          onPressed: children == null ? null : _confirm,
          child: Text(widget.action),
        ),
      ],
    );
  }
}
