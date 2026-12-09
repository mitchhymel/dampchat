import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/msc_extensions/msc_3814_dehydrated_devices/api.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dehydrated devices (MSC3814): a stand-in device kept on the homeserver,
/// encrypted with a key from secret storage, so people can still send this
/// account encrypted messages while it has no session signed in. A new
/// session picks up those keys when it unlocks with the recovery key.
///
/// The Matrix SDK sets the device up whenever secret storage is unlocked
/// (recovery key entered, or encryption set up), if enabled here.
abstract final class OfflineDevicePrefs {
  static const _key = 'encryption.offlineDevice';

  /// Name the stand-in device shows under in session lists.
  static const displayName = 'dampchat offline device';

  /// On by default.
  static Future<bool> enabled() async =>
      (await SharedPreferences.getInstance()).getBool(_key) ?? true;

  static Future<void> setEnabled(bool on) async =>
      (await SharedPreferences.getInstance()).setBool(_key, on);
}

/// Settings › Encryption: turn the offline device on or off, see whether
/// the server holds one, and set it up now with the recovery key.
class OfflineDeviceSection extends StatefulWidget {
  final Client client;

  /// Whether this session is verified and has the backup key: needed to
  /// sign the offline device.
  final bool connected;

  const OfflineDeviceSection({
    required this.client,
    required this.connected,
    super.key,
  });

  @override
  State<OfflineDeviceSection> createState() => _OfflineDeviceSectionState();
}

class _OfflineDeviceSectionState extends State<OfflineDeviceSection> {
  /// null = checking; '' = none on the server; else its device ID.
  String? _deviceId;

  /// The server doesn't support dehydrated devices.
  bool _unsupported = false;
  bool _busy = false;

  Client get client => widget.client;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final device = await client.getDehydratedDevice();
      if (mounted) setState(() => _deviceId = device.deviceId);
    } on MatrixException catch (e) {
      if (!mounted) return;
      setState(() {
        // 404 = none yet; anything else (400, unrecognized) = unsupported.
        if (e.response?.statusCode == 404 ||
            e.error == MatrixError.M_NOT_FOUND) {
          _deviceId = '';
        } else {
          _unsupported = true;
          _deviceId = '';
        }
      });
    } catch (_) {
      if (mounted) setState(() => _deviceId = '');
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _toggle(bool on) async {
    client.enableDehydratedDevices = on;
    await OfflineDevicePrefs.setEnabled(on);
    if (mounted) setState(() {});
    if (on && widget.connected && (_deviceId ?? '').isEmpty) await _setUp();
  }

  /// Unlocks secret storage with the recovery key and (re)creates the
  /// offline device, collecting any keys sent to the old one first.
  Future<void> _setUp() async {
    final controller = TextEditingController();
    final key = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Set up offline device'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Enter your recovery key or passphrase. It encrypts the '
              'offline device so only your sessions can open it.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              obscureText: true,
              onSubmitted: (v) => Navigator.pop(context, v.trim()),
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Recovery key or passphrase',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Set up'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (key == null || key.isEmpty) return;
    final encryption = client.encryption;
    if (encryption == null) return;
    setState(() => _busy = true);
    try {
      final ssss = encryption.ssss.open();
      await ssss.unlock(keyOrPassphrase: key);
      await client.dehydratedDeviceSetup(ssss);
      await _check();
      _snack(
        (_deviceId ?? '').isEmpty
            ? 'Your homeserver didn\'t accept an offline device.'
            : 'Offline device ready',
      );
    } on InvalidPassphraseException {
      _snack("That recovery key or passphrase didn't work.");
    } catch (e) {
      _snack('Could not set up the offline device: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final on = client.enableDehydratedDevices;
    final id = _deviceId;
    final String status;
    if (_unsupported) {
      status = 'Your homeserver doesn\'t support offline devices yet.';
    } else if (id == null) {
      status = 'Checking…';
    } else if (id.isEmpty) {
      status = on
          ? 'None on the server yet. It\'s made when you unlock with your '
                'recovery key.'
          : 'Off.';
    } else {
      status = 'Active ($id).';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: on,
          onChanged: _busy || _unsupported ? null : _toggle,
          title: const Text('Receive messages while signed out'),
          subtitle: Text(
            'Keeps an encrypted offline device on your homeserver, so '
            'messages sent while you have no session signed in can still '
            'be read when you sign in again. $status',
          ),
        ),
        if (_busy) const LinearProgressIndicator(),
        if (on &&
            !_unsupported &&
            widget.connected &&
            id != null &&
            id.isEmpty &&
            !_busy)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _setUp,
              child: Text(
                'Set it up now',
                style: TextStyle(color: theme.colorScheme.primary),
              ),
            ),
          ),
      ],
    );
  }
}
