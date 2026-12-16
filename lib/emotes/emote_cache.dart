import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../storage/disk_cache.dart';
import 'image_packs.dart';

/// How far [EmoteCache] has got downloading the user's custom emoji.
typedef EmotePrefetchProgress = ({int done, int total});

/// Custom emoji files (MSC2545 image pack images, mxc:// reactions) kept on
/// disk, so they show straight away after a restart and while offline.
///
/// Every emoji the user can use (their own pack, and the packs of every
/// room and space they're in) is downloaded ahead of time while
/// [prefetchEnabled] is on (Settings › Media › Custom emoji). Others are
/// saved the first time they're shown. Downloads that fail are retried a
/// couple of times, then again the next time the emoji is drawn.
class EmoteCache {
  EmoteCache._();

  /// Most the folder may hold before the least recently shown files go.
  static const maxBytes = 512 * 1024 * 1024;

  /// Single files bigger than this aren't kept (they still show).
  static const maxFileBytes = 16 * 1024 * 1024;

  /// The files on disk. Listen to it for size changes.
  static final disk = DiskCache(
    'emote_cache',
    maxBytes: maxBytes,
    maxFileBytes: maxFileBytes,
  );

  /// Whether this platform keeps emoji on disk (not on web, where the
  /// browser caches them).
  static bool get supported => DiskCache.supported;

  static const _prefKey = 'emote_cache.prefetch';

  /// Settings › Media › "Download all custom emoji" (per device, on by
  /// default).
  static final prefetchEnabled = ValueNotifier<bool>(true);

  /// Set while emoji are being downloaded ahead of time, else null.
  static final progress = ValueNotifier<EmotePrefetchProgress?>(null);

  /// Delays between download attempts. Settable for tests.
  @visibleForTesting
  static List<Duration> retryDelays = const [
    Duration(seconds: 1),
    Duration(seconds: 4),
  ];

  /// Downloads in flight, so the prefetcher and a widget asking for the
  /// same emoji share one request.
  static final _inFlight = <String, Future<Uint8List>>{};

  /// The file for [mxc]: from disk when saved, else from the homeserver
  /// (then saved). Throws when every attempt failed.
  static Future<Uint8List> fetch(Client client, Uri mxc) {
    final key = mxc.toString();
    // The callback must not return the removed future: whenComplete would
    // then wait for it, which is itself, and never finish.
    return _inFlight[key] ??= _fetch(client, mxc).whenComplete(() {
      _inFlight.remove(key);
    });
  }

  static Future<Uint8List> _fetch(Client client, Uri mxc) async {
    final key = mxc.toString();
    final media = mxc.pathSegments.firstOrNull;
    if (!mxc.isScheme('mxc') || media == null || mxc.host.isEmpty) {
      throw ArgumentError('Not an mxc:// URI: $mxc');
    }
    if (disk.has(key)) {
      final saved = await disk.read(key);
      if (saved != null && saved.isNotEmpty) return saved;
    }
    final bytes = await download(() async {
      final res = await client.getContent(mxc.host, media);
      return res.data;
    });
    unawaited(disk.write(key, bytes));
    return bytes;
  }

  /// Runs [get] until it succeeds, waiting [retryDelays] between tries.
  /// Gives up at once on errors a retry can't fix (missing or forbidden
  /// media).
  @visibleForTesting
  static Future<Uint8List> download(Future<Uint8List> Function() get) async {
    for (var attempt = 0; ; attempt++) {
      try {
        final bytes = await get();
        if (bytes.isEmpty) throw StateError('Empty file');
        return bytes;
      } catch (e) {
        if (attempt >= retryDelays.length || !_retryable(e)) rethrow;
        await Future<void>.delayed(retryDelays[attempt]);
      }
    }
  }

  static bool _retryable(Object e) {
    if (e is ArgumentError) return false;
    if (e is MatrixException) {
      final status = e.response?.statusCode;
      // Rate limited or a server hiccup: worth another go. Not found,
      // forbidden, too large: not.
      if (status != null && status >= 400 && status < 500) {
        return status == 429 || status == 408;
      }
    }
    return true;
  }

  static Client? _client;
  static StreamSubscription<SyncUpdate>? _syncSub;
  static StreamSubscription<LoginState>? _loginSub;
  static Timer? _debounce;
  static bool _running = false;
  static bool _again = false;

  /// Emoji that didn't fit (too big) this session, so they aren't
  /// downloaded again on every run.
  static final _skipped = <String>{};

  /// Reads the setting, lists the folder and starts downloading the
  /// user's emoji once signed in. Call once at startup.
  static Future<void> start(Client client) async {
    if (!supported) return;
    _client = client;
    try {
      final prefs = await SharedPreferences.getInstance();
      prefetchEnabled.value = prefs.getBool(_prefKey) ?? true;
    } catch (e, s) {
      Logs().w('Could not read the custom emoji download setting', e, s);
    }
    await disk.load();
    _syncSub ??= client.onSync.stream.listen((update) {
      if (_touchesPacks(update)) schedulePrefetch();
    });
    _loginSub ??= client.onLoginStateChanged.stream.listen((state) {
      if (state == LoginState.loggedIn) {
        schedulePrefetch(after: const Duration(seconds: 10));
      }
    });
    if (client.isLogged()) {
      schedulePrefetch(after: const Duration(seconds: 10));
    }
  }

  static Future<void> setPrefetchEnabled(bool on) async {
    prefetchEnabled.value = on;
    if (on) schedulePrefetch(after: Duration.zero);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, on);
    } catch (e, s) {
      Logs().w('Could not save the custom emoji download setting', e, s);
    }
  }

  /// Deletes every saved emoji file. With [redownload], the user's
  /// emoji are fetched again straight after (when downloading is on).
  static Future<void> clear({bool redownload = false}) async {
    _skipped.clear();
    await disk.clear();
    if (redownload) schedulePrefetch(after: Duration.zero);
  }

  /// Whether [update] adds or changes an image pack, or the user's own
  /// pack or global pack list.
  static bool _touchesPacks(SyncUpdate update) {
    const accountTypes = {userPackType, packRoomsType, packRoomsTypeUnstable};
    if (update.accountData?.any((e) => accountTypes.contains(e.type)) ??
        false) {
      return true;
    }
    final join = update.rooms?.join;
    if (join == null) return false;
    bool isPack(BasicEvent e) =>
        e.type == roomPackType || e.type == roomPackTypeUnstable;
    for (final room in join.values) {
      if (room.state?.any(isPack) ?? false) return true;
      if (room.timeline?.events?.any(isPack) ?? false) return true;
    }
    return false;
  }

  /// Downloads the user's emoji [after] a pause, so a burst of syncs
  /// starts one run.
  static void schedulePrefetch({Duration after = const Duration(seconds: 5)}) {
    _debounce?.cancel();
    _debounce = Timer(after, () => unawaited(_prefetch()));
  }

  static Future<void> _prefetch() async {
    final client = _client;
    if (client == null || !prefetchEnabled.value || !client.isLogged()) {
      return;
    }
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        await _prefetchOnce(client);
      } while (_again && prefetchEnabled.value && client.isLogged());
    } finally {
      _running = false;
      progress.value = null;
    }
  }

  static Future<void> _prefetchOnce(Client client) async {
    final wanted = knownEmoteUrls(client)
        .where((u) => !disk.has(u.toString()) && !_skipped.contains('$u'))
        .toList();
    if (wanted.isEmpty) return;
    Logs().i('Downloading ${wanted.length} custom emoji');
    var done = 0;
    progress.value = (done: 0, total: wanted.length);
    var next = 0;
    Future<void> worker() async {
      while (next < wanted.length) {
        if (!prefetchEnabled.value || !client.isLogged()) return;
        // Leave room so saving these never pushes out emoji already kept.
        if (disk.bytes > maxBytes * 7 ~/ 10) return;
        final mxc = wanted[next++];
        try {
          final bytes = await fetch(client, mxc);
          if (bytes.length > maxFileBytes) _skipped.add('$mxc');
        } catch (e) {
          Logs().v('Could not download custom emoji: $e');
        }
        progress.value = (done: ++done, total: wanted.length);
      }
    }

    // A few at a time, so the homeserver isn't flooded.
    await Future.wait([worker(), worker(), worker()]);
  }
}

/// The mxc:// URIs of every custom emoji the user can use anywhere: their
/// own pack, and every pack in the state of rooms and spaces they've
/// joined (which covers packs turned on everywhere), with pack avatars.
Set<Uri> knownEmoteUrls(Client client) {
  final out = <Uri>{};
  void addPack(ImagePackContent content) {
    for (final image in content.images.values) {
      if (image.url.isScheme('mxc')) out.add(image.url);
    }
    final avatar = content.pack.avatarUrl;
    if (avatar != null && avatar.isScheme('mxc')) out.add(avatar);
  }

  final user = client.accountData[userPackType];
  if (user != null && user.content.isNotEmpty) {
    try {
      addPack(ImagePackContent.fromJson(user.content));
    } catch (_) {}
  }
  for (final room in client.rooms) {
    if (room.membership != Membership.join) continue;
    try {
      for (final pack in roomPacks(room)) {
        addPack(pack.content);
      }
    } catch (_) {
      // A malformed pack shouldn't stop the others.
    }
  }
  return out;
}
