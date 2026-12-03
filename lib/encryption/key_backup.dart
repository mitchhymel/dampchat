import 'dart:async';

import 'package:matrix/matrix.dart';

/// Pulls every room key from the server-side key backup so older encrypted
/// messages become readable. Runs once per login as soon as this device
/// holds the backup key, whether it got there through the recovery key or
/// by verifying with another session (which sends the key over).
class KeyBackupLoader {
  final Client client;
  StreamSubscription? _loginSub;
  StreamSubscription? _secretSub;
  bool _loading = false;
  bool _loaded = false;

  KeyBackupLoader(this.client);

  void start() {
    _loginSub = client.onLoginStateChanged.stream.listen((_) => _attach());
    _attach();
  }

  // Encryption only exists while logged in, so re-subscribe on each login.
  void _attach() {
    _secretSub?.cancel();
    _secretSub = null;
    _loaded = false;
    if (!client.isLogged()) return;
    _secretSub = client.encryption?.ssss.onSecretStored.stream.listen(
      (_) => loadIfReady(),
    );
    loadIfReady();
  }

  Future<void> loadIfReady() async {
    final encryption = client.encryption;
    if (encryption == null || _loading || _loaded) return;
    _loading = true;
    try {
      await client.accountDataLoading;
      if (!await encryption.keyManager.isCached()) return;
      Logs().i('[KeyBackupLoader] Loading all keys from the online backup');
      await encryption.keyManager.loadAllKeys();
      _loaded = true;
    } catch (e, s) {
      Logs().w('[KeyBackupLoader] Could not load keys from backup', e, s);
    } finally {
      _loading = false;
    }
  }

  void dispose() {
    _loginSub?.cancel();
    _secretSub?.cancel();
  }
}
