import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../home/room_preview.dart';
import '../messages/message_text.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'index/history_index.dart';
import 'message_search.dart';
import 'search_filters.dart';
import 'search_query.dart';
import '../widgets/hover_ink.dart';

/// Where a search result lives, returned when the user taps it.
class SearchTarget {
  final String roomId;
  final String eventId;

  /// The query that found it, to show again next time.
  final String query;

  const SearchTarget(this.roomId, this.eventId, this.query);
}

/// Opens the search screen. [initialQuery] can pre-fill filters, e.g.
/// `in:General `. Returns the result the user tapped, if any.
Future<SearchTarget?> openSearch(
  BuildContext context,
  Client client, {
  String initialQuery = '',
}) => Navigator.of(context).push<SearchTarget>(
  MaterialPageRoute(
    builder: (_) => SearchPage(client: client, initialQuery: initialQuery),
  ),
);

/// The query for searching just [room].
String roomSearchQuery(Client client, Room room) =>
    '${formatFilterToken(SearchFilterKey.inRoom, roomFilterValue(client, room))} ';

/// Width of the search panel beside the chat on wide layouts.
const searchPanelWidth = 380.0;

/// Message search across joined rooms, with `in:` and `from:` filters.
///
/// As a full screen page (phones), tapping a result pops it with a
/// [SearchTarget]. As a panel beside the chat (wide layouts, [onOpen] and
/// [onClose] set), tapping a result calls [onOpen] and the results stay.
class SearchPage extends StatefulWidget {
  final Client client;
  final String initialQuery;

  /// Opens a result while the panel stays. Null pops the page instead.
  final ValueChanged<SearchTarget>? onOpen;

  /// Closes the panel. Null shows the page's back button.
  final VoidCallback? onClose;

  const SearchPage({
    required this.client,
    this.initialQuery = '',
    this.onOpen,
    this.onClose,
    super.key,
  });

  @override
  State<SearchPage> createState() => SearchPageState();
}

class SearchPageState extends State<SearchPage> {
  late final _input = TextEditingController(text: widget.initialQuery)
    ..selection = TextSelection.collapsed(offset: widget.initialQuery.length);
  final _focus = FocusNode();
  final _scroll = ScrollController();

  MessageSearch? _search;

  /// The result opened last, marked in the panel.
  String? _openedEventId;

  Client get client => widget.client;

  bool get _isPanel => widget.onClose != null;

  /// Replaces the query (e.g. "Search this room" while the panel is open)
  /// and puts the cursor in the field. Results already shown stay until
  /// the new query runs.
  void setQuery(String text) => _setText(text, text.length, focus: true);

  /// What's in the search field now.
  String get query => _input.text;

  /// Puts the cursor back in the search field, keeping the query.
  void focusField() {
    _focus.requestFocus();
    final end = _input.text.length;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _input.selection = TextSelection.collapsed(offset: end);
    });
  }

  void _open(SearchHit hit) {
    final target = SearchTarget(hit.room.id, hit.targetEventId, _input.text);
    final onOpen = widget.onOpen;
    if (onOpen == null) {
      Navigator.of(context).pop(target);
      return;
    }
    setState(() => _openedEventId = hit.targetEventId);
    onOpen(target);
  }

  @override
  void initState() {
    super.initState();
    _input.addListener(_onTextChanged);
    _scroll.addListener(_maybeLoadMore);
  }

  @override
  void dispose() {
    _search?.dispose();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onTextChanged() => setState(() {});

  void _maybeLoadMore() {
    final s = _search;
    if (s == null || !_scroll.hasClients) return;
    final pos = _scroll.position;
    if (pos.pixels >= pos.maxScrollExtent - 400) s.loadMore();
  }

  ResolvedSearch get _resolved => resolveSearch(client, _input.text);

  ActiveFilterInput? get _activeFilter {
    final sel = _input.selection;
    if (!sel.isValid || !sel.isCollapsed || !_focus.hasFocus) return null;
    return activeFilterAt(_input.text, sel.baseOffset);
  }

  void _run() {
    final resolved = _resolved;
    if (resolved.query.isEmpty ||
        resolved.unmatched.isNotEmpty ||
        resolved.rangeProblem != null) {
      setState(() {});
      return;
    }
    _search?.dispose();
    setState(() => _search = MessageSearch(client, resolved));
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _setText(String text, int cursor, {bool focus = false}) {
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: cursor),
    );
    if (!focus) return;
    _focus.requestFocus();
    // Focusing a field can select all of it (web); keep the cursor.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _input.text == text) {
        _input.selection = TextSelection.collapsed(offset: cursor);
      }
    });
  }

  /// Puts `key:` at the end of the query so suggestions show.
  void _startFilter(SearchFilterKey key) {
    var text = _input.text;
    if (text.isNotEmpty && !text.endsWith(' ')) text += ' ';
    text += '${key.key}:';
    _setText(text, text.length, focus: true);
  }

  void _pickSuggestion(ActiveFilterInput active, String value) {
    final (text, cursor) = replaceRange(
      _input.text,
      active.start,
      active.end,
      formatFilterToken(active.key, value),
    );
    _setText(text, cursor, focus: true);
    // Searching just a room or person is useful without keywords too.
    _run();
  }

  /// Asks for a begin and end date and writes them as `since:` and
  /// `until:` filters, replacing any already there.
  Future<void> _pickDateRange() async {
    final resolved = _resolved;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final first = DateTime(2000);
    DateTime clamp(DateTime d) =>
        d.isBefore(first) ? first : (d.isAfter(today) ? today : d);
    final since = resolved.since;
    final until = resolved.untilDay;
    final initial = since == null && until == null
        ? null
        : DateTimeRange(
            start: clamp(since ?? until!),
            end: clamp(until ?? today),
          );
    final picked = await showDateRangePicker(
      context: context,
      firstDate: first,
      lastDate: today,
      currentDate: today,
      initialDateRange: initial != null && !initial.start.isAfter(initial.end)
          ? initial
          : null,
      helpText: 'Search messages sent between',
      saveText: 'Search',
    );
    if (picked == null || !mounted) return;
    final text = setDateRange(_input.text, picked.start, picked.end);
    _setText(text, text.length, focus: true);
    _run();
  }

  void _removeFilter(SearchFilterToken token) {
    final text = removeFilter(_input.text, token);
    _setText(text, text.length);
    if (_search != null) _run();
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final resolved = _resolved;
    final active = _activeFilter;
    final page = Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        automaticallyImplyLeading: !_isPanel,
        // Lines up with the room header beside it.
        toolbarHeight: _isPanel ? 48 : null,
        titleSpacing: _isPanel ? 16 : 0,
        title: TextField(
          controller: _input,
          focusNode: _focus,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _run(),
          onTap: () => setState(() {}),
          style: TextStyle(color: c.text, fontSize: 16),
          decoration: InputDecoration(
            hintText: 'Search messages',
            border: InputBorder.none,
            hintStyle: TextStyle(color: c.muted),
          ),
        ),
        actions: [
          if (_input.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear',
              icon: const Icon(Icons.close),
              onPressed: () {
                _setText('', 0, focus: true);
              },
            ),
          IconButton(
            tooltip: 'Search',
            icon: const Icon(Icons.search),
            onPressed: _run,
          ),
          if (_isPanel)
            IconButton(
              tooltip: 'Close search',
              icon: const Icon(Icons.keyboard_double_arrow_right),
              onPressed: widget.onClose,
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FilterBar(
            filters: resolved.filters,
            onRemove: _removeFilter,
            onAdd: _startFilter,
            onPickDates: _pickDateRange,
          ),
          Divider(height: 1, color: c.divider),
          Expanded(
            child: active != null && active.key.isDate
                ? _DateSuggestions(
                    active: active,
                    onPick: (d) => _pickSuggestion(active, formatSearchDate(d)),
                    onPickRange: _pickDateRange,
                  )
                : active != null
                ? _Suggestions(
                    client: client,
                    active: active,
                    onPick: (v) => _pickSuggestion(active, v),
                  )
                : _search == null
                ? _Help(resolved: resolved)
                : ListenableBuilder(
                    listenable: _search!,
                    builder: (context, _) => _Results(
                      search: _search!,
                      scroll: _scroll,
                      openedEventId: _openedEventId,
                      onOpen: _open,
                    ),
                  ),
          ),
        ],
      ),
    );
    if (!_isPanel) return page;
    // Escape in the panel closes it, like the page's back button.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose!,
      },
      child: page,
    );
  }
}

/// Chips for the filters in the query, plus buttons to add one.
class _FilterBar extends StatelessWidget {
  final List<ResolvedFilter> filters;
  final ValueChanged<SearchFilterToken> onRemove;
  final ValueChanged<SearchFilterKey> onAdd;
  final VoidCallback onPickDates;

  const _FilterBar({
    required this.filters,
    required this.onRemove,
    required this.onAdd,
    required this.onPickDates,
  });

  static String _keyLabel(SearchFilterKey key) => switch (key) {
    SearchFilterKey.inRoom => 'In',
    SearchFilterKey.from => 'From',
    SearchFilterKey.since => 'Since',
    SearchFilterKey.until => 'Until',
  };

  static IconData _keyIcon(SearchFilterKey key) => switch (key) {
    SearchFilterKey.inRoom => Icons.tag,
    SearchFilterKey.from => Icons.person_outline,
    SearchFilterKey.since || SearchFilterKey.until => Icons.event,
  };

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final loc = MaterialLocalizations.of(context);
    final hasDates = filters.any((f) => f.token.key.isDate);
    return Container(
      color: c.sidebar,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final f in filters)
            Tooltip(
              message: f.problem ?? '',
              child: InputChip(
                mouseCursor: clickCursor,
                avatar: Icon(
                  !f.matched ? Icons.error_outline : _keyIcon(f.token.key),
                  size: 18,
                  color: f.matched ? c.accent : c.danger,
                ),
                label: Text(
                  '${_keyLabel(f.token.key)}: '
                  '${f.date != null ? _dateLabel(loc, f.date!) : f.label}',
                ),
                // A date chip reopens the calendar to change the range.
                onPressed: f.token.key.isDate ? onPickDates : null,
                onDeleted: () => onRemove(f.token),
                deleteButtonTooltipMessage: 'Remove filter',
              ),
            ),
          ActionChip(
            mouseCursor: clickCursor,
            avatar: Icon(Icons.add, size: 18, color: c.muted),
            label: const Text('In room'),
            onPressed: () => onAdd(SearchFilterKey.inRoom),
          ),
          ActionChip(
            mouseCursor: clickCursor,
            avatar: Icon(Icons.add, size: 18, color: c.muted),
            label: const Text('From person'),
            onPressed: () => onAdd(SearchFilterKey.from),
          ),
          if (!hasDates)
            ActionChip(
              mouseCursor: clickCursor,
              avatar: Icon(Icons.date_range, size: 18, color: c.muted),
              label: const Text('Date range'),
              onPressed: onPickDates,
            ),
        ],
      ),
    );
  }
}

/// Rooms or people matching a half-typed `in:` / `from:` filter.
class _Suggestions extends StatelessWidget {
  final Client client;
  final ActiveFilterInput active;
  final ValueChanged<String> onPick;

  const _Suggestions({
    required this.client,
    required this.active,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final List<Widget> tiles;
    if (active.key == SearchFilterKey.inRoom) {
      final rooms = matchRooms(client, active.partial)
        ..sort((a, b) {
          // Spaces after rooms, then by activity.
          if (a.isSpace != b.isSpace) return a.isSpace ? 1 : -1;
          return roomActivityTime(b).compareTo(roomActivityTime(a));
        });
      tiles = [
        for (final room in rooms.take(50))
          ListTile(
            leading: MxcAvatar(
              client: client,
              mxc: room.avatar,
              name: room.getLocalizedDisplayname(),
              size: 32,
              radius: room.isDirectChat ? null : 8,
            ),
            title: Text(
              room.getLocalizedDisplayname(),
              style: TextStyle(color: c.text),
            ),
            subtitle: room.isSpace
                ? Text(
                    'Space: every room in it',
                    style: TextStyle(color: c.muted),
                  )
                : room.encrypted
                ? Text(
                    'Encrypted, searched on this device',
                    style: TextStyle(color: c.muted),
                  )
                : null,
            onTap: () => onPick(roomFilterValue(client, room)),
          ),
      ];
    } else {
      final users = matchUsers(client, active.partial);
      tiles = [
        for (final user in users)
          ListTile(
            leading: MxcAvatar(
              client: client,
              mxc: user.avatarUrl,
              name: user.calcDisplayname(),
              size: 32,
            ),
            title: Text(
              user.calcDisplayname(),
              style: TextStyle(color: c.text),
            ),
            subtitle: Text(user.id, style: TextStyle(color: c.muted)),
            onTap: () => onPick(userFilterValue(user)),
          ),
      ];
    }
    if (tiles.isEmpty) {
      return _Message(
        active.key == SearchFilterKey.inRoom
            ? 'No joined room matches "${active.partial}".'
            : 'No one matches "${active.partial}".',
      );
    }
    return ListView(children: tiles);
  }
}

/// Quick dates for a half-typed `since:` / `until:` filter, or a calendar.
/// "Sat, Dec 5", with the year added when it isn't this year.
String _dateLabel(MaterialLocalizations loc, DateTime d) =>
    d.year == DateTime.now().year
    ? loc.formatMediumDate(d)
    : '${loc.formatMediumDate(d)}, ${d.year}';

class _DateSuggestions extends StatelessWidget {
  final ActiveFilterInput active;
  final ValueChanged<DateTime> onPick;
  final VoidCallback onPickRange;

  const _DateSuggestions({
    required this.active,
    required this.onPick,
    required this.onPickRange,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final loc = MaterialLocalizations.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final typed = parseSearchDate(active.partial);
    final options = <(String, DateTime)>[
      ('Today', today),
      ('Yesterday', DateTime(today.year, today.month, today.day - 1)),
      ('A week ago', DateTime(today.year, today.month, today.day - 7)),
      ('A month ago', DateTime(today.year, today.month - 1, today.day)),
      ('A year ago', DateTime(today.year - 1, today.month, today.day)),
    ];
    Widget tile(String title, DateTime d) => ListTile(
      leading: Icon(Icons.event, color: c.muted),
      title: Text(title, style: TextStyle(color: c.text)),
      subtitle: Text(
        '${_dateLabel(loc, d)} · ${formatSearchDate(d)}',
        style: TextStyle(color: c.muted),
      ),
      onTap: () => onPick(d),
    );
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            active.key == SearchFilterKey.since
                ? 'Messages sent on or after a day. Type it as YYYY-MM-DD '
                      'or pick one.'
                : 'Messages sent on or before a day. Type it as YYYY-MM-DD '
                      'or pick one.',
            style: TextStyle(color: c.muted, fontSize: 13),
          ),
        ),
        if (typed != null) tile('Use this date', typed),
        for (final (title, d) in options) tile(title, d),
        ListTile(
          leading: Icon(Icons.date_range, color: c.muted),
          title: Text(
            'Pick a date range on a calendar',
            style: TextStyle(color: c.text),
          ),
          onTap: onPickRange,
        ),
      ],
    );
  }
}

class _Help extends StatelessWidget {
  final ResolvedSearch resolved;

  const _Help({required this.resolved});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final unmatched = resolved.unmatched;
    final style = TextStyle(color: c.muted, fontSize: 14, height: 1.4);
    final code = TextStyle(
      color: c.text,
      fontFamily: 'monospace',
      fontSize: 13,
      backgroundColor: c.input,
    );
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (unmatched.isNotEmpty) ...[
          for (final f in unmatched)
            Text(
              f.problem ?? '',
              style: TextStyle(color: c.danger, fontSize: 14),
            ),
          const SizedBox(height: 16),
        ],
        if (resolved.rangeProblem != null) ...[
          Text(
            resolved.rangeProblem!,
            style: TextStyle(color: c.danger, fontSize: 14),
          ),
          const SizedBox(height: 16),
        ],
        Text(
          'Search messages in your rooms',
          style: TextStyle(
            color: c.text,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        Text.rich(
          TextSpan(
            style: style,
            children: [
              const TextSpan(text: 'Narrow it down with filters:\n'),
              TextSpan(text: 'in:General', style: code),
              const TextSpan(text: '  messages in one room, or a space\n'),
              TextSpan(text: 'from:@alex:example.org', style: code),
              const TextSpan(text: '  messages from one person\n'),
              TextSpan(text: 'since:2026-01-01', style: code),
              const TextSpan(text: '  messages sent on or after a day\n'),
              TextSpan(text: 'until:2026-01-31', style: code),
              const TextSpan(text: '  messages sent on or before a day\n'),
              TextSpan(text: 'in:"Book club"', style: code),
              const TextSpan(text: '  quotes for names with spaces'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          HistoryIndex.usable != null
              ? 'This device keeps a copy of your message history, so every '
                    'room is searched, encrypted ones too. While it is still '
                    'saving older messages, your server searches rooms '
                    'without encryption. Settings › Search shows how far '
                    'it has got.'
              : 'Your server can only search rooms without encryption. '
                    'Encrypted rooms are searched on this device instead: '
                    'what it has stored first, then older messages a page '
                    'at a time.${HistoryIndex.instance == null ? '' : ' Turn '
                              'on Settings › Search › Save message history to '
                              'search everything at once.'}',
          style: style,
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  final String text;

  const _Message(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(color: DampColors.of(context).muted),
    ),
  );
}

class _Results extends StatelessWidget {
  final MessageSearch search;
  final ScrollController scroll;
  final ValueChanged<SearchHit> onOpen;
  final String? openedEventId;

  const _Results({
    required this.search,
    required this.scroll,
    required this.onOpen,
    this.openedEventId,
  });

  @override
  Widget build(BuildContext context) {
    final hits = search.hits;
    final terms = search.search.query.terms;
    return ListView.builder(
      controller: scroll,
      itemCount: hits.length + 2,
      itemBuilder: (context, i) {
        if (i == 0) return _Status(search: search);
        if (i == hits.length + 1) return _Footer(search: search);
        final hit = hits[i - 1];
        return _ResultTile(
          key: ValueKey(hit.targetEventId),
          hit: hit,
          terms: terms,
          selected: hit.targetEventId == openedEventId,
          onTap: () => onOpen(hit),
        );
      },
    );
  }
}

/// What's being searched and how far along it is.
class _Status extends StatelessWidget {
  final MessageSearch search;

  const _Status({required this.search});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final lines = <Widget>[];
    final count = search.hits.length;
    final done = !search.loading;
    lines.add(
      Text(
        done && count == 0
            ? 'No messages found'
            : '$count ${count == 1 ? 'message' : 'messages'}'
                  '${done ? '' : ' so far'}',
        style: TextStyle(color: c.text, fontWeight: FontWeight.w600),
      ),
    );
    if (search.usesIndex && search.indexIncompleteRooms.isNotEmpty) {
      final n = search.indexIncompleteRooms.length;
      lines.add(
        Text(
          'This device is still saving the history of $n '
          '${n == 1 ? 'room' : 'rooms'}, so older messages there may be '
          'missing.',
          style: TextStyle(color: c.muted, fontSize: 13),
        ),
      );
    }
    if (search.localLoading) {
      lines.add(
        Text(
          'Searching ${search.usesServer ? 'encrypted rooms' : 'rooms'} on '
          'this device: ${search.localPassDone} of ${search.localPassTotal}',
          style: TextStyle(color: c.muted, fontSize: 13),
        ),
      );
    }
    if (search.serverError != null) {
      lines.add(
        Text(
          "The server's search failed: ${search.serverError}",
          style: TextStyle(color: c.danger, fontSize: 13),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: lines,
            ),
          ),
          if (search.loading)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
    );
  }
}

/// More server results, or a deeper search of encrypted rooms.
class _Footer extends StatelessWidget {
  final MessageSearch search;

  const _Footer({required this.search});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final children = <Widget>[];
    if (search.canLoadMoreServer || search.canLoadMoreIndex) {
      children.add(
        TextButton(
          onPressed: search.loadMore,
          child: const Text('Load more results'),
        ),
      );
    }
    final more = search.localRoomsWithMore;
    if (!search.localLoading && more.isNotEmpty) {
      final until = search.localSearchedBackTo;
      final what = search.usesServer || search.usesIndex
          ? 'encrypted rooms'
          : 'rooms';
      children.add(
        Text(
          until == null && search.usesIndex
              ? '${more.length} $what are not fully saved on this device '
                    'yet. You can search their older messages now, a page '
                    'at a time.'
              : until == null
              ? 'Older messages in ${more.length} $what are not searched yet.'
              : 'Messages in ${more.length} $what are searched back to '
                    '${MaterialLocalizations.of(context).formatMediumDate(until)}.',
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: 13),
        ),
      );
      children.add(
        TextButton.icon(
          icon: const Icon(Icons.history),
          onPressed: search.loadMoreLocal,
          label: const Text('Search further back'),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(children: children),
    );
  }
}

class _ResultTile extends StatelessWidget {
  final SearchHit hit;
  final List<String> terms;
  final VoidCallback onTap;

  /// The result opened last (panel only).
  final bool selected;

  const _ResultTile({
    required this.hit,
    required this.terms,
    required this.onTap,
    this.selected = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final event = hit.event;
    final room = hit.room;
    final client = room.client;
    final sender = event.senderFromMemoryOrFallback;
    final roomName = room.getLocalizedDisplayname();
    final text = eventSnippet(event).replaceFirst(RegExp(r'^\* '), '');
    return Material(
      color: selected ? c.selected : Colors.transparent,
      child: InkWell(
        mouseCursor: clickCursor,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MxcAvatar(
                client: client,
                mxc: sender.avatarUrl,
                name: sender.calcDisplayname(),
                size: 36,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: sender.calcDisplayname(),
                                  style: TextStyle(
                                    color: c.text,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                TextSpan(
                                  text: '  in $roomName',
                                  style: TextStyle(
                                    color: c.muted,
                                    fontSize: 13,
                                  ),
                                ),
                                if (room.encrypted)
                                  WidgetSpan(
                                    alignment: PlaceholderAlignment.middle,
                                    child: Padding(
                                      padding: const EdgeInsets.only(left: 4),
                                      child: Icon(
                                        Icons.lock,
                                        size: 12,
                                        color: c.muted,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatRoomTimestamp(context, event.originServerTs),
                          style: TextStyle(color: c.muted, fontSize: 12),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      highlightTerms(
                        text,
                        terms,
                        TextStyle(color: c.text, fontSize: 14),
                        TextStyle(
                          color: c.onAccent,
                          backgroundColor: c.accent.withValues(alpha: 0.8),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (event.relationshipType == RelationshipTypes.thread)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          'In a thread',
                          style: TextStyle(color: c.muted, fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// [text] with every case-insensitive match of [terms] in [hit] style.
TextSpan highlightTerms(
  String text,
  List<String> terms,
  TextStyle base,
  TextStyle hit,
) {
  final words = terms.where((t) => t.isNotEmpty).toList();
  if (words.isEmpty) return TextSpan(text: text, style: base);
  final pattern = RegExp(
    words.map(RegExp.escape).join('|'),
    caseSensitive: false,
  );
  final spans = <TextSpan>[];
  var last = 0;
  for (final m in pattern.allMatches(text)) {
    if (m.start > last) {
      spans.add(TextSpan(text: text.substring(last, m.start)));
    }
    spans.add(TextSpan(text: m.group(0), style: hit));
    last = m.end;
  }
  if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
  return TextSpan(style: base, children: spans);
}
