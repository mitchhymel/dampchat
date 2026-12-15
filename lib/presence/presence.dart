import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../settings/privacy_settings.dart';
import '../theme/dampchat_theme.dart';

/// How a user's presence reads in the app.
enum PresenceLook { online, away, offline, unknown }

PresenceLook presenceLook(CachedPresence? p) {
  if (p == null) return PresenceLook.unknown;
  final neverSeen =
      p.presence == PresenceType.offline &&
      p.lastActiveTimestamp == null &&
      p.statusMsg == null;
  if (neverSeen) return PresenceLook.unknown;
  return switch (p.presence) {
    PresenceType.online => PresenceLook.online,
    PresenceType.unavailable => PresenceLook.away,
    PresenceType.offline => PresenceLook.offline,
  };
}

/// "Online", "Away", "Last seen 5 minutes ago"; null when nothing's known.
String? presenceText(CachedPresence? p, {DateTime? now}) {
  final look = presenceLook(p);
  if (look == PresenceLook.unknown) return null;
  if (look == PresenceLook.online) return 'Online';
  if (look == PresenceLook.away) return 'Away';
  final when = p!.lastActiveTimestamp;
  if (when == null) return 'Offline';
  final d = (now ?? DateTime.now()).difference(when);
  if (d.inMinutes < 1) return 'Last seen just now';
  if (d.inHours < 1) {
    return 'Last seen ${d.inMinutes} ${d.inMinutes == 1 ? 'minute' : 'minutes'} ago';
  }
  if (d.inDays < 1) {
    return 'Last seen ${d.inHours} ${d.inHours == 1 ? 'hour' : 'hours'} ago';
  }
  return 'Last seen ${d.inDays} ${d.inDays == 1 ? 'day' : 'days'} ago';
}

/// Keeps this device's presence in step with the app: online while it's
/// in front, away in the background, and offline (invisible) when the user
/// turned off "Share when I'm online" in Settings › Privacy. Presence goes
/// out with each sync request, plus once straight away on a change.
class PresenceController with WidgetsBindingObserver {
  final Client client;
  StreamSubscription? _login;
  StreamSubscription? _account;
  bool _foreground = true;
  PresenceType? _last;

  PresenceController(this.client);

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _login = client.onLoginStateChanged.stream.listen((_) => _apply());
    _account = client.onSync.stream
        .where(
          (s) => s.accountData?.any((e) => e.type == privacyPrefsType) ?? false,
        )
        .listen((_) => _apply());
    _apply();
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _login?.cancel();
    _account?.cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _apply();
  }

  PresenceType get _wanted {
    if (!PrivacyPrefs.of(client).presence) return PresenceType.offline;
    return _foreground ? PresenceType.online : PresenceType.unavailable;
  }

  /// Applies the wanted presence now; also called after the setting changes.
  Future<void> _apply() async {
    if (!client.isLogged()) {
      _last = null;
      return;
    }
    final wanted = _wanted;
    client.syncPresence = wanted;
    if (_last == wanted) return;
    _last = wanted;
    try {
      await client.setPresence(
        client.userID!,
        wanted,
        // A presence update without a status message clears it on Synapse,
        // so send the one the server has now. The cache can be empty (fresh
        // start) or older than a status set a moment ago, so ask the server.
        statusMsg: await _currentStatus(client),
      );
    } catch (e) {
      // Servers with presence turned off answer 403/404: nothing to do.
      Logs().d('Could not set presence', e);
    }
  }

  static Future<String?> _currentStatus(Client client) async {
    final me = client.userID!;
    try {
      return (await client.getPresence(me)).statusMsg;
    } catch (_) {
      // ignore: deprecated_member_use
      return client.presences[me]?.statusMsg;
    }
  }

  /// Sets (or clears, with an empty string) the user's status message.
  ///
  /// Reads the presence back afterwards so every [PresenceBuilder] shows the
  /// new status straight away, without waiting for the server to echo it in
  /// a sync. Returns false when the server answered OK but didn't keep the
  /// status, which is what Synapse does with presence turned off.
  static Future<bool> setStatusMessage(Client client, String message) async {
    final me = client.userID!;
    final text = message.trim();
    final wanted = client.syncPresence ?? PresenceType.online;
    // An empty string (not a missing field) clears it on every server.
    try {
      await client.setPresence(me, wanted, statusMsg: text);
    } on MatrixException catch (e) {
      // Synapse allows one presence change per 10 s, and the app's own
      // online/away updates count, so wait it out once and try again.
      if (e.error != MatrixError.M_LIMIT_EXCEEDED) rethrow;
      final wait = (e.retryAfterMs ?? 10000).clamp(500, 15000);
      await Future.delayed(Duration(milliseconds: wait + 200));
      await client.setPresence(me, wanted, statusMsg: text);
    }
    final fresh = await refreshPresence(client, me);
    if (fresh == null) return true;
    return (fresh.statusMsg ?? '').trim() == text;
  }
}

/// Fetches [userId]'s presence from the server, stores it in the client's
/// cache and tells every [PresenceBuilder]. Null when the request failed.
Future<CachedPresence?> refreshPresence(Client client, String userId) async {
  try {
    final p = CachedPresence.fromPresenceResponse(
      await client.getPresence(userId),
      userId,
    );
    // ignore: deprecated_member_use
    client.presences[userId] = p;
    await client.database.storePresence(userId, p);
    client.onPresenceChanged.add(p);
    return p;
  } catch (e) {
    Logs().d('Could not fetch presence of $userId', e);
    return null;
  }
}

/// The latest presence of [userId], rebuilt as it changes. [fetch] asks
/// the server when nothing is cached (one request; use for single users,
/// not long lists).
class PresenceBuilder extends StatefulWidget {
  final Client client;
  final String userId;
  final bool fetch;
  final Widget Function(BuildContext context, CachedPresence? presence) builder;

  const PresenceBuilder({
    required this.client,
    required this.userId,
    required this.builder,
    this.fetch = false,
    super.key,
  });

  @override
  State<PresenceBuilder> createState() => _PresenceBuilderState();
}

class _PresenceBuilderState extends State<PresenceBuilder> {
  CachedPresence? _presence;
  StreamSubscription<CachedPresence>? _sub;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(PresenceBuilder old) {
    super.didUpdateWidget(old);
    if (old.userId != widget.userId || old.client != widget.client) {
      _sub?.cancel();
      _presence = null;
      _listen();
    }
  }

  void _listen() {
    final userId = widget.userId;
    _sub = widget.client.onPresenceChanged.stream
        .where((p) => p.userid == userId)
        .listen((p) {
          if (mounted) setState(() => _presence = p);
        });
    widget.client
        .fetchCurrentPresence(userId, fetchOnlyFromCached: !widget.fetch)
        .then((p) {
          if (mounted && widget.userId == userId) {
            setState(() => _presence ??= p);
          }
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _presence);
}

/// A round online/away dot, drawn over the bottom-right of an avatar.
class PresenceDot extends StatelessWidget {
  final PresenceLook look;
  final double size;

  const PresenceDot({required this.look, this.size = 11, super.key});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final color = switch (look) {
      PresenceLook.online => c.success,
      PresenceLook.away => const Color(0xFFF0B232),
      _ => c.muted,
    };
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: look == PresenceLook.offline ? c.sidebar : color,
        shape: BoxShape.circle,
        border: Border.all(
          color: look == PresenceLook.offline ? c.muted : c.sidebar,
          width: size * 0.2,
        ),
      ),
    );
  }
}

/// [child] (an avatar of [size]) with the user's presence dot in its
/// corner. Shows no dot when the server shares no presence for them, or
/// when they're offline and [showOffline] is false.
class AvatarWithPresence extends StatelessWidget {
  final Client client;
  final String userId;
  final double size;
  final Widget child;
  final bool showOffline;

  const AvatarWithPresence({
    required this.client,
    required this.userId,
    required this.size,
    required this.child,
    this.showOffline = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return PresenceBuilder(
      client: client,
      userId: userId,
      builder: (context, p) {
        final look = presenceLook(p);
        final show =
            look == PresenceLook.online ||
            look == PresenceLook.away ||
            (showOffline && look == PresenceLook.offline);
        if (!show) return child;
        final dot = (size * 0.34).clamp(9.0, 16.0);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            child,
            Positioned(
              right: -1,
              bottom: -1,
              child: Tooltip(
                message: presenceText(p) ?? '',
                child: PresenceDot(look: look, size: dot),
              ),
            ),
          ],
        );
      },
    );
  }
}
