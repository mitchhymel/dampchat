import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
import 'package:mime/mime.dart';

/// The signed-in user's global profile, as the homeserver has it
/// (`GET /profile/{userId}`): display name, avatar, time zone (`m.tz`) and
/// any other fields. One per client, shared by the room list's user card
/// and the profile page, so a change shows everywhere at once.
class OwnProfile extends ChangeNotifier {
  final Client client;

  OwnProfile._(this.client);

  static final _instances = Expando<OwnProfile>('OwnProfile');

  static OwnProfile of(Client client) =>
      _instances[client] ??= OwnProfile._(client).._init();

  /// Every field the server returned, raw. Null until the first load.
  Map<String, Object?>? fields;

  /// What the server lets the user change (`m.profile_fields`, or the
  /// older `m.set_displayname` / `m.set_avatar_url`). Null until loaded.
  Capabilities? capabilities;

  /// Whether the server speaks Matrix 1.16+, which added `m.tz` and custom
  /// profile fields (`PUT /profile/{userId}/{keyName}` for any key).
  bool extendedFields = false;

  Object? loadError;
  StreamSubscription? _sync;

  String get userId => client.userID!;

  String? get displayName {
    final v = fields?['displayname'];
    return v is String && v.isNotEmpty ? v : null;
  }

  Uri? get avatarUrl {
    final v = fields?['avatar_url'];
    // Some servers keep "" after an avatar is removed.
    if (v is! String || !v.startsWith('mxc://')) return null;
    return Uri.tryParse(v);
  }

  String? get timeZone {
    final v = fields?[timeZoneKey];
    return v is String && v.isNotEmpty ? v : null;
  }

  /// Fields other than the three the app shows on their own.
  Map<String, Object?> get otherFields => {
    for (final e in (fields ?? const <String, Object?>{}).entries)
      if (!_known.contains(e.key)) e.key: e.value,
  };

  static const timeZoneKey = 'm.tz';
  static const _known = {'displayname', 'avatar_url', timeZoneKey};

  /// Whether the server lets the user change [key].
  bool canChange(String key) {
    final caps = capabilities;
    final fieldsCap = caps?.mProfileFields;
    if (fieldsCap != null) {
      if (!fieldsCap.enabled) return false;
      final allowed = fieldsCap.allowed;
      if (allowed != null) return allowed.contains(key);
      return !(fieldsCap.disallowed?.contains(key) ?? false);
    }
    switch (key) {
      case 'displayname':
        return caps?.mSetDisplayname?.enabled ?? true;
      case 'avatar_url':
        return caps?.mSetAvatarUrl?.enabled ?? true;
      default:
        return extendedFields;
    }
  }

  void _init() {
    // Another device (or the server) may change the profile; our own
    // membership events carry the new name and avatar.
    _sync = client.onSync.stream
        .where(
          (s) =>
              s.rooms?.join?.values.any(
                (r) =>
                    (r.timeline?.events ?? const []).any(
                      (e) =>
                          e.type == EventTypes.RoomMember &&
                          e.stateKey == client.userID,
                    ) ||
                    (r.state ?? const []).any(
                      (e) =>
                          e.type == EventTypes.RoomMember &&
                          e.stateKey == client.userID,
                    ),
              ) ??
              false,
        )
        .listen((_) => refresh());
    unawaited(refresh());
    unawaited(_loadServerSupport());
  }

  Future<void> refresh() async {
    try {
      fields = await client.request(
        RequestType.GET,
        '/client/v3/profile/${Uri.encodeComponent(userId)}',
      );
      loadError = null;
    } catch (e) {
      loadError = e;
      // Offline: fall back to what the SDK knows from room state.
      if (fields == null) {
        try {
          final p = await client.getProfileFromUserId(userId);
          fields = {
            if (p.displayName != null) 'displayname': p.displayName,
            if (p.avatarUrl != null) 'avatar_url': p.avatarUrl.toString(),
          };
        } catch (_) {}
      }
    }
    notifyListeners();
  }

  Future<void> _loadServerSupport() async {
    try {
      final versions = await client.getVersions();
      extendedFields =
          versions.versions.any((v) => _atLeast(v, 1, 16)) ||
          (versions.unstableFeatures?['uk.tcpip.msc4133.stable'] ?? false);
    } catch (_) {}
    try {
      capabilities = await client.getCapabilities();
    } catch (_) {}
    notifyListeners();
  }

  static bool _atLeast(String version, int major, int minor) {
    final m = RegExp(r'^[rv](\d+)\.(\d+)').firstMatch(version);
    if (m == null) return false;
    final a = int.parse(m[1]!), b = int.parse(m[2]!);
    return a > major || (a == major && b >= minor);
  }

  void _setLocal(String key, Object? value) {
    final next = Map<String, Object?>.of(fields ?? const {});
    if (value == null) {
      next.remove(key);
    } else {
      next[key] = value;
    }
    fields = next;
    notifyListeners();
  }

  /// Sets the global display name; the server copies it into the user's
  /// membership in every joined room. Empty clears it.
  Future<void> setDisplayName(String name) async {
    final value = name.trim();
    if (value.isEmpty) {
      await deleteField('displayname');
      return;
    }
    await client.setProfileField(userId, 'displayname', {'displayname': value});
    _setLocal('displayname', value);
  }

  /// Shrinks [bytes] to 512px, uploads it and makes it the avatar.
  Future<void> setAvatar(Uint8List bytes, String fileName) async {
    // Avatars show at 96px at most; 512px keeps them sharp on high-DPI
    // screens without uploading a multi-megabyte photo.
    final image = await MatrixImageFile.shrink(
      bytes: bytes,
      name: fileName,
      mimeType: lookupMimeType(fileName, headerBytes: bytes),
      maxDimension: 512,
      nativeImplementations: client.nativeImplementations,
    );
    final url = await client.uploadContent(
      image.bytes,
      filename: image.name,
      contentType: image.mimeType,
    );
    await client.setProfileField(userId, 'avatar_url', {
      'avatar_url': url.toString(),
    });
    _setLocal('avatar_url', url.toString());
  }

  Future<void> removeAvatar() => deleteField('avatar_url');

  /// Sets any profile field: `m.tz` or a namespaced custom one.
  Future<void> setField(String key, Object value) async {
    await client.setProfileField(userId, key, {key: value});
    _setLocal(key, value);
  }

  /// Removes a field. Servers before Matrix 1.16 have no DELETE for
  /// profile fields, so name and avatar fall back to an empty value there.
  Future<void> deleteField(String key) async {
    if (!extendedFields && (key == 'displayname' || key == 'avatar_url')) {
      await client.setProfileField(userId, key, {key: ''});
    } else {
      await client.deleteProfileField(userId, key);
    }
    _setLocal(key, null);
  }

  @override
  void dispose() {
    _sync?.cancel();
    super.dispose();
  }
}

/// Whether [key] is a valid custom profile field name (spec 1.16:
/// lowercase, namespaced like `com.example.pronouns`, at most 255 bytes).
bool isValidCustomProfileKey(String key) =>
    key.length <= 255 &&
    RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$').hasMatch(key) &&
    key != OwnProfile.timeZoneKey &&
    !key.startsWith('m.');
