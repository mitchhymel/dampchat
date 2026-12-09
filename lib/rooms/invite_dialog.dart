import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../widgets/hover_ink.dart';
import '../widgets/mxc_avatar.dart';

/// Whether the invite option should show for [room]: you're in it, it isn't
/// a direct chat, and your power level lets you invite.
bool canInviteTo(Room room) =>
    room.membership == Membership.join && !room.isDirectChat && room.canInvite;

/// Finds people (user directory search, people you already chat with, or a
/// typed Matrix ID), lets you pick several and add an optional message, then
/// invites them to [room] (a room or a space). Shows a snackbar with the
/// outcome.
Future<void> showInviteDialog(BuildContext context, Room room) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final result = await showDialog<_InviteResult>(
    context: context,
    useRootNavigator: true,
    builder: (_) => InviteDialog(room: room),
  );
  if (result == null || messenger == null) return;
  final ok = result.invited.length;
  final failed = result.failed;
  final String text;
  if (failed.isEmpty) {
    text = ok == 1 ? 'Invited ${result.invited.single}' : 'Invited $ok people';
  } else {
    final first = failed.entries.first;
    text =
        '${ok > 0 ? 'Invited $ok, but ' : ''}couldn\'t invite '
        '${failed.length == 1 ? first.key : '${failed.length} people'}: '
        '${first.value}';
  }
  messenger.showSnackBar(SnackBar(content: Text(text)));
}

class _InviteResult {
  /// Display names of the people invited.
  final List<String> invited;

  /// Display name -> error, for invites that failed.
  final Map<String, String> failed;

  const _InviteResult(this.invited, this.failed);
}

/// A person who can be picked in [InviteDialog].
class _Person {
  final String id;
  final String? displayName;
  final Uri? avatarUrl;

  const _Person(this.id, {this.displayName, this.avatarUrl});

  String get name => (displayName?.isNotEmpty ?? false) ? displayName! : id;
}

final _mxid = RegExp(r'^@[^:\s]+:[^\s]+$');

class InviteDialog extends StatefulWidget {
  final Room room;

  const InviteDialog({required this.room, super.key});

  @override
  State<InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<InviteDialog> {
  final _search = TextEditingController();
  final _reason = TextEditingController();
  final _searchFocus = FocusNode();

  /// Picked people, in the order they were picked.
  final _picked = <String, _Person>{};

  /// Directory results for the current search, or null while none ran yet.
  List<_Person>? _results;
  bool _searching = false;
  String? _searchError;
  Timer? _debounce;
  int _searchSeq = 0;
  bool _sending = false;

  /// Membership of everyone the room knows about, so people already in it
  /// (or invited, or banned) can't be picked again.
  Map<String, Membership> _members = {};

  Room get room => widget.room;
  Client get client => room.client;

  @override
  void initState() {
    super.initState();
    _members = {
      for (final u in room.getParticipants(Membership.values))
        u.id: u.membership,
    };
    room
        .requestParticipants(Membership.values)
        .then((users) {
          if (!mounted) return;
          setState(
            () => _members = {for (final u in users) u.id: u.membership},
          );
        })
        .catchError((_) {});
    _search.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _reason.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  String get _query => _search.text.trim();

  void _onSearchChanged() {
    _debounce?.cancel();
    final q = _query;
    if (q.isEmpty) {
      setState(() {
        _results = null;
        _searching = false;
        _searchError = null;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 300), () => _runSearch(q));
  }

  Future<void> _runSearch(String q) async {
    final seq = ++_searchSeq;
    try {
      final res = await client.searchUserDirectory(q, limit: 20);
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searching = false;
        _searchError = null;
        _results = [
          for (final p in res.results)
            _Person(
              p.userId,
              displayName: p.displayName,
              avatarUrl: p.avatarUrl,
            ),
        ];
      });
    } catch (e) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searching = false;
        _searchError = 'Search failed: $e';
        _results = const [];
      });
    }
  }

  /// People you share a direct chat or room with, for when nothing is typed
  /// yet. Direct chat partners first.
  List<_Person> _suggestions() {
    final seen = <String>{client.userID ?? ''};
    final out = <_Person>[];
    void add(User u) {
      if (!seen.add(u.id)) return;
      out.add(
        _Person(u.id, displayName: u.displayName, avatarUrl: u.avatarUrl),
      );
    }

    final rooms = [...client.rooms]
      ..sort(
        (a, b) =>
            b.latestEventReceivedTime.compareTo(a.latestEventReceivedTime),
      );
    for (final r in rooms.where((r) => r.isDirectChat)) {
      final id = r.directChatMatrixID;
      if (id != null) add(r.unsafeGetUserFromMemoryOrFallback(id));
    }
    for (final r in rooms.where(
      (r) => !r.isDirectChat && !r.isSpace && r.membership == Membership.join,
    )) {
      for (final u in r.getParticipants()) {
        add(u);
      }
      if (out.length >= 30) break;
    }
    return out.take(30).toList();
  }

  /// What the list shows: suggestions, or search results plus a typed
  /// Matrix ID that the directory didn't return.
  List<_Person> _shown() {
    final q = _query;
    if (q.isEmpty) return _suggestions();
    final lower = q.toLowerCase();
    final list = <_Person>[...?_results];
    // Known people who match locally, in case the directory only searches
    // public rooms (Synapse's default).
    for (final p in _suggestions()) {
      if (list.any((e) => e.id == p.id)) continue;
      if (p.id.toLowerCase().contains(lower) ||
          p.name.toLowerCase().contains(lower)) {
        list.add(p);
      }
    }
    if (_mxid.hasMatch(q) && !list.any((e) => e.id == q)) {
      list.insert(0, _Person(q));
    }
    return list;
  }

  String? _status(String userId) => switch (_members[userId]) {
    Membership.join => 'Already a member',
    Membership.invite => 'Already invited',
    Membership.ban => 'Banned',
    _ => userId == client.userID ? "That's you" : null,
  };

  void _toggle(_Person p) {
    setState(() {
      if (_picked.remove(p.id) == null) _picked[p.id] = p;
    });
  }

  /// Pressing Enter in the search box picks a typed Matrix ID, or the only
  /// result.
  void _onSubmitted(String _) {
    final shown = _shown().where((p) => _status(p.id) == null).toList();
    final q = _query;
    final pick = _mxid.hasMatch(q)
        ? shown.where((p) => p.id == q).firstOrNull
        : shown.length == 1
        ? shown.single
        : null;
    if (pick == null) return;
    setState(() => _picked[pick.id] = pick);
    _search.clear();
    _searchFocus.requestFocus();
  }

  Future<void> _send() async {
    if (_picked.isEmpty || _sending) return;
    setState(() => _sending = true);
    final reason = _reason.text.trim();
    final invited = <String>[];
    final failed = <String, String>{};
    for (final p in _picked.values) {
      try {
        await client.inviteUser(
          room.id,
          p.id,
          reason: reason.isEmpty ? null : reason,
        );
        invited.add(p.name);
      } on MatrixException catch (e) {
        failed[p.name] = e.errorMessage;
      } catch (e) {
        failed[p.name] = e.toString();
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop(_InviteResult(invited, failed));
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final name = room.getLocalizedDisplayname();
    final shown = _shown();
    final narrow = MediaQuery.sizeOf(context).width < 600;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _search,
          focusNode: _searchFocus,
          autofocus: true,
          onSubmitted: _onSubmitted,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'Name or @user:server',
            border: const OutlineInputBorder(),
            isDense: true,
            suffixIcon: _searching
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : null,
          ),
        ),
        if (_picked.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in _picked.values)
                InputChip(
                  avatar: MxcAvatar(
                    client: client,
                    mxc: p.avatarUrl,
                    name: p.name,
                    size: 24,
                  ),
                  label: Text(p.name),
                  tooltip: p.id,
                  onDeleted: _sending ? null : () => _toggle(p),
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
          child: Text(
            _query.isEmpty ? 'PEOPLE YOU KNOW' : 'RESULTS',
            style: TextStyle(
              color: c.muted,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    _searchError ??
                        (_searching
                            ? 'Searching…'
                            : _query.isEmpty
                            ? 'Search for someone by name, or type their '
                                  'full Matrix ID, like @alex:matrix.org.'
                            : 'No one found. Type their full Matrix ID, '
                                  'like @alex:matrix.org.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.muted),
                  ),
                )
              : ListView.builder(
                  itemCount: shown.length,
                  itemBuilder: (context, i) {
                    final p = shown[i];
                    final status = _status(p.id);
                    final picked = _picked.containsKey(p.id);
                    return _PersonTile(
                      client: client,
                      person: p,
                      status: status,
                      picked: picked,
                      onTap: status != null || _sending
                          ? null
                          : () => _toggle(p),
                    );
                  },
                ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _reason,
          enabled: !_sending,
          maxLength: 300,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Message (optional)',
            helperText: 'Shown with the invite.',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
      ],
    );

    final actions = [
      TextButton(
        onPressed: _sending ? null : () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _picked.isEmpty || _sending ? null : _send,
        child: _sending
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(_picked.length > 1 ? 'Invite ${_picked.length}' : 'Invite'),
      ),
    ];

    final title = Text(
      'Invite people to $name',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    final subtitle = Text(
      room.isSpace
          ? 'They can join the space, then the rooms in it they can see.'
          : room.encrypted
          ? "This room is encrypted. Depending on the room's history "
                'settings, they may not see older messages.'
          : 'They get an invite they can accept or decline.',
      style: TextStyle(color: c.muted, fontSize: 13),
    );

    if (narrow) {
      return Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.close),
              onPressed: _sending ? null : () => Navigator.of(context).pop(),
            ),
            title: title,
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: actions.last,
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                subtitle,
                const SizedBox(height: 12),
                Expanded(child: body),
              ],
            ),
          ),
        ),
      );
    }

    return AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [title, const SizedBox(height: 4), subtitle],
      ),
      content: SizedBox(width: 460, height: 460, child: body),
      actions: actions,
    );
  }
}

class _PersonTile extends StatelessWidget {
  final Client client;
  final _Person person;
  final String? status;
  final bool picked;
  final VoidCallback? onTap;

  const _PersonTile({
    required this.client,
    required this.person,
    required this.status,
    required this.picked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final disabled = status != null;
    return HoverInk(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Opacity(
          opacity: disabled ? 0.55 : 1,
          child: Row(
            children: [
              MxcAvatar(
                client: client,
                mxc: person.avatarUrl,
                name: person.name,
                size: 36,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      person.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      status ?? person.id,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.muted, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              if (!disabled)
                Icon(
                  picked ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: picked ? c.accent : c.muted,
                  size: 22,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
