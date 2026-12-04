import 'package:matrix/matrix.dart';

/// Image packs (custom emoji and stickers), from the spec's "Image packs"
/// module (MSC2545). Packs are room state; a pack in a space works in every
/// room of that space.
///
/// Event types: the stable names from the spec plus the `im.ponies.*`
/// names most clients (FluffyChat, Cinny, Element forks, the Famedly SDK's
/// own helpers) still read. dampchat reads both, preferring the stable one
/// when a pack exists under both, and writes both so packs made here show
/// up everywhere.
const roomPackType = 'm.room.image_pack';
const roomPackTypeUnstable = 'im.ponies.room_emotes';

/// Account data: room packs the user turned on for all their rooms.
const packRoomsType = 'm.image_pack.rooms';
const packRoomsTypeUnstable = 'im.ponies.emote_rooms';

/// Account data: the user's personal pack (unstable only, no stable name).
const userPackType = 'im.ponies.user_emotes';

/// The spec's shortcode grammar: 1 to 100 of `a-z A-Z 0-9 - _`.
final shortcodePattern = RegExp(r'^[a-zA-Z0-9_-]{1,100}$');

/// Turns a file name (or anything) into a valid shortcode.
String shortcodeFrom(String name) {
  var s = name.replaceAll(RegExp(r'\.[A-Za-z0-9]{2,5}$'), '');
  s = s
      .replaceAll(RegExp(r'[\s.]+'), '_')
      .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
  if (s.isEmpty) s = 'emote';
  return s.length > 100 ? s.substring(0, 100) : s;
}

/// Where a pack came from, which decides how it's labelled and ordered.
enum PackSource { user, global, room, space }

/// One pack, with the state event it lives in.
class PackRef {
  /// The room (or space) whose state holds the pack. Null for the user's
  /// personal pack in account data.
  final Room? room;
  final String stateKey;
  final ImagePackContent content;
  final PackSource source;

  const PackRef({
    required this.room,
    required this.stateKey,
    required this.content,
    required this.source,
  });

  /// Identifies the pack across sources, for de-duplication.
  String get id => '${room?.id ?? 'user'}|$stateKey';

  String get displayName {
    final name = content.pack.displayName;
    if (name != null && name.trim().isNotEmpty) return name;
    if (room == null) return 'My emoji';
    final roomName = room!.getLocalizedDisplayname();
    return stateKey.isEmpty ? roomName : '$roomName ($stateKey)';
  }

  /// The pack's avatar, falling back to its first image.
  Uri? get avatar {
    final a = content.pack.avatarUrl;
    if (a != null && a.scheme == 'mxc') return a;
    return content.images.values.firstOrNull?.url;
  }

  /// The pack's images for [usage] (all of them when null). An image's own
  /// usage overrides the pack's; no usage at all means both.
  Map<String, ImagePackImageContent> imagesFor(ImagePackUsage? usage) {
    if (usage == null) return content.images;
    return {
      for (final e in content.images.entries)
        if (_allows(e.value.usage ?? content.pack.usage, usage)) e.key: e.value,
    };
  }

  static bool _allows(List<ImagePackUsage>? usage, ImagePackUsage wanted) =>
      usage == null || usage.isEmpty || usage.contains(wanted);
}

/// The packs stored in [room]'s state, keyed by state key. A pack under the
/// stable event type wins over one with the same state key under the
/// unstable type.
List<PackRef> roomPacks(Room room, {PackSource source = PackSource.room}) {
  final byKey = <String, PackRef>{};
  for (final type in [roomPackTypeUnstable, roomPackType]) {
    final states = room.states[type];
    if (states == null) continue;
    for (final MapEntry(key: stateKey, value: event) in states.entries) {
      // A pack emptied with `{}` (how some clients delete) still shows up
      // as state, but has nothing to offer.
      if (event.content.isEmpty) {
        byKey.remove(stateKey);
        continue;
      }
      byKey[stateKey] = PackRef(
        room: room,
        stateKey: stateKey,
        content: ImagePackContent.fromJson(event.content),
        source: source,
      );
    }
  }
  return byKey.values.toList();
}

/// The spaces [room] belongs to that the user has joined: its canonical
/// parent first (as the spec suggests), then any other parent, then spaces
/// that list it as a child, and so on up the hierarchy. Capped in depth and
/// guarded against cycles.
List<Room> spacesOf(Room room, {int maxDepth = 5}) {
  final client = room.client;
  final out = <Room>[];
  final seen = <String>{room.id};

  void visit(Room r, int depth) {
    if (depth > maxDepth) return;
    final parents = [...r.spaceParents]
      ..sort(
        (a, b) => (b.canonical == true ? 1 : 0) - (a.canonical == true ? 1 : 0),
      );
    final candidates = <Room>[
      for (final p in parents)
        if (p.roomId case final id?) ?client.getRoomById(id),
      for (final s in client.rooms)
        if (s.isSpace &&
            s.membership == Membership.join &&
            s.spaceChildren.any((c) => c.roomId == r.id))
          s,
    ];
    final next = <Room>[];
    for (final s in candidates) {
      if (!s.isSpace || s.membership != Membership.join) continue;
      if (!seen.add(s.id)) continue;
      out.add(s);
      next.add(s);
    }
    for (final s in next) {
      visit(s, depth + 1);
    }
  }

  visit(room, 0);
  return out;
}

/// Room ids (and state keys) of the packs the user turned on everywhere.
Map<String, Set<String>> globalPackRooms(Client client) {
  final out = <String, Set<String>>{};
  for (final type in [packRoomsTypeUnstable, packRoomsType]) {
    final rooms = client.accountData[type]?.content.tryGetMap<String, Object?>(
      'rooms',
    );
    if (rooms == null) continue;
    for (final MapEntry(:key, :value) in rooms.entries) {
      if (value is! Map) continue;
      out.putIfAbsent(key, () => {}).addAll(value.keys.whereType<String>());
    }
  }
  return out;
}

bool isPackGlobal(Client client, String roomId, String stateKey) =>
    globalPackRooms(client)[roomId]?.contains(stateKey) ?? false;

/// Turns a room's pack on or off for all of the user's rooms. Writes both
/// account data types so other clients agree.
Future<void> setPackGlobal(
  Client client,
  String roomId,
  String stateKey,
  bool enabled,
) async {
  final userId = client.userID!;
  for (final type in [packRoomsType, packRoomsTypeUnstable]) {
    final content = Map<String, Object?>.from(
      client.accountData[type]?.content ?? const {},
    );
    final rooms = Map<String, Object?>.from(
      content.tryGetMap<String, Object?>('rooms') ?? const {},
    );
    final keys = Map<String, Object?>.from(
      rooms.tryGetMap<String, Object?>(roomId) ?? const {},
    );
    if (enabled) {
      keys[stateKey] = <String, Object?>{};
    } else {
      keys.remove(stateKey);
    }
    if (keys.isEmpty) {
      rooms.remove(roomId);
    } else {
      rooms[roomId] = keys;
    }
    content['rooms'] = rooms;
    await client.setAccountData(userId, type, content);
  }
}

/// Every pack usable in [room], in the spec's priority order: the user's
/// own pack, packs they turned on everywhere, the room's packs, then packs
/// of the spaces the room is in.
List<PackRef> availablePacks(Room room) {
  final client = room.client;
  final out = <PackRef>[];
  final seen = <String>{};
  void add(PackRef p) {
    if (p.content.images.isEmpty) return;
    if (seen.add(p.id)) out.add(p);
  }

  final user = client.accountData[userPackType];
  if (user != null && user.content.isNotEmpty) {
    add(
      PackRef(
        room: null,
        stateKey: '',
        content: ImagePackContent.fromJson(user.content),
        source: PackSource.user,
      ),
    );
  }
  for (final MapEntry(key: roomId, value: keys) in globalPackRooms(
    client,
  ).entries) {
    final r = client.getRoomById(roomId);
    if (r == null) continue;
    for (final p in roomPacks(r, source: PackSource.global)) {
      if (keys.contains(p.stateKey)) add(p);
    }
  }
  roomPacks(room).forEach(add);
  for (final space in spacesOf(room)) {
    roomPacks(space, source: PackSource.space).forEach(add);
  }
  return out;
}

/// Every pack in every joined room and space, plus the user's own and
/// global ones: for choosing a reaction outside any particular room (the
/// double-tap reaction setting).
List<PackRef> allKnownPacks(Client client) {
  final out = <PackRef>[];
  final seen = <String>{};
  for (final r in client.rooms) {
    if (r.membership != Membership.join) continue;
    for (final p in availablePacks(r)) {
      if (seen.add(p.id)) out.add(p);
    }
  }
  return out;
}

/// The packs as `{packSlug: {shortcode: mxc}}`, for turning `:shortcode:`
/// (or `:pack~shortcode:`) in the composer into emote images.
Map<String, Map<String, String>> flatEmotePacks(List<PackRef> packs) {
  final out = <String, Map<String, String>>{};
  for (final p in packs) {
    var slug = shortcodeFrom(p.displayName).toLowerCase();
    while (out.containsKey(slug)) {
      slug = '${slug}_';
    }
    out[slug] = {
      for (final e in p.imagesFor(ImagePackUsage.emoticon).entries)
        e.key: e.value.url.toString(),
    };
  }
  return out;
}

/// Saves [content] as the pack [stateKey] of [room], under the stable and
/// the unstable event type.
Future<void> savePack(
  Room room,
  String stateKey,
  ImagePackContent content,
) async {
  final json = content.toJson();
  await room.client.setRoomStateWithKey(room.id, roomPackType, stateKey, json);
  try {
    await room.client.setRoomStateWithKey(
      room.id,
      roomPackTypeUnstable,
      stateKey,
      json,
    );
  } catch (e, s) {
    // The stable copy is what counts; older clients just won't see it.
    Logs().w('Could not write the unstable image pack', e, s);
  }
}

/// Deletes a pack by emptying its state (state events can't be removed).
Future<void> deletePack(Room room, String stateKey) async {
  for (final type in [roomPackType, roomPackTypeUnstable]) {
    if (room.getState(type, stateKey) == null && type != roomPackType) {
      continue;
    }
    await room.client.setRoomStateWithKey(room.id, type, stateKey, {});
  }
}

/// Whether the user may create and edit packs in [room].
bool canEditPacks(Room room) => room.canChangeStateEvent(roomPackType);
