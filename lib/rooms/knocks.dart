import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A room the user asked to join (knocked on) that hasn't let them in yet.
class PendingKnock {
  final String roomId;
  final String? name;
  final String? alias;
  final Uri? avatar;
  final DateTime sent;

  const PendingKnock({
    required this.roomId,
    required this.sent,
    this.name,
    this.alias,
    this.avatar,
  });

  String get displayName => name ?? alias ?? roomId;

  factory PendingKnock.fromJson(Map<String, Object?> json) => PendingKnock(
    roomId: json['room_id'] as String,
    name: json['name'] as String?,
    alias: json['alias'] as String?,
    avatar: json['avatar'] == null
        ? null
        : Uri.tryParse(json['avatar'] as String),
    sent: DateTime.fromMillisecondsSinceEpoch((json['sent'] as int?) ?? 0),
  );

  Map<String, Object?> toJson() => {
    'room_id': roomId,
    'name': ?name,
    'alias': ?alias,
    'avatar': ?avatar?.toString(),
    'sent': sent.millisecondsSinceEpoch,
  };
}

/// Join rules that let people ask to join.
bool isKnockable(String? joinRule) =>
    joinRule == JoinRules.knock.text || joinRule == 'knock_restricted';

/// The rooms this account has knocked on. The Matrix SDK drops the
/// `knock` section of sync, so the app keeps its own list: added when a
/// knock is sent (here or on another device, from sync), removed once the
/// room shows up as joined, invited or left. Saved per account on this
/// device.
class PendingKnocks extends ValueNotifier<List<PendingKnock>> {
  final Client client;
  StreamSubscription<SyncUpdate>? _sync;

  PendingKnocks._(this.client) : super(const []);

  static final _instances = <Client, PendingKnocks>{};

  static PendingKnocks of(Client client) =>
      _instances.putIfAbsent(client, () => PendingKnocks._(client).._start());

  String get _key => 'knocks.pending.${client.userID}';

  Future<void> _start() async {
    _sync = client.onSync.stream.listen(_onSync);
    await _load();
  }

  Future<void> _load() async {
    if (client.userID == null) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return;
    try {
      value = [
        for (final e in jsonDecode(raw) as List)
          PendingKnock.fromJson((e as Map).cast<String, Object?>()),
      ];
    } catch (_) {}
  }

  Future<void> _save() async {
    if (client.userID == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode([for (final k in value) k.toJson()]),
    );
  }

  bool contains(String roomId) => value.any((k) => k.roomId == roomId);

  void add(PendingKnock knock) {
    value = [
      for (final k in value)
        if (k.roomId != knock.roomId) k,
      knock,
    ];
    _save();
  }

  void remove(String roomId) {
    if (!contains(roomId)) return;
    value = [
      for (final k in value)
        if (k.roomId != roomId) k,
    ];
    _save();
  }

  void _onSync(SyncUpdate sync) {
    final rooms = sync.rooms;
    if (rooms == null) return;
    for (final id in [
      ...?rooms.join?.keys,
      ...?rooms.invite?.keys,
      ...?rooms.leave?.keys,
    ]) {
      remove(id);
    }
    rooms.knock?.forEach((roomId, update) {
      if (contains(roomId)) return;
      String? name, alias;
      Uri? avatar;
      for (final e in update.knockState ?? const <StrippedStateEvent>[]) {
        switch (e.type) {
          case EventTypes.RoomName:
            name = e.content.tryGet<String>('name');
          case EventTypes.RoomCanonicalAlias:
            alias = e.content.tryGet<String>('alias');
          case EventTypes.RoomAvatar:
            avatar = Uri.tryParse(e.content.tryGet<String>('url') ?? '');
        }
      }
      add(
        PendingKnock(
          roomId: roomId,
          name: name,
          alias: alias,
          avatar: avatar,
          sent: DateTime.now(),
        ),
      );
    });
  }

  /// Asks to join [roomIdOrAlias]. [via] lists servers that know the room
  /// (needed when it's on another server and given by ID).
  Future<void> knock(
    String roomIdOrAlias, {
    List<String>? via,
    String? reason,
    String? name,
    String? alias,
    Uri? avatar,
  }) async {
    final roomId = await client.knockRoom(
      roomIdOrAlias,
      via: via,
      reason: reason == null || reason.isEmpty ? null : reason,
    );
    add(
      PendingKnock(
        roomId: roomId,
        name: name,
        alias: alias ?? (roomIdOrAlias.startsWith('#') ? roomIdOrAlias : null),
        avatar: avatar,
        sent: DateTime.now(),
      ),
    );
  }

  /// Withdraws a knock (a leave, per the spec).
  Future<void> cancel(String roomId) async {
    await client.leaveRoom(roomId);
    remove(roomId);
  }

  @override
  void dispose() {
    _sync?.cancel();
    super.dispose();
  }
}
