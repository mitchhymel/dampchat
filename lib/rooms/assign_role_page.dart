import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';

/// A role picked on [AssignRolePage]: give [userId] the power level [level].
typedef RoleAssignment = ({String userId, int level});

/// Full-screen picker that finds a member of a room or space by name and
/// picks a role (power level) for them. Pops with a [RoleAssignment], or
/// null when cancelled. The caller writes m.room.power_levels.
///
/// Follows the spec's rules for changing a user's level: you can only grant
/// levels up to your own, and you can only change members whose level is
/// below yours (or yourself).
class AssignRolePage extends StatefulWidget {
  final Room room;

  /// Current level of each user listed in the power levels `users` map,
  /// including changes not synced back yet.
  final Map<String, int> users;

  /// Level of anyone not in [users] (`users_default`).
  final int usersDefault;

  const AssignRolePage({
    required this.room,
    required this.users,
    required this.usersDefault,
    super.key,
  });

  @override
  State<AssignRolePage> createState() => _AssignRolePageState();
}

class _AssignRolePageState extends State<AssignRolePage> {
  final _search = TextEditingController();
  late Future<List<User>> _members;

  Room get room => widget.room;
  String? get _me => room.client.userID;
  int get _own => room.ownPowerLevel.level;

  @override
  void initState() {
    super.initState();
    _members = room.requestParticipants(const [
      Membership.join,
      Membership.invite,
    ]);
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _isOwner(String userId) =>
      room.getPowerLevelByUserId(userId).level == PowerLevel.ownerPowerLevel;

  int _levelOf(String userId) => _isOwner(userId)
      ? PowerLevel.ownerPowerLevel
      : widget.users[userId] ?? widget.usersDefault;

  /// Creators of rooms (version 12 and up) keep their role for good.
  bool _canChange(String userId) =>
      !_isOwner(userId) && (userId == _me || _levelOf(userId) < _own);

  List<User> _filter(List<User> members) {
    final q = _search.text.trim().toLowerCase();
    final list = [
      for (final m in members)
        if (q.isEmpty ||
            m.calcDisplayname().toLowerCase().contains(q) ||
            m.id.toLowerCase().contains(q))
          m,
    ];
    // People you can give a role first, then by name.
    list.sort((a, b) {
      final ca = _canChange(a.id), cb = _canChange(b.id);
      if (ca != cb) return ca ? -1 : 1;
      return a.calcDisplayname().toLowerCase().compareTo(
        b.calcDisplayname().toLowerCase(),
      );
    });
    return list;
  }

  Future<void> _pick(User user) async {
    final level = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => RoleSheet(
        room: room,
        user: user,
        current: _levelOf(user.id),
        own: _own,
        isMe: user.id == _me,
      ),
    );
    if (level == null || !mounted) return;
    if (user.id == _me && level < _own) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Lower your own role?'),
          content: Text(
            "You won't be able to undo this. Only someone with a higher "
            'role than you could give it back.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Lower my role'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    Navigator.pop<RoleAssignment>(context, (userId: user.id, level: level));
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.chat,
        title: const Text('Give someone a role'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  controller: _search,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search members by name',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear',
                            icon: const Icon(Icons.close),
                            onPressed: _search.clear,
                          ),
                    filled: true,
                    fillColor: c.input,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: FutureBuilder<List<User>>(
                  future: _members,
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return _Message(
                        "Couldn't load members: ${snap.error}",
                        color: c.danger,
                      );
                    }
                    if (!snap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final members = _filter(snap.data!);
                    if (members.isEmpty) {
                      return _Message(
                        _search.text.trim().isEmpty
                            ? 'No members yet.'
                            : 'Nobody matches "${_search.text.trim()}".',
                        color: c.muted,
                      );
                    }
                    return ListView.builder(
                      itemCount: members.length,
                      itemBuilder: (context, i) {
                        final m = members[i];
                        final level = _levelOf(m.id);
                        final can = _canChange(m.id);
                        final name = m.calcDisplayname();
                        return ListTile(
                          enabled: can,
                          leading: Opacity(
                            opacity: can ? 1 : 0.5,
                            child: MxcAvatar(
                              client: room.client,
                              mxc: m.avatarUrl,
                              name: name,
                              size: 40,
                            ),
                          ),
                          title: Text(
                            m.id == _me ? '$name (you)' : name,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            [
                              m.id,
                              if (m.membership == Membership.invite) 'invited',
                              if (_isOwner(m.id))
                                "creator, role can't change"
                              else if (!can)
                                'role at or above yours',
                            ].join('  ·  '),
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: _RoleChip(level: level),
                          onTap: can ? () => _pick(m) : null,
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  final Color color;

  const _Message(this.text, {required this.color});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: color),
      ),
    ),
  );
}

/// Name of a single member's role at [level].
String roleName(int level) => switch (level) {
  PowerLevel.ownerPowerLevel => 'Owner',
  >= 100 => level == 100 ? 'Admin' : 'Admin ($level)',
  >= 50 => level == 50 ? 'Moderator' : 'Moderator ($level)',
  0 => 'Member',
  _ => 'Level $level',
};

class _RoleChip extends StatelessWidget {
  final int level;

  const _RoleChip({required this.level});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: level >= 50 ? c.accent.withValues(alpha: 0.18) : c.input,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        roleName(level),
        style: TextStyle(
          color: level >= 50 ? c.accent : c.muted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Bottom sheet with the roles you can give [user]. Pops with the level.
class RoleSheet extends StatefulWidget {
  final Room room;
  final User user;
  final int current;
  final int own;
  final bool isMe;

  const RoleSheet({
    required this.room,
    required this.user,
    required this.current,
    required this.own,
    required this.isMe,
    super.key,
  });

  @override
  State<RoleSheet> createState() => _RoleSheetState();
}

class _RoleSheetState extends State<RoleSheet> {
  static const _presets = [
    (0, 'Member', 'Can do what everyone can do'),
    (50, 'Moderator', 'Usually can remove, ban and delete messages'),
    (100, 'Admin', 'Usually can change every setting'),
  ];

  /// Level of the chosen preset, or [_customKey] for "Custom level".
  late int _preset;
  static const _customKey = -(1 << 31) - 1;
  late final _custom = TextEditingController(text: '${widget.current}');

  @override
  void initState() {
    super.initState();
    _preset = _presets.any((p) => p.$1 == widget.current)
        ? widget.current
        : _customKey;
    _custom.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  int? get _chosen =>
      _preset == _customKey ? int.tryParse(_custom.text.trim()) : _preset;

  String? get _customError {
    if (_preset != _customKey) return null;
    final v = int.tryParse(_custom.text.trim());
    if (v == null) return 'Enter a whole number';
    if (v > widget.own) {
      return "Can't be higher than your own level (${widget.own})";
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final name = widget.user.calcDisplayname();
    final chosen = _chosen;
    final valid =
        chosen != null && _customError == null && chosen != widget.current;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                leading: MxcAvatar(
                  client: widget.room.client,
                  mxc: widget.user.avatarUrl,
                  name: name,
                  size: 40,
                ),
                title: Text(
                  widget.isMe ? '$name (you)' : name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('Currently ${roleName(widget.current)}'),
              ),
              const Divider(),
              RadioGroup<int>(
                groupValue: _preset,
                onChanged: (v) => setState(() => _preset = v ?? _preset),
                child: Column(
                  children: [
                    for (final (level, label, hint) in _presets)
                      RadioListTile<int>(
                        value: level,
                        enabled: level <= widget.own,
                        title: Text(label),
                        subtitle: Text(
                          level <= widget.own
                              ? '$hint  ·  level $level'
                              : 'Higher than your own role',
                        ),
                      ),
                    RadioListTile<int>(
                      value: _customKey,
                      title: const Text('Custom level'),
                      subtitle: Text(
                        widget.own == PowerLevel.ownerPowerLevel
                            ? 'Any level'
                            : 'Any level up to ${widget.own}',
                      ),
                    ),
                  ],
                ),
              ),
              if (_preset == _customKey)
                Padding(
                  padding: const EdgeInsets.fromLTRB(72, 0, 24, 8),
                  child: TextField(
                    controller: _custom,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(
                      signed: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'^-?\d*')),
                    ],
                    decoration: InputDecoration(
                      labelText: 'Power level',
                      errorText: _customError,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: FilledButton(
                  onPressed: valid
                      ? () => Navigator.pop(context, chosen)
                      : null,
                  child: Text(
                    chosen == null || !valid
                        ? 'Assign role'
                        : 'Make $name ${_article(roleName(chosen))}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              Text(
                'What each role can do is set under "Who can…" in '
                '${widget.room.isSpace ? 'space' : 'room'} settings.',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted, fontSize: 12),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  static String _article(String role) => role.startsWith('Level')
      ? 'level ${role.substring(6)}'
      : RegExp('^[AEIOU]').hasMatch(role)
      ? 'an $role'
      : 'a $role';
}
