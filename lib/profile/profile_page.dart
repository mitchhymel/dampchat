import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../presence/presence.dart';
import '../settings/privacy_settings.dart';

import '../formatting/links.dart';
import '../settings/account_management.dart';
import '../settings/setting_anchor.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'own_profile.dart';
import 'time_zones.dart';

/// Opens [ProfilePage] full screen.
Future<void> openProfile(BuildContext context, Client client) =>
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => ProfilePage(client: client)));

/// The signed-in user's own profile: picture, display name, Matrix ID,
/// homeserver and device, plus the profile fields Matrix 1.16 added (time
/// zone, `m.tz`, and namespaced custom fields). Everything the homeserver
/// lets the user change (`m.profile_fields` capability) is editable here.
///
/// Opened by tapping your own avatar or name in the room list, and also
/// Settings › Profile.
class ProfilePage extends StatefulWidget {
  final Client client;

  const ProfilePage({required this.client, super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late final OwnProfile _profile = OwnProfile.of(widget.client);
  final _name = TextEditingController();
  late final Future<Uri> _accountUri = accountManagementUri(widget.client);

  /// The name the text field was last filled with from the server, so a
  /// sync doesn't overwrite what the user is typing.
  String? _nameFrom;

  bool _savingName = false;
  bool _avatarBusy = false;
  Uint8List? _avatarPreview;
  bool _tzBusy = false;

  Client get client => widget.client;

  @override
  void initState() {
    super.initState();
    _profile.addListener(_onProfile);
    _onProfile();
    _name.addListener(() => setState(() {}));
    _profile.refresh();
  }

  @override
  void dispose() {
    _profile.removeListener(_onProfile);
    _name.dispose();
    super.dispose();
  }

  void _onProfile() {
    final serverName = _profile.displayName ?? '';
    if (_nameFrom == null || _name.text == _nameFrom) {
      _name.text = serverName;
    }
    _nameFrom = serverName;
    if (mounted) setState(() {});
  }

  String _errorText(Object e) =>
      e is MatrixException ? e.errorMessage : e.toString();

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  bool get _nameChanged => _name.text.trim() != (_profile.displayName ?? '');

  Future<void> _saveName() async {
    if (!_nameChanged || _savingName) return;
    setState(() => _savingName = true);
    try {
      await _profile.setDisplayName(_name.text);
      _nameFrom = _profile.displayName ?? '';
      _snack('Display name updated');
    } catch (e) {
      _snack('Could not change your name: ${_errorText(e)}');
    } finally {
      if (mounted) setState(() => _savingName = false);
    }
  }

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
      _avatarPreview = bytes;
      _avatarBusy = true;
    });
    try {
      await _profile.setAvatar(bytes, file.name);
    } catch (e) {
      _snack('Could not change your picture: ${_errorText(e)}');
    } finally {
      if (mounted) {
        setState(() {
          _avatarBusy = false;
          _avatarPreview = null;
        });
      }
    }
  }

  Future<void> _removeAvatar() async {
    setState(() => _avatarBusy = true);
    try {
      await _profile.removeAvatar();
    } catch (e) {
      _snack('Could not remove your picture: ${_errorText(e)}');
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  Future<void> _pickTimeZone() async {
    final zone = await showDialog<String>(
      context: context,
      builder: (_) => _TimeZoneDialog(current: _profile.timeZone),
    );
    if (zone == null || zone == _profile.timeZone) return;
    setState(() => _tzBusy = true);
    try {
      await _profile.setField(OwnProfile.timeZoneKey, zone);
    } catch (e) {
      _snack('Could not set your time zone: ${_errorText(e)}');
    } finally {
      if (mounted) setState(() => _tzBusy = false);
    }
  }

  Future<void> _clearTimeZone() async {
    setState(() => _tzBusy = true);
    try {
      await _profile.deleteField(OwnProfile.timeZoneKey);
    } catch (e) {
      _snack('Could not remove your time zone: ${_errorText(e)}');
    } finally {
      if (mounted) setState(() => _tzBusy = false);
    }
  }

  Future<void> _editField({String? key, Object? value}) async {
    final result = await showDialog<(String, Object)>(
      context: context,
      builder: (_) => _FieldDialog(fieldKey: key, value: value),
    );
    if (result == null) return;
    try {
      await _profile.setField(result.$1, result.$2);
    } catch (e) {
      _snack('Could not save ${result.$1}: ${_errorText(e)}');
    }
  }

  Future<void> _deleteField(String key) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove $key?'),
        content: const Text('It is removed from your public profile.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _profile.deleteField(key);
    } catch (e) {
      _snack('Could not remove $key: ${_errorText(e)}');
    }
  }

  void _copy(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    _snack('$label copied');
  }

  Future<void> _manageAccount() async {
    final uri = await _accountUri;
    if (!mounted) return;
    await openLink(context, uri.toString());
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final p = _profile;
    final loading = p.fields == null && p.loadError == null;
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: const Text('Profile'),
        actions: [
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh),
            onPressed: p.refresh,
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  children: [
                    if (p.loadError != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: Text(
                          "Couldn't load your profile from the server: "
                          '${_errorText(p.loadError!)}',
                          style: TextStyle(color: c.danger),
                        ),
                      ),
                    SettingAnchor(
                      id: 'profile.picture',
                      child: Center(child: _avatarEditor(c)),
                    ),
                    const SizedBox(height: 20),
                    SettingAnchor(
                      id: 'profile.display-name',
                      child: _nameEditor(c),
                    ),
                    const SizedBox(height: 8),
                    SettingAnchor(
                      id: 'profile.status',
                      child: _StatusTile(client: client),
                    ),
                    _heading(c, 'Account'),
                    _infoTile(
                      c,
                      icon: Icons.alternate_email,
                      label: 'Matrix ID',
                      value: p.userId,
                    ),
                    _infoTile(
                      c,
                      icon: Icons.dns_outlined,
                      label: 'Homeserver',
                      value: client.homeserver?.host ?? p.userId.domain ?? '',
                    ),
                    if (client.deviceID != null)
                      _infoTile(
                        c,
                        icon: Icons.devices_outlined,
                        label: 'This device',
                        value: client.deviceID!,
                        detail: client.deviceName,
                      ),
                    if (p.extendedFields || p.timeZone != null) ...[
                      _heading(c, 'More about you'),
                      SettingAnchor(
                        id: 'profile.time-zone',
                        child: _timeZoneTile(c),
                      ),
                    ],
                    if (p.extendedFields || p.otherFields.isNotEmpty)
                      SettingAnchor(
                        id: 'profile.fields',
                        child: _otherFields(c),
                      ),
                    const SizedBox(height: 8),
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(
                        Icons.manage_accounts_outlined,
                        color: c.muted,
                      ),
                      title: Text(
                        'Manage account and devices',
                        style: TextStyle(color: c.text),
                      ),
                      subtitle: Text(
                        'Password, email and signed-in devices, on your '
                        'homeserver',
                        style: TextStyle(color: c.muted),
                      ),
                      trailing: Icon(
                        Icons.open_in_new,
                        size: 18,
                        color: c.muted,
                      ),
                      onTap: _manageAccount,
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _heading(DampColors c, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
    child: Text(
      text,
      style: TextStyle(
        color: c.accent,
        fontWeight: FontWeight.w600,
        fontSize: 13,
      ),
    ),
  );

  Widget _avatarEditor(DampColors c) {
    const size = 112.0;
    final p = _profile;
    final canChange = p.canChange('avatar_url');
    final name = p.displayName ?? p.userId.localpart ?? p.userId;
    final hasAvatar = p.avatarUrl != null;
    Widget picture = _avatarPreview != null
        ? ClipOval(
            child: Image.memory(
              _avatarPreview!,
              width: size,
              height: size,
              fit: BoxFit.cover,
            ),
          )
        : MxcAvatar(client: client, mxc: p.avatarUrl, name: name, size: size);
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
    if (!canChange) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          picture,
          const SizedBox(height: 8),
          Text(
            'Your homeserver manages your picture',
            style: TextStyle(color: c.muted, fontSize: 12),
          ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: 'Change profile picture',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: _avatarBusy ? null : _changeAvatar,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  picture,
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: CircleAvatar(
                      radius: 17,
                      backgroundColor: c.accent,
                      child: Icon(
                        Icons.photo_camera,
                        size: 18,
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

  Widget _nameEditor(DampColors c) {
    final canChange = _profile.canChange('displayname');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              controller: _name,
              enabled: canChange && !_savingName,
              maxLength: 256,
              onSubmitted: (_) => _saveName(),
              decoration: InputDecoration(
                labelText: 'Display name',
                hintText: _profile.userId.localpart,
                counterText: '',
                helperText: canChange
                    ? 'Shown to others in every room you are in'
                    : 'Your homeserver manages your display name',
              ),
            ),
          ),
          if (canChange) ...[
            const SizedBox(width: 12),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton(
                onPressed: _nameChanged && !_savingName ? _saveName : null,
                child: _savingName
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _infoTile(
    DampColors c, {
    required IconData icon,
    required String label,
    required String value,
    String? detail,
  }) {
    return ListTile(
      leading: Icon(icon, color: c.muted),
      title: Text(label, style: TextStyle(color: c.muted, fontSize: 12)),
      subtitle: SelectableText(
        detail == null || detail.isEmpty ? value : '$value  ($detail)',
        style: TextStyle(color: c.text, fontSize: 15),
      ),
      trailing: IconButton(
        tooltip: 'Copy $label',
        icon: Icon(Icons.copy, size: 18, color: c.muted),
        onPressed: () => _copy(label, value),
      ),
    );
  }

  Widget _timeZoneTile(DampColors c) {
    final p = _profile;
    final tz = p.timeZone;
    final canChange = p.canChange(OwnProfile.timeZoneKey);
    return ListTile(
      leading: Icon(Icons.schedule, color: c.muted),
      title: Text('Time zone', style: TextStyle(color: c.text)),
      subtitle: Text(
        tz?.replaceAll('_', ' ') ??
            (canChange
                ? 'Not shared. Lets others see your local time.'
                : 'Not shared'),
        style: TextStyle(color: c.muted),
      ),
      enabled: canChange && !_tzBusy,
      onTap: canChange ? _pickTimeZone : null,
      trailing: _tzBusy
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : !canChange
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (tz != null)
                  IconButton(
                    tooltip: 'Stop sharing time zone',
                    icon: Icon(Icons.close, size: 18, color: c.muted),
                    onPressed: _clearTimeZone,
                  ),
                Icon(Icons.chevron_right, color: c.muted),
              ],
            ),
    );
  }

  Widget _otherFields(DampColors c) {
    final p = _profile;
    final fields = p.otherFields.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final f in fields)
          ListTile(
            leading: Icon(Icons.label_outline, color: c.muted),
            title: Text(f.key, style: TextStyle(color: c.muted, fontSize: 12)),
            subtitle: Text(
              f.value is String ? f.value as String : jsonEncode(f.value),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.text),
            ),
            trailing: p.canChange(f.key)
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Edit',
                        icon: Icon(
                          Icons.edit_outlined,
                          size: 18,
                          color: c.muted,
                        ),
                        onPressed: () => _editField(key: f.key, value: f.value),
                      ),
                      IconButton(
                        tooltip: 'Remove',
                        icon: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: c.muted,
                        ),
                        onPressed: () => _deleteField(f.key),
                      ),
                    ],
                  )
                : null,
          ),
        if (p.extendedFields &&
            (p.capabilities?.mProfileFields?.enabled ?? true))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _editField(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add profile field'),
              ),
            ),
          ),
      ],
    );
  }
}

/// Searchable list of IANA time zones.
class _TimeZoneDialog extends StatefulWidget {
  final String? current;

  const _TimeZoneDialog({required this.current});

  @override
  State<_TimeZoneDialog> createState() => _TimeZoneDialogState();
}

class _TimeZoneDialogState extends State<_TimeZoneDialog> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final words = _query.text
        .toLowerCase()
        .split(RegExp(r'[\s/_]+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final zones = [
      for (final z in ianaTimeZones)
        if (words.every(z.toLowerCase().replaceAll('_', ' ').contains)) z,
    ];
    return AlertDialog(
      title: const Text('Time zone'),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: 420,
        height: 460,
        child: Column(
          children: [
            TextField(
              controller: _query,
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search cities, e.g. Chicago',
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (zones.isNotEmpty) Navigator.pop(context, zones.first);
              },
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: zones.length,
                itemBuilder: (context, i) {
                  final z = zones[i];
                  final slash = z.lastIndexOf('/');
                  return ListTile(
                    dense: true,
                    selected: z == widget.current,
                    title: Text(
                      z.substring(slash + 1).replaceAll('_', ' '),
                      style: TextStyle(color: c.text),
                    ),
                    subtitle: slash < 0
                        ? null
                        : Text(
                            z.substring(0, slash).replaceAll('_', ' '),
                            style: TextStyle(color: c.muted),
                          ),
                    onTap: () => Navigator.pop(context, z),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

/// Adds or edits a custom profile field. Values are text, or JSON when
/// they start with `{`, `[` or are a number/boolean.
class _FieldDialog extends StatefulWidget {
  final String? fieldKey;
  final Object? value;

  const _FieldDialog({this.fieldKey, this.value});

  @override
  State<_FieldDialog> createState() => _FieldDialogState();
}

class _FieldDialogState extends State<_FieldDialog> {
  late final _key = TextEditingController(text: widget.fieldKey);
  late final _value = TextEditingController(
    text: widget.value == null
        ? ''
        : widget.value is String
        ? widget.value as String
        : const JsonEncoder.withIndent('  ').convert(widget.value),
  );
  late final bool _json = widget.value != null && widget.value is! String;
  String? _error;

  @override
  void dispose() {
    _key.dispose();
    _value.dispose();
    super.dispose();
  }

  void _submit() {
    final key = _key.text.trim();
    if (widget.fieldKey == null && !isValidCustomProfileKey(key)) {
      setState(
        () => _error =
            'Use a namespaced lowercase name, like com.example.pronouns',
      );
      return;
    }
    Object value = _value.text;
    if (_json) {
      try {
        value = jsonDecode(_value.text) as Object;
      } catch (_) {
        setState(() => _error = 'Not valid JSON');
        return;
      }
    }
    Navigator.pop(context, (key, value));
  }

  @override
  Widget build(BuildContext context) {
    final adding = widget.fieldKey == null;
    return AlertDialog(
      title: Text(adding ? 'Add profile field' : widget.fieldKey!),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (adding) ...[
              TextField(
                controller: _key,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Field name',
                  hintText: 'com.example.pronouns',
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _value,
              autofocus: !adding,
              minLines: 1,
              maxLines: _json ? 8 : 3,
              decoration: InputDecoration(
                labelText: _json ? 'Value (JSON)' : 'Value',
                errorText: _error,
                errorMaxLines: 2,
              ),
            ),
            if (adding)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'Custom fields are public. Other apps may show them on '
                  'your profile.',
                  style: TextStyle(
                    color: DampColors.of(context).muted,
                    fontSize: 12,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}

/// The user's presence status message ("In a meeting"), shown on their
/// profile to people they share rooms with.
class _StatusTile extends StatelessWidget {
  final Client client;
  const _StatusTile({required this.client});

  Future<void> _edit(BuildContext context, String? current) async {
    final controller = TextEditingController(text: current ?? '');
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Status'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 120,
          onSubmitted: (v) => Navigator.pop(context, v),
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: 'What are you up to?',
          ),
        ),
        actions: [
          if ((current ?? '').isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('Clear'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null) return;
    try {
      final kept = await PresenceController.setStatusMessage(client, text);
      if (!kept && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Your homeserver accepted the status but did not keep it. '
              'It probably has presence turned off, so statuses cannot be '
              'shared there.',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not set your status. Your homeserver may have '
              'presence turned off. ($e)',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return PresenceBuilder(
      client: client,
      userId: client.userID!,
      fetch: true,
      builder: (context, p) {
        final status = p?.statusMsg;
        final shared = PrivacyPrefs.of(client).presence;
        return ListTile(
          leading: Icon(Icons.emoji_people_outlined, color: c.muted),
          title: Text('Status', style: TextStyle(color: c.text)),
          subtitle: Text(
            [
              if (status != null && status.isNotEmpty)
                status
              else
                'No status message',
              if (!shared) 'you appear offline (Settings › Privacy)',
            ].join(' · '),
            style: TextStyle(color: c.muted),
          ),
          trailing: Icon(Icons.edit_outlined, size: 18, color: c.muted),
          onTap: () => _edit(context, status),
        );
      },
    );
  }
}
