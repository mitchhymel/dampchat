import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:mime/mime.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' hide Visibility;
import 'package:matrix/matrix.dart' as mx show Visibility;

import '../calls/rtc_membership.dart';
import '../emotes/image_pack_page.dart';
import '../emotes/image_packs.dart';
import '../home/room_actions_sheet.dart';
import '../messages/user_sheet.dart';
import '../settings/notification_settings.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import '../widgets/side_panel.dart';
import 'assign_role_page.dart';
import 'invite_dialog.dart';
import 'member_colors.dart';
import 'room_background.dart';
import 'room_upgrade.dart';
import 'space_children.dart';
import '../widgets/hover_ink.dart';

/// Settings for one room, from the room state events the Matrix spec
/// defines: name, topic and avatar; join rules, guest access and directory
/// listing; addresses; history visibility; encryption; and power levels.
/// Every control checks the user's power level and is read-only without it.
///
/// For a space it's the space settings: the same events, minus the ones
/// that only make sense for messages (encryption, notifications), plus the
/// space's rooms (m.space.child).
class RoomSettingsPage extends StatefulWidget {
  final Room room;

  /// Called after the user leaves the room from here.
  final VoidCallback onLeft;

  /// Opens a room by ID, for "Send message" on a member's profile sheet.
  /// Without it that action is hidden.
  final ValueChanged<String>? onOpenRoom;

  const RoomSettingsPage({
    required this.room,
    required this.onLeft,
    this.onOpenRoom,
    super.key,
  });

  @override
  State<RoomSettingsPage> createState() => _RoomSettingsPageState();
}

class _RoomSettingsPageState extends State<RoomSettingsPage> {
  late final _name = TextEditingController(text: room.name);
  late final _topic = TextEditingController(text: room.topic);
  final _newAlias = TextEditingController();
  StreamSubscription? _updates;

  bool _saving = false;
  bool? _published;
  List<String>? _aliases;

  /// Changes already sent but not synced back yet, shown in the meantime so
  /// controls don't snap back.
  final _pending = <String, Object?>{};

  Room get room => widget.room;
  Client get client => room.client;
  bool get isSpace => room.isSpace;

  /// "room" or "space", for labels.
  String get _noun => isSpace ? 'space' : 'room';

  @override
  void initState() {
    super.initState();
    _updates = client.onSync.stream
        .where((s) => s.rooms?.join?.containsKey(room.id) ?? false)
        .listen((_) {
          if (!mounted) return;
          setState(_pending.clear);
          _loadRoleMemberships();
        });
    _loadDirectoryState();
    _loadFullState();
    _loadRoleMemberships();
  }

  /// Membership ('join', 'ban', 'leave', ...) of each person in the power
  /// levels `users` map. Rooms lazy-load members, so ask the server for
  /// anyone whose member event isn't here. 'none' when they were never in
  /// the room.
  final _roleMemberships = <String, String>{};

  Future<void> _loadRoleMemberships() async {
    if (room.partial) await room.postLoad();
    for (final id in _users.keys) {
      if (_roleMemberships.containsKey(id)) continue;
      final local = room
          .getState(EventTypes.RoomMember, id)
          ?.content
          .tryGet<String>('membership');
      if (local != null) {
        _roleMemberships[id] = local;
        continue;
      }
      try {
        final content = await client.getRoomStateWithKey(
          room.id,
          EventTypes.RoomMember,
          id,
        );
        _roleMemberships[id] = content.tryGet<String>('membership') ?? 'none';
      } on MatrixException catch (e) {
        if (e.error == MatrixError.M_NOT_FOUND) _roleMemberships[id] = 'none';
      } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  /// Membership of [id], preferring a member event that arrived since
  /// [_loadRoleMemberships] ran.
  String? _membershipOf(String id) =>
      room
          .getState(EventTypes.RoomMember, id)
          ?.content
          .tryGet<String>('membership') ??
      _roleMemberships[id];

  /// Rooms restored from the local store only carry their important state
  /// (name, avatar, ...). Load the rest (topic, join rules, power levels,
  /// history visibility) before showing it.
  Future<void> _loadFullState() async {
    if (!room.partial) return;
    final topicBefore = _topic.text;
    await room.postLoad();
    if (!mounted) return;
    setState(() {
      if (_topic.text == topicBefore) _topic.text = room.topic;
      if (_name.text.isEmpty) _name.text = room.name;
    });
  }

  @override
  void dispose() {
    _updates?.cancel();
    _name.dispose();
    _topic.dispose();
    _newAlias.dispose();
    super.dispose();
  }

  Future<void> _loadDirectoryState() async {
    try {
      final visibility = await client.getRoomVisibilityOnDirectory(room.id);
      final aliases = await client.getLocalAliases(room.id);
      if (!mounted) return;
      setState(() {
        _published = visibility == mx.Visibility.public;
        _aliases = aliases;
      });
    } catch (e) {
      Logs().w('Could not load directory state for ${room.id}', e);
      if (mounted) setState(() => _aliases = const []);
    }
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Runs a change, showing [pendingValue] under [key] until the room
  /// state syncs back, and reports a failure.
  Future<void> _run(
    String what,
    Future<void> Function() action, {
    String? key,
    Object? pendingValue,
  }) async {
    if (key != null) setState(() => _pending[key] = pendingValue);
    try {
      await action();
    } catch (e) {
      if (key != null && mounted) setState(() => _pending.remove(key));
      if (mounted) _snack('Could not change $what: ${_errorText(e)}');
    }
  }

  String _errorText(Object e) =>
      e is MatrixException ? e.errorMessage : e.toString();

  bool get _detailsChanged =>
      _name.text.trim() != room.name || _topic.text.trim() != room.topic;

  Future<void> _saveDetails() async {
    setState(() => _saving = true);
    try {
      if (_name.text.trim() != room.name) await room.setName(_name.text.trim());
      if (_topic.text.trim() != room.topic) {
        await room.setDescription(_topic.text.trim());
      }
      if (mounted) _snack('Saved');
    } catch (e) {
      if (mounted) _snack('Could not save: ${_errorText(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Avatar picked or removed here but not synced back yet: shown right
  /// away instead of the old picture. [_avatarWas] is the avatar when the
  /// change was sent; once the room's avatar differs, sync caught up.
  Uint8List? _avatarPreview;
  bool _avatarRemoving = false;
  Uri? _avatarWas;
  bool _avatarBusy = false;

  bool get _avatarPending =>
      (_avatarPreview != null || _avatarRemoving) && room.avatar == _avatarWas;

  /// Picks an image, shrinks it to avatar size and sets it as the room's
  /// m.room.avatar, with the image info the spec allows (mimetype, size,
  /// width, height).
  Future<void> _changeAvatar() async {
    final List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles(type: FileType.image);
    } catch (e) {
      _snack("Couldn't open the file picker: $e");
      return;
    }
    if (picked.isEmpty) return;
    final file = picked.first;
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (e) {
      _snack("Couldn't read ${file.name}: $e");
      return;
    }
    if (!mounted) return;
    setState(() {
      _avatarWas = room.avatar;
      _avatarPreview = bytes;
      _avatarRemoving = false;
      _avatarBusy = true;
    });
    try {
      // Avatars show at 96px at most; 512px keeps them sharp on high-DPI
      // screens without uploading a multi-megabyte photo.
      final image = await MatrixImageFile.shrink(
        bytes: bytes,
        name: file.name,
        mimeType: lookupMimeType(file.name, headerBytes: bytes),
        maxDimension: 512,
        nativeImplementations: client.nativeImplementations,
      );
      final url = await client.uploadContent(
        image.bytes,
        filename: image.name,
        contentType: image.mimeType,
      );
      await client.setRoomStateWithKey(room.id, EventTypes.RoomAvatar, '', {
        'url': url.toString(),
        'info': {
          'mimetype': image.mimeType,
          'size': image.size,
          if (image.width != null) 'w': image.width,
          if (image.height != null) 'h': image.height,
        },
      });
    } catch (e) {
      if (mounted) {
        setState(() => _avatarPreview = null);
        _snack('Could not change the avatar: ${_errorText(e)}');
      }
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  Future<void> _removeAvatar() async {
    setState(() {
      _avatarWas = room.avatar;
      _avatarPreview = null;
      _avatarRemoving = true;
      _avatarBusy = true;
    });
    try {
      // An m.room.avatar without a url removes the avatar (spec).
      await client.setRoomStateWithKey(room.id, EventTypes.RoomAvatar, '', {});
    } catch (e) {
      if (mounted) {
        setState(() => _avatarRemoving = false);
        _snack('Could not remove the avatar: ${_errorText(e)}');
      }
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  Future<void> _setJoinRule(JoinRules rule) async {
    final parents = _parentSpaceIds;
    await _run(
      'who can join',
      () => room.setJoinRules(
        rule,
        allowConditionRoomIds: rule == JoinRules.restricted ? parents : null,
      ),
      key: 'join',
      pendingValue: rule,
    );
  }

  /// Joined spaces that list this room as a child; restricted rooms let
  /// their members in.
  List<String> get _parentSpaceIds => client.rooms
      .where(
        (r) =>
            r.isSpace &&
            r.membership == Membership.join &&
            r.spaceChildren.any((c) => c.roomId == room.id),
      )
      .map((r) => r.id)
      .toList();

  Future<void> _setPublished(bool published) async {
    setState(() => _published = published);
    try {
      await client.setRoomVisibilityOnDirectory(
        room.id,
        visibility: published ? mx.Visibility.public : mx.Visibility.private,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _published = !published);
      _snack('Could not change the directory listing: ${_errorText(e)}');
    }
  }

  Future<void> _addAlias() async {
    var alias = _newAlias.text.trim();
    if (alias.isEmpty) return;
    if (!alias.startsWith('#')) alias = '#$alias';
    if (!alias.contains(':')) alias = '$alias:${client.userID!.domain}';
    try {
      await client.setRoomAlias(alias, room.id);
      // The first address becomes the main one.
      if (room.canonicalAlias.isEmpty) await _setCanonical(alias);
      _newAlias.clear();
      await _loadDirectoryState();
    } catch (e) {
      if (mounted) _snack('Could not add $alias: ${_errorText(e)}');
    }
  }

  Future<void> _setCanonical(String? alias) {
    final current = room.getState(EventTypes.RoomCanonicalAlias)?.content;
    final alt = (current?['alt_aliases'] as List?)?.cast<String>() ?? [];
    return _run(
      'the main address',
      () => client.setRoomStateWithKey(
        room.id,
        EventTypes.RoomCanonicalAlias,
        '',
        {'alias': ?alias, if (alt.isNotEmpty) 'alt_aliases': alt},
      ),
    );
  }

  Future<void> _removeAlias(String alias) async {
    try {
      if (room.canonicalAlias == alias) await _setCanonical(null);
      await client.deleteRoomAlias(alias);
      await _loadDirectoryState();
    } catch (e) {
      if (mounted) _snack('Could not remove $alias: ${_errorText(e)}');
    }
  }

  Future<void> _enableEncryption() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Turn on encryption?'),
        content: const Text(
          'Once on, encryption can not be turned off for this room. Bridges '
          'and bots that read the room may stop working.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Turn on'),
          ),
        ],
      ),
    );
    if (ok == true) await _run('encryption', room.enableEncryption);
  }

  Map<String, Object?> get _powerLevels =>
      room.getState(EventTypes.RoomPowerLevels)?.content ?? {};

  /// Writes a change to m.room.power_levels. [path] is e.g. ['ban'] or
  /// ['notifications', 'room'] or ['users', '@a:b']; a null [level]
  /// removes the entry.
  Future<void> _setPowerLevel(List<String> path, int? level) {
    final content =
        jsonDecode(jsonEncode(_powerLevels)) as Map<String, dynamic>;
    var map = content;
    for (final key in path.take(path.length - 1)) {
      map = (map[key] ??= <String, dynamic>{}) as Map<String, dynamic>;
    }
    // Image packs are written under the stable and the unstable event
    // type, so both need the same level.
    final keys = [
      path.last,
      if (path.length == 2 &&
          path.first == 'events' &&
          path.last == roomPackType)
        roomPackTypeUnstable,
    ];
    for (final key in keys) {
      if (level == null) {
        map.remove(key);
      } else {
        map[key] = level;
      }
    }
    return _run(
      'permissions',
      () => client.setRoomStateWithKey(
        room.id,
        EventTypes.RoomPowerLevels,
        '',
        content,
      ),
      key: 'pl:${path.join('/')}',
      pendingValue: level,
    );
  }

  Future<void> _upgrade() async {
    final newId = await showUpgradeRoomDialog(context, room);
    if (newId != null && mounted) widget.onOpenRoom?.call(newId);
  }

  Future<void> _leave() async {
    if (!await confirmLeaveRoom(context, room)) return;
    try {
      await room.leave();
      widget.onLeft();
      if (!mounted) return;
      // As a side panel, close it; as a page, go back.
      final panel = SidePanelScope.maybeOf(context);
      if (panel != null) {
        panel.onClose();
      } else {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) _snack('Could not leave: ${_errorText(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Scaffold(
      backgroundColor: c.chat,
      appBar: sidePanelAppBar(
        context,
        backgroundColor: c.sidebar,
        title: Text(room.isSpace ? 'Space settings' : 'Room settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          for (final section in [
            _details(c),
            if (isSpace) _rooms(c),
            if (isSpace) _memberColors(c),
            _emotes(c),
            _access(c),
            _addresses(c),
            _history(c),
            if (!isSpace) _security(c),
            _roles(c),
            _advanced(c),
          ])
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: section,
              ),
            ),
        ],
      ),
    );
  }

  /// The room picture. With permission, tapping it (or the button under
  /// it) picks a new one; "Remove" clears it.
  Widget _avatarEditor(DampColors c, String name, bool canAvatar) {
    const size = 96.0;
    final radius = room.isDirectChat ? null : 28.0;
    final pending = _avatarPending;
    final preview = pending ? _avatarPreview : null;
    final hasAvatar = pending ? preview != null : room.avatar != null;
    Widget picture = preview != null
        ? ClipRRect(
            borderRadius: BorderRadius.circular(radius ?? size / 2),
            child: Image.memory(
              preview,
              width: size,
              height: size,
              fit: BoxFit.cover,
            ),
          )
        : MxcAvatar(
            client: client,
            mxc: pending && _avatarRemoving ? null : room.avatar,
            name: name,
            size: size,
            radius: radius,
          );
    if (_avatarBusy) {
      picture = Stack(
        alignment: Alignment.center,
        children: [
          Opacity(opacity: 0.5, child: picture),
          const SizedBox.square(
            dimension: 32,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
        ],
      );
    }
    if (!canAvatar) return picture;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: 'Change $_noun picture',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: _avatarBusy ? null : _changeAvatar,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  picture,
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: CircleAvatar(
                      radius: 16,
                      backgroundColor: c.accent,
                      child: Icon(
                        Icons.photo_camera,
                        size: 17,
                        color: c.onAccent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton.icon(
              onPressed: _avatarBusy ? null : _changeAvatar,
              icon: const Icon(Icons.upload, size: 18),
              label: Text(hasAvatar ? 'Change picture' : 'Add picture'),
            ),
            if (hasAvatar)
              TextButton.icon(
                onPressed: _avatarBusy ? null : _removeAvatar,
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Remove'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _details(DampColors c) {
    final canName = room.canChangeStateEvent(EventTypes.RoomName);
    final canTopic = room.canChangeStateEvent(EventTypes.RoomTopic);
    final canAvatar = room.canChangeStateEvent(EventTypes.RoomAvatar);
    final name = room.getLocalizedDisplayname();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: _avatarEditor(c, name, canAvatar)),
          const SizedBox(height: 20),
          TextField(
            controller: _name,
            enabled: canName,
            decoration: InputDecoration(
              labelText: isSpace ? 'Space name' : 'Room name',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _topic,
            enabled: canTopic,
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Topic'),
            onChanged: (_) => setState(() {}),
          ),
          if (canName || canTopic) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _detailsChanged && !_saving ? _saveDetails : null,
                child: Text(_saving ? 'Saving…' : 'Save'),
              ),
            ),
          ],
          if (!canName && !canTopic && !canAvatar)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                "You don't have permission to change this $_noun's details.",
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            ),
          if (canInviteTo(room)) ...[
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person_add_alt_1_outlined),
              title: const Text('Invite people'),
              subtitle: Text('Send someone an invite to this $_noun'),
              onTap: () => showInviteDialog(context, room),
            ),
          ],
          if (!isSpace) ...[
            const SizedBox(height: 8),
            _NotificationLevelRow(room: room, onError: (e) => _snack('$e')),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.wallpaper_outlined),
              title: const Text('Background'),
              subtitle: Text(
                ChatBackground.ofRoom(room).isNone
                    ? 'Default · only you see this'
                    : 'Custom · only you see this',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      ChatBackgroundPage(client: client, room: room),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Rooms listed in this space (m.space.child events with a non-empty via).
  int get _spaceChildCount =>
      (room.states[EventTypes.SpaceChild] ?? {}).values.where((e) {
        final via = e.content['via'];
        return via is List && via.isNotEmpty;
      }).length;

  // Collapsed by default: a space with many rooms would otherwise push the
  // rest of the settings far down the page.
  Widget _rooms(DampColors c) => _Section(
    title: 'Rooms',
    count: _spaceChildCount,
    collapsible: true,
    children: [
      _Hint(
        'Rooms listed in this space, in order. Suggested rooms are '
        'highlighted to new members.',
      ),
      SpaceChildrenList(space: room, onMessage: _snack),
    ],
  );

  Widget _memberColors(DampColors c) => MemberColorsSection(
    space: room,
    section: (children) => _Section(title: 'Member colors', children: children),
    hint: _Hint.new,
    onMessage: _snack,
  );

  Widget _access(DampColors c) {
    final canJoinRules = room.canChangeJoinRules;
    final rule = (_pending['join'] as JoinRules?) ?? room.joinRules;
    final hasParents = _parentSpaceIds.isNotEmpty;
    final canGuests = room.canChangeStateEvent(EventTypes.GuestAccess);
    final guests = (_pending['guest'] as GuestAccess?) ?? room.guestAccess;
    final options = [
      (
        JoinRules.invite,
        'Private (invite only)',
        'Only people who are invited can join.',
      ),
      if (hasParents || rule == JoinRules.restricted)
        (
          JoinRules.restricted,
          isSpace ? 'Members of a parent space' : 'Space members',
          'Anyone in a parent space can find and join.',
        ),
      (
        JoinRules.knock,
        'Ask to join',
        'Anyone can ask; members with invite rights approve.',
      ),
      (JoinRules.public, 'Public', 'Anyone can find and join.'),
    ];
    return _Section(
      title: 'Access',
      children: [
        _Subheading('Who can join'),
        RadioGroup<JoinRules>(
          groupValue: rule,
          onChanged: (r) {
            if (canJoinRules && r != null && r != rule) _setJoinRule(r);
          },
          child: Column(
            children: [
              for (final (value, title, subtitle) in options)
                RadioListTile<JoinRules>(
                  value: value,
                  enabled: canJoinRules,
                  title: Text(title),
                  subtitle: Text(subtitle),
                ),
            ],
          ),
        ),
        SwitchListTile(
          title: const Text('Allow guests'),
          subtitle: Text(
            'Guest accounts (no registration) can join this $_noun.',
          ),
          value: guests == GuestAccess.canJoin,
          onChanged: canGuests
              ? (v) => _run(
                  'guest access',
                  () => room.setGuestAccess(
                    v ? GuestAccess.canJoin : GuestAccess.forbidden,
                  ),
                  key: 'guest',
                  pendingValue: v ? GuestAccess.canJoin : GuestAccess.forbidden,
                )
              : null,
        ),
        if (!isSpace && !room.isDirectChat)
          SwitchListTile(
            title: const Text('Let everyone join calls'),
            subtitle: const Text(
              'Members can start and join video calls. When off, only '
              'moderators can.',
            ),
            value: (_pending['calls'] as bool?) ?? callsOpenToEveryone(room),
            onChanged:
                room.canChangeStateEvent(EventTypes.RoomPowerLevels) &&
                    !((_pending['calls'] as bool?) ?? callsOpenToEveryone(room))
                ? (v) => _run(
                    'call permissions',
                    () => allowCallsForEveryone(room),
                    key: 'calls',
                    pendingValue: true,
                  )
                : null,
          ),
        if (_published != null)
          SwitchListTile(
            title: const Text('Show in the room directory'),
            subtitle: Text(
              'List this $_noun in ${client.userID!.domain}\'s public '
              'directory.',
            ),
            value: _published!,
            onChanged: canJoinRules ? _setPublished : null,
          ),
      ],
    );
  }

  Widget _addresses(DampColors c) {
    final canCanonical = room.canChangeStateEvent(
      EventTypes.RoomCanonicalAlias,
    );
    final aliases = _aliases;
    final main = room.canonicalAlias;
    final all = {if (main.isNotEmpty) main, ...?aliases}.toList();
    return _Section(
      title: 'Addresses',
      children: [
        _Hint(
          'Addresses like #$_noun:server let people find and join this '
          '$_noun.',
        ),
        if (aliases == null)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (all.isEmpty)
          _Hint('This $_noun has no addresses yet.')
        else
          for (final alias in all)
            ListTile(
              leading: Icon(
                alias == main ? Icons.star : Icons.link,
                color: alias == main ? c.accent : c.muted,
              ),
              title: Text(alias),
              subtitle: alias == main ? const Text('Main address') : null,
              trailing: PopupMenuButton<void>(
                icon: Icon(Icons.more_vert, color: c.muted),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    onTap: () => Clipboard.setData(ClipboardData(text: alias)),
                    child: const Text('Copy'),
                  ),
                  if (canCanonical && alias != main)
                    PopupMenuItem(
                      onTap: () => _setCanonical(alias),
                      child: const Text('Make main address'),
                    ),
                  if (aliases.contains(alias))
                    PopupMenuItem(
                      onTap: () => _removeAlias(alias),
                      child: Text('Remove', style: TextStyle(color: c.danger)),
                    ),
                ],
              ),
            ),
        if (canCanonical)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _newAlias,
                    decoration: InputDecoration(
                      hintText: '#new-address:${client.userID!.domain}',
                    ),
                    onSubmitted: (_) => _addAlias(),
                  ),
                ),
                IconButton(
                  tooltip: 'Add address',
                  icon: const Icon(Icons.add),
                  onPressed: _addAlias,
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _history(DampColors c) {
    final can = room.canChangeStateEvent(EventTypes.HistoryVisibility);
    final value =
        (_pending['history'] as HistoryVisibility?) ?? room.historyVisibility;
    const options = [
      (
        HistoryVisibility.shared,
        'Members (since they could see the room)',
        'New members can read everything sent since this option was chosen.',
      ),
      (
        HistoryVisibility.invited,
        'Members, since they were invited',
        "Members can't read messages from before their invite.",
      ),
      (
        HistoryVisibility.joined,
        'Members, since they joined',
        "Members can't read messages from before they joined.",
      ),
      (
        HistoryVisibility.worldReadable,
        'Anyone',
        'Anyone can read the history, even without joining.',
      ),
    ];
    return _Section(
      title: 'Who can read history',
      children: [
        RadioGroup<HistoryVisibility>(
          groupValue: value,
          onChanged: (v) {
            if (!can || v == null || v == value) return;
            _run(
              'history visibility',
              () => room.setHistoryVisibility(v),
              key: 'history',
              pendingValue: v,
            );
          },
          child: Column(
            children: [
              for (final (v, title, subtitle) in options)
                RadioListTile<HistoryVisibility>(
                  value: v,
                  enabled: can,
                  title: Text(title),
                  subtitle: Text(subtitle),
                ),
            ],
          ),
        ),
        if (isSpace)
          _Hint(
            'Choose Anyone so people who are not members yet can preview '
            'the rooms in this space.',
          )
        else
          _Hint('Changes only apply to messages sent from now on.'),
      ],
    );
  }

  Widget _security(DampColors c) {
    final can = room.canChangeStateEvent(EventTypes.Encryption);
    return _Section(
      title: 'Encryption',
      children: [
        SwitchListTile(
          secondary: Icon(
            room.encrypted ? Icons.lock : Icons.lock_open,
            color: room.encrypted ? c.accent : c.muted,
          ),
          title: const Text('End-to-end encryption'),
          subtitle: Text(
            room.encrypted
                ? "Messages are encrypted. This can't be turned off."
                : 'Once turned on, encryption can not be turned off.',
          ),
          value: room.encrypted,
          onChanged: !room.encrypted && can ? (_) => _enableEncryption() : null,
        ),
      ],
    );
  }

  int _level(List<String> path, int fallback) {
    final key = 'pl:${path.join('/')}';
    if (_pending.containsKey(key)) return (_pending[key] as int?) ?? fallback;
    Object? node = _powerLevels;
    for (final p in path) {
      node = node is Map ? node[p] : null;
    }
    return node is int ? node : fallback;
  }

  Widget _emotes(DampColors c) {
    final packs = roomPacks(room);
    final count = packs.fold(0, (n, p) => n + p.content.images.length);
    return _Section(
      title: 'Emoji & stickers',
      children: [
        ListTile(
          leading: Icon(Icons.emoji_emotions_outlined, color: c.muted),
          title: Text(
            packs.isEmpty
                ? 'No custom emoji'
                : '$count custom emoji in '
                      '${packs.length} ${packs.length == 1 ? 'pack' : 'packs'}',
          ),
          subtitle: Text(
            isSpace
                ? 'Usable in every room of this space'
                : 'Usable by everyone in this room',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => ImagePacksPage(room: room))),
        ),
      ],
    );
  }

  /// The power levels `users` map, with changes not synced back yet.
  Map<String, int> get _users {
    final users = <String, int>{
      for (final e in (_powerLevels['users'] as Map? ?? {}).entries)
        if (e.key is String && e.value is int) e.key as String: e.value as int,
    };
    for (final key in _pending.keys) {
      if (!key.startsWith('pl:users/')) continue;
      final id = key.substring('pl:users/'.length);
      final v = _pending[key] as int?;
      if (v == null) {
        users.remove(id);
      } else {
        users[id] = v;
      }
    }
    return users;
  }

  Widget _roles(DampColors c) {
    final can = room.canChangePowerLevel;
    final own = room.ownPowerLevel.level;
    final stateDefault = _level(['state_default'], 50);
    final users = _users;
    // Room creators (version 12 and up) have an unchangeable top role and
    // aren't listed in the users map.
    final owners = [
      for (final id in room.creatorUserIds)
        if (room.getPowerLevelByUserId(id).level == PowerLevel.ownerPowerLevel)
          id,
    ];
    final usersDefault = _level(['users_default'], 0);
    bool isFormer(String id) => switch (_membershipOf(id)) {
      'ban' || 'leave' || 'none' => true,
      _ => false,
    };
    final privileged = [
      for (final id in owners) MapEntry(id, PowerLevel.ownerPowerLevel),
      ...users.entries.where(
        (e) => !owners.contains(e.key) && !isFormer(e.key),
      ),
    ]..sort((a, b) => b.value.compareTo(a.value));
    // Banned people and people who left keep their power levels entry
    // until someone removes it.
    final former = [
      ...users.entries.where(
        (e) => !owners.contains(e.key) && isFormer(e.key),
      ),
    ]..sort((a, b) => b.value.compareTo(a.value));

    final permissions = <(String, List<String>, int)>[
      ('Default role for new members', ['users_default'], 0),
      if (!isSpace) ('Send messages', ['events_default'], 0),
      ('Invite people', ['invite'], 0),
      ('Remove people', ['kick'], 50),
      ('Ban people', ['ban'], 50),
      if (!isSpace) ...[
        ('Delete messages from others', ['redact'], 50),
        ('Notify everyone (@room)', ['notifications', 'room'], 50),
      ],
      if (isSpace)
        (
          'Manage rooms in the space',
          ['events', EventTypes.SpaceChild],
          stateDefault,
        ),
      (
        isSpace ? 'Change space name' : 'Change room name',
        ['events', EventTypes.RoomName],
        stateDefault,
      ),
      ('Change topic', ['events', EventTypes.RoomTopic], stateDefault),
      ('Change avatar', ['events', EventTypes.RoomAvatar], stateDefault),
      (
        'Change who can join',
        ['events', EventTypes.RoomJoinRules],
        stateDefault,
      ),
      (
        'Change history visibility',
        ['events', EventTypes.HistoryVisibility],
        stateDefault,
      ),
      if (!isSpace)
        ('Turn on encryption', ['events', EventTypes.Encryption], stateDefault),
      ('Manage emoji & stickers', ['events', roomPackType], stateDefault),
      if (isSpace)
        ('Give members colors', ['events', memberColorsType], stateDefault),
      (
        'Change permissions',
        ['events', EventTypes.RoomPowerLevels],
        stateDefault,
      ),
      ('Change other settings', ['state_default'], 50),
    ];

    return _Section(
      title: 'Roles & permissions',
      children: [
        _Subheading('Members with a role'),
        if (privileged.isEmpty)
          _Hint('Nobody has a special role in this $_noun.')
        else
          for (final entry in privileged)
            Builder(
              builder: (context) {
                final user = room.unsafeGetUserFromMemoryOrFallback(entry.key);
                // You can change your own level, or anyone's below yours.
                final editable =
                    can &&
                    !owners.contains(entry.key) &&
                    (entry.key == client.userID || entry.value < own);
                return ListTile(
                  // Opens their profile: info plus whatever moderation
                  // (change role, remove, ban) your power level allows.
                  onTap: () => showUserSheet(
                    context,
                    room: room,
                    userId: entry.key,
                    onOpenRoom: widget.onOpenRoom,
                  ),
                  leading: MxcAvatar(
                    client: client,
                    mxc: user.avatarUrl,
                    name: user.calcDisplayname(),
                    size: 36,
                  ),
                  title: Text(user.calcDisplayname()),
                  subtitle: Text(entry.key),
                  trailing: _LevelPicker(
                    value: entry.value,
                    max: own,
                    enabled: editable,
                    // Back to the default level: drop the entry instead of
                    // storing it.
                    onChanged: (v) => _setPowerLevel([
                      'users',
                      entry.key,
                    ], v == usersDefault ? null : v),
                  ),
                );
              },
            ),
        if (former.isNotEmpty) ...[
          _Subheading('Former members with a role'),
          _Hint(
            "They're no longer in this $_noun but its permissions still "
            'name them. Clear their role to remove them from this list.',
          ),
          for (final entry in former)
            Builder(
              builder: (context) {
                final user = room.unsafeGetUserFromMemoryOrFallback(entry.key);
                final status = switch (_membershipOf(entry.key)) {
                  'ban' => 'Banned',
                  'leave' => 'Left',
                  _ => 'Never joined',
                };
                final clearable =
                    can && (entry.key == client.userID || entry.value < own);
                return ListTile(
                  onTap: () => showUserSheet(
                    context,
                    room: room,
                    userId: entry.key,
                    onOpenRoom: widget.onOpenRoom,
                  ),
                  leading: MxcAvatar(
                    client: client,
                    mxc: user.avatarUrl,
                    name: user.calcDisplayname(),
                    size: 36,
                  ),
                  title: Text(user.calcDisplayname()),
                  subtitle: Text(
                    '$status · ${roleName(entry.value)} · ${entry.key}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: clearable
                      ? TextButton(
                          onPressed: () =>
                              _setPowerLevel(['users', entry.key], null),
                          child: const Text('Clear role'),
                        )
                      : null,
                );
              },
            ),
        ],
        if (can)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.person_add_alt),
                label: const Text('Give someone a role'),
                onPressed: _addRole,
              ),
            ),
          ),
        _Subheading('Who can…'),
        for (final (label, path, fallback) in permissions)
          Builder(
            builder: (context) {
              final value = _level(path, fallback);
              return ListTile(
                title: Text(label),
                trailing: _LevelPicker(
                  value: value,
                  max: own,
                  enabled: can && value <= own,
                  onChanged: (v) => _setPowerLevel(path, v),
                ),
              );
            },
          ),
        if (!can)
          _Hint("You don't have permission to change roles or permissions."),
      ],
    );
  }

  Future<void> _addRole() async {
    final usersDefault = _level(['users_default'], 0);
    final picked = await Navigator.of(context).push<RoleAssignment>(
      MaterialPageRoute(
        builder: (_) => AssignRolePage(
          room: room,
          users: _users,
          usersDefault: usersDefault,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    // Back to the default level: drop the entry instead of storing it.
    await _setPowerLevel([
      'users',
      picked.userId,
    ], picked.level == usersDefault ? null : picked.level);
    if (!mounted) return;
    final name = room
        .unsafeGetUserFromMemoryOrFallback(picked.userId)
        .calcDisplayname();
    if (_users[picked.userId] ==
        (picked.level == usersDefault ? null : picked.level)) {
      _snack('$name is now ${roleName(picked.level)}');
    }
  }

  Widget _advanced(DampColors c) {
    return _Section(
      title: 'Advanced',
      children: [
        ListTile(
          title: Text(isSpace ? 'Space ID' : 'Room ID'),
          subtitle: SelectableText(room.id),
          trailing: IconButton(
            tooltip: 'Copy',
            icon: Icon(Icons.copy, color: c.muted, size: 20),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: room.id));
              _snack(isSpace ? 'Space ID copied' : 'Room ID copied');
            },
          ),
        ),
        ListTile(
          title: Text(isSpace ? 'Space version' : 'Room version'),
          subtitle: Text(room.roomVersion ?? 'Unknown'),
          trailing: canUpgradeRoom(room) && !room.isExtinct
              ? OutlinedButton.icon(
                  icon: const Icon(Icons.upgrade, size: 18),
                  label: const Text('Upgrade'),
                  onPressed: _upgrade,
                )
              : null,
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: c.danger,
              side: BorderSide(color: c.danger),
            ),
            icon: const Icon(Icons.logout),
            label: Text(
              room.isDirectChat
                  ? 'Leave chat'
                  : isSpace
                  ? 'Leave space'
                  : 'Leave room',
            ),
            onPressed: _leave,
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _NotificationLevelRow extends StatelessWidget {
  final Room room;
  final void Function(Object error) onError;

  const _NotificationLevelRow({required this.room, required this.onError});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Row(
      children: [
        Icon(pushRuleStateIcon(room.pushRuleState), color: c.muted, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Text('Notifications', style: TextStyle(color: c.text)),
        ),
        RoomNotificationMenu(room: room, onError: onError),
      ],
    );
  }
}

/// Role dropdown for a power level: User (0), Moderator (50), Admin (100),
/// or a custom number. Levels above the user's own can't be granted.
class _LevelPicker extends StatelessWidget {
  final int value;
  final int max;
  final bool enabled;
  final ValueChanged<int> onChanged;

  const _LevelPicker({
    required this.value,
    required this.max,
    required this.enabled,
    required this.onChanged,
  });

  static String label(int level) => switch (level) {
    0 => 'Everyone',
    50 => 'Moderators',
    100 => 'Admins',
    PowerLevel.ownerPowerLevel => 'Owners',
    _ => 'Level $level',
  };

  @override
  Widget build(BuildContext context) {
    final levels = {0, 50, 100, value}.toList()..sort();
    return DropdownButton<int>(
      mouseCursor: clickCursor,
      value: value,
      underline: const SizedBox.shrink(),
      onChanged: enabled
          ? (v) {
              if (v != null && v != value) onChanged(v);
            }
          : null,
      items: [
        for (final l in levels)
          DropdownMenuItem(value: l, enabled: l <= max, child: Text(label(l))),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;

  /// Shown next to the title, e.g. how many rooms a collapsed list holds.
  final int? count;

  /// Whether the header toggles the section open and closed. A collapsible
  /// section starts collapsed.
  final bool collapsible;

  const _Section({
    required this.title,
    required this.children,
    this.count,
    this.collapsible = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final titleStyle = TextStyle(
      color: c.text,
      fontSize: 16,
      fontWeight: FontWeight.w700,
    );
    final titleText = Text.rich(
      TextSpan(
        text: title,
        children: [
          if (count != null)
            TextSpan(
              text: '  $count',
              style: TextStyle(
                color: c.muted,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
      style: titleStyle,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 0),
      child: Material(
        color: c.sidebar,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: collapsible
            ? Theme(
                // No divider lines above and below the expanded tile.
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  title: titleText,
                  tilePadding: const EdgeInsets.fromLTRB(16, 2, 12, 2),
                  childrenPadding: const EdgeInsets.only(bottom: 6),
                  expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                  iconColor: c.text,
                  collapsedIconColor: c.muted,
                  children: children,
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                    child: titleText,
                  ),
                  ...children,
                  const SizedBox(height: 6),
                ],
              ),
      ),
    );
  }
}

class _Subheading extends StatelessWidget {
  final String text;

  const _Subheading(this.text);

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          color: c.muted,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  final String text;

  const _Hint(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Text(
        text,
        style: TextStyle(color: DampColors.of(context).muted, fontSize: 13),
      ),
    );
  }
}
