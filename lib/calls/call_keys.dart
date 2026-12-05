import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:matrix/matrix.dart';

import 'rtc_membership.dart';

/// End-to-end encryption of call media, compatible with Element Call.
///
/// Every device makes its own random 32-byte media key and sends it to each
/// other call device as an Olm-encrypted to-device message. LiveKit encrypts
/// our frames with our key (SFrame-style, AES-GCM) and decrypts each
/// participant's frames with theirs. When someone leaves we make a new key,
/// so they can't decrypt what comes after.
class CallKeys {
  final Client client;
  final Room room;
  final lk.BaseKeyProvider provider;

  /// Called when a member's key arrives, so the UI can stop showing
  /// "waiting for keys".
  final void Function() onChanged;

  /// The members currently in the call (other than us), kept up to date by
  /// the session.
  List<CallMember> Function() members;

  CallKeys._(
    this.client,
    this.room,
    this.provider,
    this.members,
    this.onChanged,
  );

  /// LiveKit's key derivation settings must match Element Call's
  /// (MatrixKeyProvider): HKDF from raw keys, 256 key slots, ratchet window
  /// 10, default salt.
  static Future<CallKeys> create({
    required Client client,
    required Room room,
    required List<CallMember> Function() members,
    required void Function() onChanged,
  }) async {
    final options = rtc.KeyProviderOptions(
      sharedKey: false,
      ratchetSalt: Uint8List.fromList('LKFrameEncryptionKey'.codeUnits),
      ratchetWindowSize: 10,
      uncryptedMagicBytes: Uint8List.fromList('LK-ROCKS'.codeUnits),
      failureTolerance: -1,
      keyRingSize: 256,
      discardFrameWhenCryptorNotReady: false,
      keyDerivationAlgorithm: rtc.KeyDerivationAlgorithm.kHKDF,
    );
    final native = await rtc.frameCryptorFactory.createDefaultKeyProvider(
      options,
    );
    final keys = CallKeys._(
      client,
      room,
      lk.BaseKeyProvider(native, options),
      members,
      onChanged,
    );
    keys._sub = client.onToDeviceEvent.stream.listen(keys._onToDevice);
    return keys;
  }

  StreamSubscription<ToDeviceEvent>? _sub;
  final _random = Random.secure();

  Uint8List? _key;
  int _index = -1;

  /// Members (by `user:device`) we've sent our current key to.
  final _sentTo = <String>{};

  /// Members (by `user:device`) whose key we have.
  final _haveKeyFrom = <String>{};

  /// Keys that arrived before we knew the sender's LiveKit identity.
  final _pending = <String, List<(Uint8List, int)>>{};

  Timer? _rotateTimer;

  String get _ownKey => '${client.userID}:${client.deviceID}';

  bool hasKeyFrom(CallMember member) => _haveKeyFrom.contains(member.key);

  /// Makes our first key and starts encrypting with it.
  Future<void> start() async {
    await _makeKey();
    await _useOwnKey();
  }

  Future<void> _makeKey() async {
    _key = Uint8List.fromList(List.generate(32, (_) => _random.nextInt(256)));
    _index = (_index + 1) % 256;
    _sentTo.clear();
  }

  Future<void> _useOwnKey() async {
    final key = _key;
    if (key == null) return;
    await provider.setRawKey(key, participantId: _ownKey, keyIndex: _index);
  }

  /// Sends our current key to members that don't have it yet, e.g. people
  /// who just joined.
  Future<void> shareWithNewMembers() async {
    final key = _key;
    if (key == null) return;
    final targets = members()
        .where((m) => m.key != _ownKey && !_sentTo.contains(m.key))
        .toList();
    if (targets.isEmpty) return;
    _sentTo.addAll(targets.map((m) => m.key));
    try {
      await _send(targets, key, _index);
    } catch (e, s) {
      Logs().w('[Call] Could not send media key', e, s);
      _sentTo.removeAll(targets.map((m) => m.key));
    }
  }

  /// Someone left: after a short pause (people often leave together) make a
  /// new key, send it to everyone still here, and switch to it once they've
  /// had a moment to receive it.
  void membersLeft(Iterable<String> memberKeys) {
    _sentTo.removeAll(memberKeys);
    _haveKeyFrom.removeAll(memberKeys);
    _rotateTimer?.cancel();
    _rotateTimer = Timer(const Duration(seconds: 2), () async {
      await _makeKey();
      await shareWithNewMembers();
      await Future<void>.delayed(const Duration(seconds: 2));
      await _useOwnKey();
    });
  }

  Future<void> _send(List<CallMember> targets, Uint8List key, int index) async {
    final byUser = <String, Set<String>>{};
    for (final m in targets) {
      (byUser[m.userId] ??= {}).add(m.deviceId);
    }
    var devices = _devicesFor(byUser);
    if (devices.length < targets.length) {
      // Someone's device list isn't cached yet: fetch it, then try again.
      await client.updateUserDeviceKeys(additionalUsers: byUser.keys.toSet());
      devices = _devicesFor(byUser);
    }
    if (devices.isEmpty) return;
    final mediaKey = {'index': index, 'key': base64.encode(key)};
    await client.sendToDeviceEncrypted(devices, callKeysType, {
      'room_id': room.id,
      'member_id': _ownKey,
      'media_key': mediaKey,
      'keys': mediaKey,
      'member': {'claimed_device_id': client.deviceID, 'id': _ownKey},
      'device_id': client.deviceID,
      'call_id': '',
      'sent_ts': DateTime.now().millisecondsSinceEpoch,
    });
  }

  List<DeviceKeys> _devicesFor(Map<String, Set<String>> byUser) => [
    for (final entry in byUser.entries)
      for (final deviceId in entry.value)
        ?client.userDeviceKeys[entry.key]?.deviceKeys[deviceId],
  ];

  void _onToDevice(ToDeviceEvent event) {
    if (event.type != callKeysType && event.type != rtcKeyType) return;
    // Keys sent in the clear could come from anyone: ignore them.
    if (event.encryptedContent == null) {
      Logs().w('[Call] Ignoring unencrypted media key from ${event.sender}');
      return;
    }
    final content = event.content;
    if (content['room_id'] != room.id) return;
    final mediaKey = content['media_key'] ?? content['keys'];
    if (mediaKey is! Map) return;
    final keyB64 = mediaKey['key'];
    final index = mediaKey['index'];
    if (keyB64 is! String || index is! int) return;
    final member = content['member'];
    final deviceId = member is Map
        ? member['claimed_device_id'] ?? content['device_id']
        : content['device_id'];
    if (deviceId is! String) return;
    final Uint8List key;
    try {
      key = base64.decode(base64.normalize(keyB64));
    } catch (_) {
      return;
    }
    final memberKey = '${event.sender}:$deviceId';
    (_pending[memberKey] ??= []).add((key, index));
    applyPendingKeys();
  }

  /// Hands received keys to LiveKit under every identity the sender may
  /// use on the SFU.
  void applyPendingKeys() {
    if (_pending.isEmpty) return;
    var changed = false;
    for (final member in members()) {
      final keys = _pending.remove(member.key);
      if (keys == null) continue;
      for (final (key, index) in keys) {
        for (final identity in member.backendIdentities) {
          provider.setRawKey(key, participantId: identity, keyIndex: index);
        }
      }
      _haveKeyFrom.add(member.key);
      changed = true;
    }
    if (changed) onChanged();
  }

  Future<void> dispose() async {
    _rotateTimer?.cancel();
    await _sub?.cancel();
  }
}
