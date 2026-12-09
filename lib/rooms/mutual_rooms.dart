import 'package:matrix/matrix.dart';

/// Rooms and spaces the user shares with [userId], as rooms this client
/// knows. Asks the server (`/mutual_rooms`, Matrix 1.19) and falls back to
/// the member lists this device has when the server doesn't support it.
Future<List<Room>> mutualRooms(Client client, String userId) async {
  final ids = <String>{};
  try {
    String? from;
    do {
      final res = await client.getMutualRooms(userId, from: from);
      ids.addAll(res.joined);
      from = res.nextBatch;
    } while (from != null && ids.length < 500);
  } catch (e) {
    Logs().d('No /mutual_rooms on this server, using local members', e);
    for (final room in client.rooms) {
      if (room.membership != Membership.join) continue;
      final member = room.getState(EventTypes.RoomMember, userId);
      if (member?.content.tryGet<String>('membership') == 'join') {
        ids.add(room.id);
      }
    }
  }
  return [
    for (final id in ids)
      if (client.getRoomById(id) case final room?
          when room.membership == Membership.join)
        room,
  ]..sort((a, b) {
    // Spaces first, then rooms, then direct chats; by name within each.
    int rank(Room r) => r.isSpace
        ? 0
        : r.isDirectChat
        ? 2
        : 1;
    final byRank = rank(a).compareTo(rank(b));
    if (byRank != 0) return byRank;
    return a.getLocalizedDisplayname().toLowerCase().compareTo(
      b.getLocalizedDisplayname().toLowerCase(),
    );
  });
}
