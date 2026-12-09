import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher.dart';

import '../auth/uia.dart';
import '../settings/account_management.dart';
import 'key_verification_dialog.dart';

/// Whether [device] is the account's dehydrated ("offline") device, which
/// holds keys for messages sent while no session is signed in. It isn't a
/// real session and can't be renamed, verified or signed out from here.
bool isDehydratedDevice(Client client, {String? deviceId, String? name}) {
  if (deviceId == null) return false;
  final keys = client.userDeviceKeys[client.userID]?.deviceKeys[deviceId];
  if (keys?.toJson()['dehydrated'] == true) return true;
  return name != null && name == client.dehydratedDeviceDisplayName;
}

/// "Last active 3 hours ago"-style text for a session.
String lastSeenText(DateTime? when, {DateTime? now}) {
  if (when == null) return 'Last activity unknown';
  final d = (now ?? DateTime.now()).difference(when);
  if (d.inMinutes < 5) return 'Active now';
  if (d.inHours < 1) return 'Active ${d.inMinutes} min ago';
  if (d.inDays < 1) {
    return 'Active ${d.inHours} ${d.inHours == 1 ? 'hour' : 'hours'} ago';
  }
  if (d.inDays < 30) {
    return 'Active ${d.inDays} ${d.inDays == 1 ? 'day' : 'days'} ago';
  }
  return 'Active ${when.year}-${when.month.toString().padLeft(2, '0')}-'
      '${when.day.toString().padLeft(2, '0')}';
}

/// The account's sessions (from the server's device list), with their
/// verification state, when they were last active, and actions to verify,
/// rename or sign them out. "Sign out of all other sessions" at the end.
class SessionList extends StatefulWidget {
  final Client client;
  final VoidCallback onChanged;

  const SessionList({required this.client, required this.onChanged, super.key});

  @override
  State<SessionList> createState() => _SessionListState();
}

class _SessionListState extends State<SessionList> {
  List<Device>? _devices;
  String? _error;

  /// Set when the homeserver signs sessions in and out on its own account
  /// page (next-gen auth, MSC4191): sign-out opens that page.
  bool _oauth = false;

  Client get client => widget.client;

  @override
  void initState() {
    super.initState();
    _load();
    _checkOauth();
  }

  Future<void> _checkOauth() async {
    try {
      await client.getAuthMetadata();
      if (mounted) setState(() => _oauth = true);
    } catch (_) {}
  }

  Future<void> _load() async {
    try {
      final devices = await client.getDevices() ?? [];
      if (mounted) {
        setState(() {
          _devices = devices;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  DeviceKeys? _keys(String deviceId) =>
      client.userDeviceKeys[client.userID]?.deviceKeys[deviceId];

  Future<void> _verify(DeviceKeys device) async {
    try {
      final request = await device.startVerification();
      if (!mounted) return;
      await KeyVerificationDialog.show(context, request);
      widget.onChanged();
      if (mounted) setState(() {});
    } catch (e) {
      _snack(e.toString());
    }
  }

  Future<void> _rename(Device device) async {
    final controller = TextEditingController(
      text: device.displayName ?? '',
    );
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename session'),
        content: TextField(
          controller: controller,
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(context, v.trim()),
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Session name',
            helperText: 'Other people you chat with can see session names.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || name == device.displayName) return;
    try {
      await client.updateDevice(device.deviceId, displayName: name);
      await _load();
    } catch (e) {
      _snack('Could not rename: $e');
    }
  }

  /// Opens the account page at the sign-out screen for [deviceId] (or the
  /// session list), for homeservers that handle this themselves.
  Future<void> _openAccountPage([String? deviceId]) async {
    final base = await accountManagementUri(client);
    final uri = base.replace(
      queryParameters: {
        ...base.queryParameters,
        'action': deviceId == null
            ? 'org.matrix.sessions_list'
            : 'org.matrix.session_end',
        'device_id': ?deviceId,
      },
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _signOut(List<String> ids, {required String what}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Sign out $what?'),
        content: Text(
          ids.length == 1
              ? 'That session will be signed out and lose its encryption '
                    'keys. Sign in again to use it.'
              : '${ids.length} sessions will be signed out and lose their '
                    'encryption keys.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (_oauth) {
      await _openAccountPage(ids.length == 1 ? ids.single : null);
      return;
    }
    try {
      await runWithUia(
        context,
        client,
        (auth) => client.deleteDevices(ids, auth: auth),
        title: 'Confirm sign-out',
      );
      _snack(ids.length == 1 ? 'Signed out' : 'Signed out ${ids.length}');
    } on UiaCancelled {
      return;
    } on MatrixException catch (e) {
      _snack('Could not sign out: ${e.errorMessage}');
    } catch (e) {
      _snack('Could not sign out: $e');
    }
    await client.updateUserDeviceKeys();
    await _load();
    widget.onChanged();
  }

  Future<void> _showActions(Device device, DeviceKeys? keys) async {
    final current = device.deviceId == client.deviceID;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(device.displayName ?? device.deviceId),
              subtitle: Text(
                [
                  device.deviceId,
                  lastSeenText(_lastSeen(device)),
                  if (device.lastSeenIp != null) device.lastSeenIp!,
                ].join(' · '),
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename'),
              onTap: () {
                Navigator.pop(sheet);
                _rename(device);
              },
            ),
            if (!current && keys != null && !keys.verified)
              ListTile(
                leading: const Icon(Icons.verified_user_outlined),
                title: const Text('Verify'),
                onTap: () {
                  Navigator.pop(sheet);
                  _verify(keys);
                },
              ),
            if (!current)
              ListTile(
                leading: Icon(
                  Icons.logout,
                  color: Theme.of(context).colorScheme.error,
                ),
                title: Text(
                  'Sign out',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                onTap: () {
                  Navigator.pop(sheet);
                  _signOut([device.deviceId], what: 'this session');
                },
              ),
          ],
        ),
      ),
    );
  }

  DateTime? _lastSeen(Device d) => d.lastSeenTs == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(d.lastSeenTs!);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = _error;
    final all = _devices;
    if (all == null) {
      return error != null
          ? Text('Could not load your sessions: $error')
          : const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            );
    }
    final devices = all
        .where(
          (d) => !isDehydratedDevice(
            client,
            deviceId: d.deviceId,
            name: d.displayName,
          ),
        )
        .toList();
    final offline = all.length - devices.length;
    // This session first, then the most recently active.
    devices.sort((a, b) {
      if (a.deviceId == client.deviceID) return -1;
      if (b.deviceId == client.deviceID) return 1;
      return (b.lastSeenTs ?? 0).compareTo(a.lastSeenTs ?? 0);
    });
    final others = [
      for (final d in devices)
        if (d.deviceId != client.deviceID) d.deviceId,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final device in devices)
          Builder(
            builder: (context) {
              final keys = _keys(device.deviceId);
              final current = device.deviceId == client.deviceID;
              final verified = keys?.verified ?? false;
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  keys == null
                      ? Icons.devices_other
                      : verified
                      ? Icons.verified_user
                      : Icons.gpp_maybe,
                  color: keys == null
                      ? theme.colorScheme.outline
                      : verified
                      ? theme.colorScheme.primary
                      : theme.colorScheme.error,
                ),
                title: Text(device.displayName ?? device.deviceId),
                subtitle: Text(
                  [
                    if (current) 'This session' else device.deviceId,
                    if (!current) lastSeenText(_lastSeen(device)),
                    if (keys == null)
                      'no encryption'
                    else
                      verified ? 'verified' : 'not verified',
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.more_horiz),
                onTap: () => _showActions(device, keys),
              );
            },
          ),
        if (offline > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Text(
              'Your offline device (for messages sent while you\'re signed '
              'out everywhere) isn\'t listed.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
            icon: const Icon(Icons.logout),
            label: Text(
              others.length == 1
                  ? 'Sign out of the other session'
                  : 'Sign out of all ${others.length} other sessions',
            ),
            onPressed: () => _signOut(others, what: 'other sessions'),
          ),
        ],
        if (_oauth) ...[
          const SizedBox(height: 4),
          TextButton.icon(
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('Manage sessions on your account page'),
            onPressed: _openAccountPage,
          ),
        ],
      ],
    );
  }
}
