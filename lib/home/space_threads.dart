import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

import '../messages/threads.dart';

/// A thread shown in a space's room list, beside the rooms.
class ListedThread {
  final Room room;
  final Event root;
  final ThreadInfo info;

  const ListedThread(this.room, this.root, this.info);

  /// The newest reply's time, or the root's when no reply is known.
  DateTime get activity => info.latest?.originServerTs ?? root.originServerTs;
}

/// The most recent threads of each room the room list has asked about,
/// from the server's `/threads` endpoint. A room is fetched again shortly
/// after a thread reply arrives in it, so new threads and new replies show
/// up without a restart.
class SpaceThreads extends ChangeNotifier {
  SpaceThreads._(this.client) {
    _sub = client.onTimelineEvent.stream.listen(_onEvent);
  }

  static final _byClient = Expando<SpaceThreads>();

  /// One index per signed-in client.
  static SpaceThreads of(Client client) =>
      _byClient[client] ??= SpaceThreads._(client);

  /// Threads fetched per room. The list shows the liveliest ones; older
  /// threads stay reachable from the room's Threads page.
  static const perRoom = 10;

  final Client client;
  StreamSubscription<Event>? _sub;

  /// Thread roots by room id, newest first.
  final _roots = <String, List<Event>>{};
  final _loading = <String>{};
  final _refetch = <String, Timer>{};

  /// Fetches threads for any of [rooms] not fetched yet. Safe to call from
  /// a build method: listeners hear about the result later.
  void ensure(Iterable<Room> rooms) {
    for (final room in rooms) {
      if (room.membership != Membership.join) continue;
      if (_roots.containsKey(room.id) || _loading.contains(room.id)) continue;
      _load(room);
    }
  }

  /// Threads of [rooms] that have at least one reply.
  List<ListedThread> threadsOf(Iterable<Room> rooms) => [
    for (final room in rooms)
      for (final root in _roots[room.id] ?? const <Event>[])
        if (!root.redacted)
          if (threadInfo(root, null) case final info when info.count > 0)
            ListedThread(room, root, info),
  ];

  Future<void> _load(Room room) async {
    _loading.add(room.id);
    try {
      final resp = await client.getThreadRoots(room.id, limit: perRoom);
      final roots = await Future.wait(
        resp.chunk.map((m) async {
          final event = Event.fromMatrixEvent(m, room);
          if (event.type != EventTypes.Encrypted) return event;
          return await client.encryption?.decryptRoomEvent(event) ?? event;
        }),
      );
      _roots[room.id] = roots;
    } catch (e) {
      Logs().w('Could not load threads of ${room.id}', e);
      // Don't retry in a loop; a thread reply or restart tries again.
      _roots.putIfAbsent(room.id, () => const []);
    } finally {
      _loading.remove(room.id);
    }
    notifyListeners();
  }

  void _onEvent(Event event) {
    if (event.relationshipType != RelationshipTypes.thread) return;
    final room = event.room;
    // Only rooms the list has shown; others load when they first appear.
    if (!_roots.containsKey(room.id)) return;
    // Several replies often arrive together: fetch once after them.
    _refetch[room.id]?.cancel();
    _refetch[room.id] = Timer(const Duration(seconds: 1), () {
      _refetch.remove(room.id);
      if (!_loading.contains(room.id)) _load(room);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    for (final t in _refetch.values) {
      t.cancel();
    }
    super.dispose();
  }
}
