import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'spaces.dart';

/// What the "All chats" room list shows: everything, or one slice of it.
enum RoomListFilterKind { all, unread, favourites, dms, space }

/// The filter picked in the header of the "All chats" room list
/// (Settings › Appearance › Show all chats in one list).
@immutable
class RoomListFilter {
  final RoomListFilterKind kind;

  /// The space, for [RoomListFilterKind.space].
  final String? spaceId;

  const RoomListFilter._(this.kind, [this.spaceId]);

  static const all = RoomListFilter._(RoomListFilterKind.all);
  static const unread = RoomListFilter._(RoomListFilterKind.unread);
  static const favourites = RoomListFilter._(RoomListFilterKind.favourites);
  static const dms = RoomListFilter._(RoomListFilterKind.dms);
  const RoomListFilter.space(String id) : this._(RoomListFilterKind.space, id);

  /// Saved form: the kind's name, or `space:<room id>`.
  String encode() =>
      kind == RoomListFilterKind.space ? 'space:$spaceId' : kind.name;

  static RoomListFilter decode(String? saved) {
    if (saved == null) return all;
    if (saved.startsWith('space:') && saved.length > 6) {
      return RoomListFilter.space(saved.substring(6));
    }
    return switch (saved) {
      'unread' => unread,
      'favourites' => favourites,
      'dms' => dms,
      _ => all,
    };
  }

  /// The space this filter narrows to, if it's a space the user is still
  /// in.
  Room? spaceIn(Client client) {
    if (kind != RoomListFilterKind.space) return null;
    final room = client.getRoomById(spaceId!);
    return room != null && room.isSpace && room.membership == Membership.join
        ? room
        : null;
  }

  /// Every joined or invited room and chat (no spaces) this filter keeps.
  /// A space that is gone lists everything.
  List<Room> rooms(Client client) {
    final everything = client.rooms
        .where((r) => !r.isSpace && r.membership != Membership.leave)
        .toList();
    return switch (kind) {
      RoomListFilterKind.all => everything,
      RoomListFilterKind.unread =>
        everything.where((r) => r.isUnreadOrInvited).toList(),
      RoomListFilterKind.favourites =>
        everything.where((r) => r.isFavourite).toList(),
      RoomListFilterKind.dms =>
        everything.where((r) => r.isDirectChat).toList(),
      RoomListFilterKind.space => switch (spaceIn(client)) {
        final space? => client.roomsInSpaceTree(space),
        null => everything,
      },
    };
  }

  /// A short name for the filter, e.g. for "Marked 3 rooms in … as read".
  String label(Client client) => switch (kind) {
    RoomListFilterKind.all => 'All chats',
    RoomListFilterKind.unread => 'Unread',
    RoomListFilterKind.favourites => 'Favourites',
    RoomListFilterKind.dms => 'Direct messages',
    RoomListFilterKind.space =>
      spaceIn(client)?.getLocalizedDisplayname() ?? 'All chats',
  };

  @override
  bool operator ==(Object other) =>
      other is RoomListFilter && other.kind == kind && other.spaceId == spaceId;

  @override
  int get hashCode => Object.hash(kind, spaceId);

  @override
  String toString() => encode();
}

/// The "All chats" filter, kept per device so it comes back on launch.
class RoomListFilters {
  static const _key = 'room_list.all_chats_filter';
  static final _store = SharedPreferencesAsync();
  static ValueNotifier<RoomListFilter>? _filter;

  /// The filter in use, updated when the header changes it. Starts at All
  /// and switches to the saved one once it's read.
  static ValueListenable<RoomListFilter> get filter {
    var n = _filter;
    if (n == null) {
      final created = n = _filter = ValueNotifier(RoomListFilter.all);
      () async {
        try {
          final saved = await _store.getString(_key);
          // Don't undo a pick made while this was loading.
          if (created.value == RoomListFilter.all) {
            created.value = RoomListFilter.decode(saved);
          }
        } catch (_) {
          // Keep the default.
        }
      }();
    }
    return n;
  }

  static Future<void> set(RoomListFilter value) async {
    filter;
    _filter!.value = value;
    try {
      await _store.setString(_key, value.encode());
    } catch (_) {
      // Shown now; just not remembered.
    }
  }
}
