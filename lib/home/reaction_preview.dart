import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../lists/room_lists.dart';
import '../messages/polls.dart';
import '../messages/reactions.dart';
import 'room_preview.dart';

/// Room list preview for a reaction that is the room's latest event.
RoomPreview reactionPreview(Room room, Event event) {
  final previews = ReactionPreviews.of(room.client);
  final relates = event.content.tryGetMap<String, Object?>('m.relates_to');
  final key = relates?.tryGet<String>('key');
  final targetId = relates?.tryGet<String>('event_id');
  if (event.redacted || key == null || targetId == null) {
    // The reaction was taken back: look up what came before it.
    previews.replaceRemovedReaction(room);
    return const RoomPreview(text: 'Reaction removed');
  }

  final mine = event.senderId == room.client.userID;
  final String? sender;
  if (mine) {
    sender = 'You';
  } else if (room.isDirectChat) {
    sender = null;
  } else {
    sender = event.senderFromMemoryOrFallback.calcDisplayname();
  }
  final verb = sender == null ? 'Reacted' : 'reacted';
  final to = ' to ${previews.target(room, targetId) ?? 'a message'}';

  if (key.startsWith('mxc://')) {
    final code = reactionShortcode(event);
    return RoomPreview(
      sender: sender,
      colon: false,
      text: '$verb ',
      emoteMxc: key,
      after: to,
      emoteAlt: code != null ? ':$code:' : 'a custom emoji',
    );
  }
  final emoji = key.replaceAll(RegExp(r'\s+'), ' ').trim();
  return RoomPreview(sender: sender, colon: false, text: '$verb $emoji$to');
}

/// Short descriptions of the messages reactions point at, looked up in the
/// background (local database first, then the server). Room tiles listen
/// to it and redraw once a description arrives.
class ReactionPreviews extends ChangeNotifier {
  static final _instances = Expando<ReactionPreviews>('ReactionPreviews');

  static ReactionPreviews of(Client client) =>
      _instances[client] ??= ReactionPreviews._();

  ReactionPreviews._();

  final _targets = <String, String>{};
  final _loading = <String>{};
  final _replacing = <String>{};
  final _kept = <String, String>{};

  /// What the reaction in [room] was to, e.g. `"see you there"` or
  /// `a picture`, or null while it's being looked up.
  String? target(Room room, String eventId) {
    final known = _targets[eventId];
    if (known != null) return known;
    if (_loading.add(eventId)) _load(room, eventId);
    return null;
  }

  Future<void> _load(Room room, String eventId) async {
    String text;
    try {
      final event = await room.getEventById(eventId);
      text = event == null ? 'a message' : describeReactionTarget(event);
    } catch (_) {
      text = 'a message';
    }
    _targets[eventId] = text;
    _loading.remove(eventId);
    notifyListeners();
  }

  /// When the room's latest event is a reaction that was taken back (or a
  /// change to a shared list, which isn't a message), finds
  /// the newest event before it worth showing and makes that the latest.
  void replaceRemovedReaction(Room room) {
    // Looked before and found nothing better.
    if (_kept[room.id] == room.lastEvent?.eventId) return;
    if (!_replacing.add(room.id)) return;
    _replace(room).whenComplete(() => _replacing.remove(room.id));
  }

  Future<void> _replace(Room room) async {
    final removed = room.lastEvent;
    if (removed == null) return;
    final client = room.client;
    try {
      final filter = StateFilter(types: client.roomPreviewLastEvents.toList());
      final events = <MatrixEvent>[];
      String? from;
      // A busy list can put many changes after the last message.
      for (var page = 0; page < (isListsEvent(removed) ? 5 : 1); page++) {
        final result = await client.getRoomEvents(
          room.id,
          Direction.b,
          from: from,
          limit: isListsEvent(removed) ? 100 : 30,
          filter: jsonEncode(filter.toJson()),
        );
        events.addAll(result.chunk);
        from = result.end;
        if (from == null ||
            result.chunk.any(
              (e) => !isListsEvent(Event.fromMatrixEvent(e, room)),
            )) {
          break;
        }
      }
      for (final raw in events) {
        var event = Event.fromMatrixEvent(
          raw,
          room,
          status: EventStatus.synced,
        );
        if (event.type == EventTypes.Encrypted) {
          event = await client.encryption?.decryptRoomEvent(event) ?? event;
        }
        if (event.type == EventTypes.Reaction && event.redacted) continue;
        if (isListsEvent(event)) continue;
        // Something newer arrived while we looked.
        if (room.lastEvent?.eventId != removed.eventId) return;
        room.lastEvent = event;
        notifyListeners();
        return;
      }
      _kept[room.id] = removed.eventId;
    } catch (e) {
      Logs().d('Could not find the event before a removed reaction', e);
    }
  }
}

/// A few words for the message a reaction points at: its text in quotes,
/// or what kind of message it is.
String describeReactionTarget(Event event) {
  if (event.redacted) return 'a deleted message';
  if (event.type == EventTypes.Encrypted) return 'an encrypted message';
  if (event.type == EventTypes.Sticker) return 'a sticker';
  if (isPollStart(event)) return 'a poll';
  if (event.type != EventTypes.Message) return 'a message';
  switch (event.messageType) {
    case MessageTypes.Image:
      return 'a picture';
    case MessageTypes.Video:
      return 'a video';
    case MessageTypes.Audio:
      return 'an audio message';
    case MessageTypes.File:
      return 'a file';
    case MessageTypes.Location:
      return 'a location';
  }
  String text;
  try {
    text = event.calcLocalizedBody(
      const MatrixDefaultLocalizations(),
      hideReply: true,
      hideEdit: true,
      plaintextBody: true,
      removeMarkdown: true,
    );
  } catch (_) {
    text = event.body;
  }
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty) return 'a message';
  if (text.runes.length > 80) {
    text = '${String.fromCharCodes(text.runes.take(80)).trimRight()}…';
  }
  return '"$text"';
}
