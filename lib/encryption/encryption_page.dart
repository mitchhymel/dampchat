import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';

import '../settings/setting_anchor.dart';
import 'key_verification_dialog.dart';

typedef CryptoIdentityState = ({
  bool keyBackupEnabled,
  bool crossSigningEnabled,
  bool initialized,
  bool connected,
});

/// Lets a new session get at older encrypted messages: verify it with
/// another session, or unlock the server-side key backup with the recovery
/// key or passphrase. Accounts with no backup yet can create one here.
class EncryptionPage extends StatefulWidget {
  final Client client;

  const EncryptionPage({required this.client, super.key});

  @override
  State<EncryptionPage> createState() => _EncryptionPageState();
}

class _EncryptionPageState extends State<EncryptionPage> {
  final _recoveryKey = TextEditingController();
  CryptoIdentityState? _state;
  bool _busy = false;
  String? _error;

  Client get client => widget.client;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _recoveryKey.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final state = await client.getCryptoIdentityState();
    if (mounted) setState(() => _state = state);
  }

  /// Runs [action] with a spinner, shows any error, then refreshes state.
  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e, s) {
      Logs().w('[EncryptionPage] action failed', e, s);
      _error = _friendlyError(e);
    }
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  String _friendlyError(Object e) {
    if (e is InvalidPassphraseException || e.toString().contains('Bad MAC')) {
      return "That recovery key or passphrase didn't work. Check it and try "
          'again.';
    }
    return e.toString();
  }

  Future<void> _verifyWithOtherSession() async {
    try {
      final request = await client.userDeviceKeys[client.userID!]!
          .startVerification();
      if (!mounted) return;
      await KeyVerificationDialog.show(context, request);
    } catch (e) {
      setState(() => _error = e.toString());
    }
    await _load();
  }

  Future<void> _restore() async {
    final key = _recoveryKey.text.trim();
    if (key.isEmpty) return;
    await _run(() => client.restoreCryptoIdentity(key));
    // KeyBackupLoader notices the unlocked backup key and downloads keys.
    if (_state?.connected ?? false) _recoveryKey.clear();
  }

  /// Repairs an identity that has only some pieces (say cross-signing but no
  /// key backup) using the existing recovery key, keeping that key valid.
  Future<void> _repair() async {
    final key = _recoveryKey.text.trim();
    if (key.isEmpty) return;
    final state = _state!;
    await _run(
      () => client.initCryptoIdentity(
        reuseExistingStorageRecoveryKeyOrPassphrase: key,
        setupOnlineKeyBackup: !state.keyBackupEnabled,
        setupMasterKey: !state.crossSigningEnabled,
        setupSelfSigningKey: !state.crossSigningEnabled,
        setupUserSigningKey: !state.crossSigningEnabled,
      ),
    );
    if (_state?.connected ?? false) _recoveryKey.clear();
  }

  Future<void> _setUpNew({required bool reset}) async {
    if (reset) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Reset encryption?'),
          content: const Text(
            'This creates a new recovery key and new cross-signing keys. '
            'Messages that only the old key backup could unlock stay '
            'unreadable, and your other sessions will need to be verified '
            'again. Only do this if you have lost your recovery key and no '
            'other session can verify this one.',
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
              child: const Text('Reset'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    String? recoveryKey;
    await _run(() async => recoveryKey = await client.initCryptoIdentity());
    final key = recoveryKey;
    if (key != null && mounted) await _showRecoveryKey(key);
  }

  Future<void> _showRecoveryKey(String key) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Save your recovery key'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'You need this key to read your message history on a new '
              'device when no other session is around to verify it. Store '
              'it somewhere safe, like a password manager.',
            ),
            const SizedBox(height: 16),
            SelectableText(
              key,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 16),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy),
            label: const Text('Copy'),
            onPressed: () => Clipboard.setData(ClipboardData(text: key)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text("I've saved it"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return Scaffold(
      appBar: AppBar(title: const Text('Encryption')),
      body: state == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_busy) const LinearProgressIndicator(),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                SettingAnchor(
                  id: 'encryption.backup',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _statusSection(context, state),
                  ),
                ),
                const SizedBox(height: 24),
                SettingAnchor(
                  id: 'encryption.sessions',
                  child: Text(
                    'Your sessions',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(height: 8),
                _DeviceList(client: client, onChanged: _load),
              ],
            ),
    );
  }

  List<Widget> _statusSection(BuildContext context, CryptoIdentityState state) {
    final theme = Theme.of(context);

    if (state.connected) {
      return [
        _StatusCard(
          icon: Icons.verified_user,
          color: theme.colorScheme.primary,
          title: 'This session is verified',
          text:
              'Your message keys are backed up and this session can read '
              'your encrypted history.',
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.download),
          label: const Text('Download all message keys again'),
          onPressed: _busy
              ? null
              : () => _run(() => client.encryption!.keyManager.loadAllKeys()),
        ),
      ];
    }

    if (!state.initialized &&
        !state.keyBackupEnabled &&
        !state.crossSigningEnabled) {
      return [
        _StatusCard(
          icon: Icons.shield_outlined,
          color: theme.colorScheme.tertiary,
          title: 'Set up secure backup',
          text:
              'Your account has no key backup yet. Setting one up gives you '
              'a recovery key so you can read your messages on any new '
              'device.',
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : () => _setUpNew(reset: false),
          child: const Text('Set up'),
        ),
      ];
    }

    // The identity exists (fully or partly) but this session isn't part of
    // it yet: the usual case right after signing in on a new device.
    return [
      _StatusCard(
        icon: Icons.lock_clock,
        color: theme.colorScheme.error,
        title: 'Verify this session',
        text:
            'Older encrypted messages need keys this new session does not '
            'have yet. Verify it from another session, or enter your '
            'recovery key.',
      ),
      const SizedBox(height: 16),
      if (state.crossSigningEnabled) ...[
        FilledButton.icon(
          icon: const Icon(Icons.devices),
          label: const Text('Verify with another session'),
          onPressed: _busy ? null : _verifyWithOtherSession,
        ),
        const SizedBox(height: 24),
      ],
      TextField(
        controller: _recoveryKey,
        obscureText: true,
        enabled: !_busy,
        onSubmitted: (_) => state.initialized ? _restore() : _repair(),
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          labelText: 'Recovery key or passphrase',
          helperText:
              'Element calls this your Security Key or Security Phrase.',
        ),
      ),
      const SizedBox(height: 8),
      FilledButton.tonal(
        onPressed: _busy
            ? null
            : state.initialized
            ? _restore
            : _repair,
        child: const Text('Unlock with recovery key'),
      ),
      const SizedBox(height: 24),
      TextButton(
        style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
        onPressed: _busy ? null : () => _setUpNew(reset: true),
        child: const Text('Lost your recovery key? Reset encryption'),
      ),
    ];
  }
}

class _StatusCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String text;

  const _StatusCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(text),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// This account's sessions with their verification state. Unverified ones
/// can be verified from here once this session is itself verified.
class _DeviceList extends StatelessWidget {
  final Client client;
  final VoidCallback onChanged;

  const _DeviceList({required this.client, required this.onChanged});

  Future<void> _verify(BuildContext context, DeviceKeys device) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final request = await device.startVerification();
      if (!context.mounted) return;
      await KeyVerificationDialog.show(context, request);
      onChanged();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: client.onSync.stream,
      builder: (context, _) {
        final devices =
            client.userDeviceKeys[client.userID]?.deviceKeys.values.toList() ??
            [];
        // This session first, then the rest by name.
        devices.sort((a, b) {
          if (a.deviceId == client.deviceID) return -1;
          if (b.deviceId == client.deviceID) return 1;
          return (a.deviceDisplayName ?? '').compareTo(
            b.deviceDisplayName ?? '',
          );
        });
        if (devices.isEmpty) return const Text('No sessions found.');
        return Column(
          children: [
            for (final device in devices)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  device.verified ? Icons.verified_user : Icons.gpp_maybe,
                  color: device.verified
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                title: Text(device.deviceDisplayName ?? device.deviceId ?? ''),
                subtitle: Text(
                  [
                    device.deviceId,
                    if (device.deviceId == client.deviceID) 'this session',
                    device.verified ? 'verified' : 'not verified',
                  ].join(' · '),
                ),
                trailing: device.deviceId != client.deviceID && !device.verified
                    ? TextButton(
                        onPressed: () => _verify(context, device),
                        child: const Text('Verify'),
                      )
                    : null,
              ),
          ],
        );
      },
    );
  }
}
