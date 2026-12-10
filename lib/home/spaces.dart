import 'package:matrix/matrix.dart';

/// Helpers for grouping joined rooms by the spaces they belong to. A space's
/// children come from its m.space.child state, which is the source the spec
/// says to trust over a room's own m.space.parent.
extension SpaceGrouping on Client {
  List<Room> get joinedSpaces =>
      rooms.where((r) => r.isSpace && r.membership == Membership.join).toList();

  /// Spaces that aren't a child of another joined space: the ones on the
  /// rail. Kept in a stable alphabetical order.
  List<Room> get topLevelSpaces {
    final spaces = joinedSpaces;
    final nested = {
      for (final s in spaces)
        ...s.spaceChildren.map((c) => c.roomId).whereType<String>(),
    };
    return spaces.where((s) => !nested.contains(s.id)).toList()..sort(
      (a, b) => a.getLocalizedDisplayname().toLowerCase().compareTo(
        b.getLocalizedDisplayname().toLowerCase(),
      ),
    );
  }

  /// IDs of every room that sits in at least one joined space.
  Set<String> get roomIdsInSpaces => {
    for (final s in joinedSpaces)
      ...s.spaceChildren.map((c) => c.roomId).whereType<String>(),
  };

  /// Joined rooms directly inside [space], in the space's own order.
  List<Room> joinedChildrenOf(Room space) => space.spaceChildren
      .map((c) => c.roomId == null ? null : getRoomById(c.roomId!))
      .whereType<Room>()
      .where((r) => r.membership != Membership.leave)
      .toList();

  /// Unread messages across [space] and its subspaces.
  ({int notifications, int highlights, bool unread}) spaceUnread(Room space) {
    var notifications = 0, highlights = 0;
    var unread = false;
    final seen = <String>{};
    void walk(Room s) {
      if (!seen.add(s.id)) return;
      for (final r in joinedChildrenOf(s)) {
        if (r.isSpace) {
          walk(r);
        } else if (seen.add(r.id)) {
          notifications += r.notificationCount;
          highlights += r.highlightCount;
          unread |= r.isUnreadOrInvited;
        }
      }
    }

    walk(space);
    return (
      notifications: notifications,
      highlights: highlights,
      unread: unread,
    );
  }
}

extension SpaceTree on Client {
  /// Every joined (or invited) non-space room in [space] and its subspaces.
  List<Room> roomsInSpaceTree(Room space) {
    final seen = <String>{};
    final rooms = <Room>[];
    void walk(Room s) {
      if (!seen.add(s.id)) return;
      for (final r in joinedChildrenOf(s)) {
        if (r.isSpace) {
          walk(r);
        } else if (seen.add(r.id)) {
          rooms.add(r);
        }
      }
    }

    walk(space);
    return rooms;
  }

  /// The top-level space each room in a space belongs to, by room ID. A
  /// room in more than one keeps the first, in [topLevelSpaces] order.
  Map<String, Room> topSpaceOfRooms() {
    final out = <String, Room>{};
    for (final space in topLevelSpaces) {
      for (final room in roomsInSpaceTree(space)) {
        out.putIfAbsent(room.id, () => space);
      }
    }
    return out;
  }
}
