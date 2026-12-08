import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/dampchat_theme.dart';
import 'platform/post_embed.dart';

/// Signing in to Spotify inside the app, so Spotify's embedded players
/// play whole songs instead of 30 second previews (where the webview can
/// play Spotify's protected audio). The session is Spotify's own cookie
/// in the app's webviews, which every player shares; the app never sees
/// the password.
class SpotifyAccount {
  SpotifyAccount._();

  static const _prefKey = 'spotify.signedIn';

  /// Goes up when the user signs in or out, so players reload with the
  /// new session.
  static final session = ValueNotifier<int>(0);

  /// Whether the user signed in from this app (as far as it knows: Spotify
  /// can end the session on its own).
  static final signedIn = ValueNotifier<bool>(false);

  static bool _loaded = false;

  /// Reads [signedIn] from this device's settings.
  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final prefs = await SharedPreferences.getInstance();
    signedIn.value = prefs.getBool(_prefKey) ?? false;
  }

  static Future<void> _set(bool value) async {
    signedIn.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKey, value);
    session.value++;
  }

  /// Whether the in-app sign-in can work here: the apps with a webview
  /// (not web, where the player is in someone else's frame, or Linux).
  static bool get isAvailable =>
      !kIsWeb && defaultTargetPlatform != TargetPlatform.linux;

  /// Spotify's login pages, which a player's "Log in" button opens.
  static bool isLoginUrl(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return host == 'accounts.spotify.com' || host == 'challenge.spotify.com';
  }

  /// Opens Spotify's login page in the app. Players reload once it's done.
  static Future<void> signIn(BuildContext context) async {
    final done = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => const SpotifySignInPage()));
    if (done ?? false) await _set(true);
  }

  /// Clears the webviews' cookies (Spotify's session, and any other site's
  /// in an embed) and reloads the players.
  static Future<void> signOut() async {
    await clearWebViewCookies();
    await _set(false);
  }
}

/// Spotify's own login page in a webview, closed as soon as it sends the
/// user on to open.spotify.com (signed in).
class SpotifySignInPage extends StatefulWidget {
  const SpotifySignInPage({super.key});

  @override
  State<SpotifySignInPage> createState() => _SpotifySignInPageState();
}

class _SpotifySignInPageState extends State<SpotifySignInPage> {
  static final _login = Uri.https('accounts.spotify.com', '/login', {
    'continue': 'https://open.spotify.com/',
  });

  bool _loaded = false;
  bool _failed = false;
  bool _done = false;

  void _onUrl(String url) {
    final uri = Uri.tryParse(url);
    if (_done || uri == null || uri.host.toLowerCase() != 'open.spotify.com') {
      return;
    }
    _done = true;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: const Text('Sign in to Spotify'),
      ),
      body: _failed
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  "Spotify's sign-in page didn't load. Check your "
                  'connection and try again.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : Stack(
              children: [
                Positioned.fill(
                  child: WebEmbedView(
                    src: _login,
                    // Sign-in may pass through other pages (a code check,
                    // Google, Facebook): keep them all here.
                    prefix: 'https://',
                    measure: false,
                    onUrl: _onUrl,
                    onLoaded: () {
                      if (mounted && !_loaded) setState(() => _loaded = true);
                    },
                    onFailed: () {
                      if (mounted && !_loaded) setState(() => _failed = true);
                    },
                  ),
                ),
                if (!_loaded) const LinearProgressIndicator(),
              ],
            ),
    );
  }
}
