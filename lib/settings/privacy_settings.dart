import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import 'setting_anchor.dart';

/// Account data holding what the user shares with others while chatting,
/// so the choice follows them to their other devices.
/// Content: `{"read_receipts": true, "typing": true}`.
const privacyPrefsType = 'com.dampchat.privacy';

class PrivacyPrefs {
  /// Send public read receipts (`m.read`), so others see what the user has
  /// read. When off only private ones (`m.read.private`) go out: the
  /// server and the user's own devices still know their read position.
  final bool readReceipts;

  /// Send typing notifications (`m.typing`).
  final bool typing;

  const PrivacyPrefs({this.readReceipts = true, this.typing = true});

  static PrivacyPrefs of(Client client) {
    final content = client.accountData[privacyPrefsType]?.content;
    if (content == null) return const PrivacyPrefs();
    return PrivacyPrefs(
      readReceipts: content.tryGet<bool>('read_receipts') ?? true,
      typing: content.tryGet<bool>('typing') ?? true,
    );
  }

  PrivacyPrefs copyWith({bool? readReceipts, bool? typing}) => PrivacyPrefs(
    readReceipts: readReceipts ?? this.readReceipts,
    typing: typing ?? this.typing,
  );

  Future<void> save(Client client) {
    // Takes effect straight away, before the server echoes it back.
    client.receiptsPublicByDefault = readReceipts;
    return client.setAccountData(client.userID!, privacyPrefsType, {
      'read_receipts': readReceipts,
      'typing': typing,
    });
  }
}

/// Settings › Privacy: whether others can see what the user has read and
/// when they are typing. Saved in account data, so it's the same on every
/// device.
class PrivacySettings extends StatefulWidget {
  final Client client;

  const PrivacySettings({required this.client, super.key});

  @override
  State<PrivacySettings> createState() => _PrivacySettingsState();
}

class _PrivacySettingsState extends State<PrivacySettings> {
  late final StreamSubscription<SyncUpdate> _sync;

  /// Shown until the server echoes the change back.
  PrivacyPrefs? _pending;

  Client get client => widget.client;
  PrivacyPrefs get _current => _pending ?? PrivacyPrefs.of(client);

  @override
  void initState() {
    super.initState();
    _sync = client.onSync.stream
        .where(
          (s) => s.accountData?.any((e) => e.type == privacyPrefsType) ?? false,
        )
        .listen((_) {
          if (mounted) setState(() => _pending = null);
        });
  }

  @override
  void dispose() {
    _sync.cancel();
    super.dispose();
  }

  Future<void> _save(PrivacyPrefs p) async {
    final before = _current;
    setState(() => _pending = p);
    try {
      await p.save(client);
    } catch (e) {
      client.receiptsPublicByDefault = before.readReceipts;
      if (!mounted) return;
      setState(() => _pending = null);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Couldn't save: $e")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final p = _current;
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(backgroundColor: c.sidebar, title: const Text('Privacy')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SettingAnchor(
            id: 'privacy.read-receipts',
            child: SwitchListTile(
              value: p.readReceipts,
              onChanged: (v) => _save(p.copyWith(readReceipts: v)),
              title: const Text('Send read receipts'),
              subtitle: const Text(
                'Show others which messages you have seen. When off, your '
                'avatar stays where it was in their timelines, and your other '
                'devices still know what you have read.',
              ),
            ),
          ),
          SettingAnchor(
            id: 'privacy.typing',
            child: SwitchListTile(
              value: p.typing,
              onChanged: (v) => _save(p.copyWith(typing: v)),
              title: const Text('Send typing indicators'),
              subtitle: const Text('Show others when you are typing a message'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              'You still see other people\'s read receipts and typing '
              'indicators either way.',
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
