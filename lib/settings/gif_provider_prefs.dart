import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../media/gif_search.dart';

/// Which service the GIF picker searches, and the user's own GIPHY API key.
///
/// Both are kept on this device only: the choice in SharedPreferences, the
/// key in the platform's secure storage (Keychain, Android Keystore,
/// Windows DPAPI, libsecret, encrypted browser storage). The key is never
/// logged or sent anywhere but GIPHY.
class GifProviderPrefs {
  GifProviderPrefs._();

  static final instance = GifProviderPrefs._();

  static const _providerKey = 'gif.provider';
  static const _giphyKeyKey = 'gif.giphy_api_key';

  static const _storage = FlutterSecureStorage();

  final provider = ValueNotifier<GifProviderId>(GifProviderId.klipy);

  /// The GIPHY API key, or '' when none is set.
  final giphyKey = ValueNotifier<String>('');

  Future<void>? _loaded;

  /// Reads both settings once; later calls return the same future.
  Future<void> ensureLoaded() => _loaded ??= _load();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      provider.value = GifProviderId.fromName(prefs.getString(_providerKey));
    } catch (e) {
      Logs().w('Reading the GIF provider failed', e);
    }
    try {
      giphyKey.value = (await _storage.read(key: _giphyKeyKey)) ?? '';
    } catch (e) {
      // Only the error type: the message could hold storage details.
      Logs().w(
        'Reading the GIPHY key from secure storage failed: '
        '${e.runtimeType}',
      );
    }
  }

  Future<void> setProvider(GifProviderId id) async {
    provider.value = id;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_providerKey, id.name);
  }

  /// Saves [key] (trimmed); an empty key removes it.
  Future<void> setGiphyKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await _storage.delete(key: _giphyKeyKey);
    } else {
      await _storage.write(key: _giphyKeyKey, value: trimmed);
    }
    giphyKey.value = trimmed;
  }

  /// A client for the chosen service.
  GifProvider current() => switch (provider.value) {
    GifProviderId.klipy => KlipyClient(),
    GifProviderId.giphy => GiphyClient(apiKey: giphyKey.value),
  };
}
