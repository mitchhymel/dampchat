import 'dart:convert';

/// Shared lists as data: what every change adds up to, however and in
/// whatever order the changes arrive.
///
/// Each value (a list's name, an item's text, whether it's checked…) is
/// kept with when it was last set, and the later one wins. That makes
/// applying changes commutative, so two people editing at once, a page of
/// old changes loaded after a new one, or the same change seen twice all
/// end in the same lists on every device.
///
/// On the wire a change is a nested map holding only what changed:
///
/// ```json
/// {"<list id>": {"name": "Groceries", "removed": false, "items": {
///   "<item id>": {"text": "Milk", "checked": false, "removed": false,
///                 "order": 1}}}}
/// ```
///
/// A snapshot has the same shape with `[value, time, tie]` in place of each
/// value, so it merges like the changes it stands for.
class ListsState {
  final _lists = <String, _ListRegs>{};

  /// How long a removed list or item stays in snapshots, so a snapshot
  /// written by someone who hadn't seen the removal can't bring it back.
  static const tombstoneAge = Duration(days: 14);

  static const maxTextLength = 1000;
  static const maxNameLength = 200;
  static const _maxIdLength = 64;

  bool get isEmpty => _lists.isEmpty;

  /// Whether something refers to a list or item whose creation hasn't been
  /// seen: older changes exist that this device can't read.
  bool get hasOrphans => _lists.values.any(
    (l) =>
        !l.regs.containsKey('removed') ||
        (!l.isRemoved && l.items.values.any((i) => !i.containsKey('removed'))),
  );

  ListsState copy() {
    final out = ListsState();
    for (final MapEntry(:key, :value) in _lists.entries) {
      out._lists[key] = value.copy();
    }
    return out;
  }

  // ── Merging ──

  /// Applies a change made at [stamp].
  void applyPatch(Object? patch, Stamp stamp) =>
      _apply(patch, (raw) => (raw, stamp));

  /// Merges a snapshot sent at [sent]. Times later than that are cut back
  /// to it: a wrong clock mustn't make a value impossible to change.
  void applySnapshot(Object? snapshot, Stamp sent) => _apply(snapshot, (raw) {
    if (raw is! List || raw.length != 3) return null;
    final ts = raw[1], tie = raw[2];
    if (ts is! int || tie is! String) return null;
    final stamp = Stamp(ts, tie);
    return (raw[0], stamp.compareTo(sent) > 0 ? sent : stamp);
  });

  void _apply(Object? json, (Object?, Stamp)? Function(Object? raw) read) {
    if (json is! Map) return;
    for (final MapEntry(key: listId, value: list) in json.entries) {
      if (!_validId(listId) || list is! Map) continue;
      _ListRegs target() => _lists.putIfAbsent(listId as String, _ListRegs.new);
      for (final field in const ['name', 'removed']) {
        if (!list.containsKey(field)) continue;
        final got = read(list[field]);
        final value = _clean(field, got?.$1);
        if (got != null && value != null) {
          _set(target().regs, field, value, got.$2);
        }
      }
      final items = list['items'];
      if (items is! Map) continue;
      for (final MapEntry(key: itemId, value: item) in items.entries) {
        if (!_validId(itemId) || item is! Map) continue;
        for (final field in const ['text', 'checked', 'removed', 'order']) {
          if (!item.containsKey(field)) continue;
          final got = read(item[field]);
          final value = _clean(field, got?.$1);
          if (got != null && value != null) {
            _set(
              target().items.putIfAbsent(itemId as String, () => {}),
              field,
              value,
              got.$2,
            );
          }
        }
      }
    }
  }

  static bool _validId(Object? id) =>
      id is String && id.isNotEmpty && id.length <= _maxIdLength;

  /// [value] if it fits [field] (anyone in the room can send anything).
  static Object? _clean(String field, Object? value) => switch (field) {
    'name' => value is String ? _cut(value, maxNameLength) : null,
    'text' => value is String ? _cut(value, maxTextLength) : null,
    'checked' || 'removed' => value is bool ? value : null,
    'order' => value is num && value.isFinite ? value : null,
    _ => null,
  };

  static String _cut(String s, int max) {
    if (s.length <= max) return s;
    // Not through the middle of an emoji.
    final end = (s.codeUnitAt(max - 1) & 0xFC00) == 0xD800 ? max - 1 : max;
    return s.substring(0, end);
  }

  static void _set(
    Map<String, _Reg> regs,
    String field,
    Object value,
    Stamp stamp,
  ) {
    final old = regs[field];
    if (old != null && old.stamp.compareTo(stamp) > 0) return;
    regs[field] = _Reg(value, stamp);
  }

  // ── Reading ──

  /// The lists as people see them, most recently changed first.
  List<SharedList> view() {
    final out = <SharedList>[];
    for (final MapEntry(key: id, value: list) in _lists.entries) {
      if (!list.isLive) continue;
      final items =
          <SharedListItem>[
            for (final MapEntry(key: itemId, value: regs) in list.items.entries)
              if (regs['removed']?.value == false)
                SharedListItem(
                  id: itemId,
                  text: regs['text']?.value as String? ?? '',
                  checked: regs['checked']?.value == true,
                  order: regs['order']?.value as num? ?? 0,
                ),
          ]..sort((a, b) {
            final byOrder = a.order.compareTo(b.order);
            return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
          });
      out.add(
        SharedList(
          id: id,
          name: list.regs['name']?.value as String? ?? '',
          items: items,
          changed: list.changed,
        ),
      );
    }
    return out..sort((a, b) {
      final byTime = b.changed.compareTo(a.changed);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
  }

  // ── Writing ──

  /// Everything, for a snapshot sent at [now]. Removals older than
  /// [tombstoneAge] are left out.
  Map<String, Object?> toSnapshot(DateTime now) {
    final oldest = now.subtract(tombstoneAge).millisecondsSinceEpoch;
    bool gone(_Reg? removed) =>
        removed?.value == true && removed!.stamp.ts < oldest;
    Map<String, Object?> encode(Map<String, _Reg> regs) =>
        // A removed entry is only its tombstone.
        regs['removed']?.value == true
        ? {'removed': regs['removed']!.toJson()}
        : {
            for (final MapEntry(:key, :value) in regs.entries)
              key: value.toJson(),
          };
    return {
      for (final MapEntry(key: id, value: list) in _lists.entries)
        if (!gone(list.regs['removed']))
          id: {
            ...encode(list.regs),
            if (!list.isRemoved && list.items.isNotEmpty)
              'items': {
                for (final MapEntry(key: itemId, value: regs)
                    in list.items.entries)
                  if (!gone(regs['removed'])) itemId: encode(regs),
              },
          },
    };
  }

  /// Merges patch [b] over [a] (both from the same device, [b] later).
  static Map<String, Object?> mergePatches(
    Map<String, Object?> a,
    Map<String, Object?> b,
  ) {
    final out = {...a};
    for (final MapEntry(:key, :value) in b.entries) {
      final had = out[key];
      out[key] = had is Map && value is Map
          ? mergePatches(had.cast<String, Object?>(), value.cast())
          : value;
    }
    return out;
  }

  /// Splits a patch or snapshot into pieces of at most [maxBytes] of JSON
  /// each: an event may be 64 KB at most, encrypted. Applying the pieces
  /// gives the same result as applying the whole.
  static List<Map<String, Object?>> split(
    Map<String, Object?> lists, {
    int maxBytes = 36000,
  }) {
    int size(Object? json) => utf8.encode(jsonEncode(json)).length;
    if (size(lists) <= maxBytes) return [lists];
    final out = <Map<String, Object?>>[];
    var piece = <String, Object?>{};
    var used = 2;
    void flush() {
      if (piece.isEmpty) return;
      out.add(piece);
      piece = {};
      used = 2;
    }

    for (final MapEntry(key: listId, value: raw) in lists.entries) {
      final list = (raw as Map).cast<String, Object?>();
      final items = (list['items'] as Map?)?.cast<String, Object?>() ?? {};
      final head = {...list}..remove('items');
      final headSize = size({listId: head}) + 12;
      if (used + headSize > maxBytes) flush();
      piece[listId] = head;
      used += headSize;
      for (final MapEntry(:key, :value) in items.entries) {
        final itemSize = size({key: value});
        if (used + itemSize > maxBytes) flush();
        final into = piece.putIfAbsent(listId, () {
          used += listId.length + 20;
          return <String, Object?>{};
        }) as Map<String, Object?>;
        (into.putIfAbsent('items', () => <String, Object?>{})
                as Map<String, Object?>)[key] =
            value;
        used += itemSize;
      }
    }
    flush();
    return out;
  }
}

/// When a value was set: the server's time for the event that set it, with
/// the start of the event's id to break ties the same way everywhere.
class Stamp implements Comparable<Stamp> {
  final int ts;
  final String tie;

  const Stamp(this.ts, this.tie);

  Stamp.of(DateTime time, String eventId)
    : ts = time.millisecondsSinceEpoch,
      tie = eventId.length <= 9 ? eventId : eventId.substring(1, 9);

  /// For changes made here that the server hasn't confirmed: over
  /// everything else until they come back with their real time.
  static const pending = Stamp(9007199254740991, '');

  @override
  int compareTo(Stamp other) {
    final byTime = ts.compareTo(other.ts);
    return byTime != 0 ? byTime : tie.compareTo(other.tie);
  }
}

class _Reg {
  final Object value;
  final Stamp stamp;

  const _Reg(this.value, this.stamp);

  List<Object> toJson() => [value, stamp.ts, stamp.tie];
}

class _ListRegs {
  final Map<String, _Reg> regs;
  final Map<String, Map<String, _Reg>> items;

  _ListRegs() : regs = {}, items = {};

  _ListRegs._(this.regs, this.items);

  _ListRegs copy() => _ListRegs._(
    {...regs},
    {
      for (final MapEntry(:key, :value) in items.entries) key: {...value},
    },
  );

  bool get isRemoved => regs['removed']?.value == true;

  /// Created and not removed.
  bool get isLive => regs['removed']?.value == false;

  Stamp get changed {
    var latest = const Stamp(0, '');
    void see(Map<String, _Reg> regs) {
      for (final r in regs.values) {
        if (r.stamp.compareTo(latest) > 0) latest = r.stamp;
      }
    }

    see(regs);
    items.values.forEach(see);
    return latest;
  }
}

/// A list in a room, as shown.
class SharedList {
  final String id;
  final String name;

  /// In order, checked or not.
  final List<SharedListItem> items;
  final Stamp changed;

  const SharedList({
    required this.id,
    required this.name,
    required this.items,
    required this.changed,
  });

  int get checkedCount => items.where((i) => i.checked).length;

  /// When it last changed; a change still being saved counts as now.
  DateTime get changedAt => changed.ts >= Stamp.pending.ts
      ? DateTime.now()
      : DateTime.fromMillisecondsSinceEpoch(changed.ts);
}

class SharedListItem {
  final String id;
  final String text;
  final bool checked;
  final num order;

  const SharedListItem({
    required this.id,
    required this.text,
    required this.checked,
    required this.order,
  });
}
