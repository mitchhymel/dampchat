# Shared lists

A room's lists live in the room as events. There is no server or database of
dampchat's own, no index to maintain and no room setting an admin has to change.

## Events

Every event has type `com.dampchat.lists` (inside `m.room.encrypted` in
encrypted rooms) and this relation, which stays readable to the server:

```json
"m.relates_to": {"rel_type": "m.replace", "event_id": "<the room's m.room.create event>"}
```

- **Why the creation event:** every member of every room knows its ID, so one
  paged `GET /relations/{create}/m.replace` finds every list event, even in
  encrypted rooms.
- **Why `m.replace`:** the default push rule `.m.rule.suppress_edits` keeps
  edits from notifying or counting as unread, and clients don't show edits as
  messages. With a relation type of our own, each checked item in an encrypted
  room would notify every member (tested with Synapse 1.167). An edit of a
  state event is invalid, so clients ignore it as an edit.

`kind` says what the event is:

| kind | Content |
|---|---|
| `change` | `lists`: only what changed. `op`: the sender's transaction ID. `first`: true on the first list event of the room |
| `snapshot` | `lists`: everything, each value as `[value, time, tie]`. `id`, `part`, `parts`: it may span events. `base`: every event up to this one is included, so loading stops there |
| `request` | `device`: which device can't read older changes and wants a snapshot |

```json
{"<list id>": {"name": "Groceries", "removed": false,
  "items": {"<item id>": {"text": "Milk", "checked": false, "removed": false, "order": 1}}}}
```

## Merging

Each value is a last-writer-wins register stamped with the event's server time
(ties broken by event ID), so changes can be applied in any order. Editing an
item's text and checking it at the same time keeps both. Removed lists and
items stay in snapshots for 14 days as markers.

## Who can read them

Someone who joins an encrypted room, or signs in on a new device without key
backup, can't decrypt older changes. A snapshot is encrypted for everyone in the
room at that moment, so members' apps send one:

- after seeing someone join, if that room's lists are loaded;
- in answer to a `request`, which an app sends when its user opens Lists and
  something can't be read.

Apps wait a random few seconds, so usually only one answers. Someone who has the
lists must have dampchat running for this. New members therefore see the
current lists even if the room hides older messages from them.

A snapshot is also sent after 150 changes, to keep loading fast.

## Limits

- Anyone who may post in the room may change its lists.
- Other clients don't show lists.
- Upgrading a room starts it with no lists; they stay in the old room.
- The server sees that list events are sent, by whom and when, not what they say.

Code: `lib/lists/` (`list_state.dart` merges, `room_lists.dart` syncs,
`lists_page.dart` is the UI). Tests: `test/shared_lists_test.dart`.
