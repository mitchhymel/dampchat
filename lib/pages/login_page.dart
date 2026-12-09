import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

import '../auth/oauth_login.dart';
import '../auth/register_page.dart';
import '../widgets/fold.dart';

/// Sign-in page. "Continue in browser" uses the homeserver's OAuth login
/// page, which is required for email sign-in on matrix.org. The password form
/// accepts a username, a full user ID (@name:server) or, on servers still on
/// the legacy login API, an email address.
class LoginPage extends StatefulWidget {
  final Client client;

  const LoginPage({required this.client, super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _homeserver = TextEditingController(text: 'matrix.org');
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _homeserver.dispose();
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Emails contain "@" but, unlike Matrix IDs, don't start with it.
  bool _looksLikeEmail(String input) =>
      input.contains('@') && !input.startsWith('@');

  AuthenticationIdentifier _buildIdentifier(String input) {
    if (_looksLikeEmail(input)) {
      return AuthenticationThirdPartyIdentifier(
        medium: 'email',
        address: input,
      );
    }
    return AuthenticationUserIdentifier(user: input);
  }

  /// Resolves .well-known delegation and returns the server's OAuth metadata,
  /// or null if it only offers the legacy login API.
  Future<GetAuthMetadataResponse?> _checkHomeserver() async {
    final server = _homeserver.text.trim();
    final uri = server.startsWith('http')
        ? Uri.parse(server)
        : Uri.https(server, '');
    final (_, _, _, authMetadata) = await widget.client.checkHomeserver(uri);
    return authMetadata;
  }

  /// Runs a sign-in attempt, showing its failure under the form. On success
  /// the login state stream swaps this page for the room list.
  Future<void> _run(Future<void> Function() attempt) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await attempt();
    } on OidcException catch (e) {
      if (mounted) {
        setState(() => _error = e.errorDescription ?? e.error);
      }
    } on PlatformException catch (e) {
      // flutter_web_auth_2 reports a closed browser window as CANCELED.
      if (mounted && e.code != 'CANCELED') {
        setState(() => _error = e.message ?? e.code);
      }
    } on MatrixException catch (e) {
      if (mounted) setState(() => _error = e.errorMessage);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _browserLogin() => _run(() async {
    final authMetadata = await _checkHomeserver();
    if (authMetadata == null) {
      throw Exception(
        "This homeserver doesn't support browser sign-in. "
        'Use your username and password below.',
      );
    }
    await oauthLogin(widget.client);
  });

  Future<void> _passwordLogin() => _run(() async {
    final identifier = _identifier.text.trim();
    final authMetadata = await _checkHomeserver();
    // Matrix Authentication Service (matrix.org and other servers on the
    // OAuth API) rejects email identifiers on the password API with
    // "Unsupported login identifier", so skip the doomed request.
    if (authMetadata != null && _looksLikeEmail(identifier)) {
      throw Exception(
        "This homeserver doesn't accept an email address here. "
        'Use "Continue in browser" to sign in with your email, '
        'or enter your username instead.',
      );
    }
    await widget.client.login(
      LoginType.mLoginPassword,
      identifier: _buildIdentifier(identifier),
      password: _password.text,
      initialDeviceDisplayName: 'dampchat',
    );
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sign in to dampchat')),
      body: OnePane(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: AutofillGroup(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    controller: _homeserver,
                    enabled: !_loading,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Homeserver',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _loading ? null : _browserLogin,
                    child: const Text('Continue in browser'),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Recommended. Works with email or username on matrix.org.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  const Row(
                    children: [
                      Expanded(child: Divider()),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('or sign in with a password'),
                      ),
                      Expanded(child: Divider()),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _identifier,
                    enabled: !_loading,
                    autofillHints: const [
                      AutofillHints.username,
                      AutofillHints.email,
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Username or email',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _password,
                    enabled: !_loading,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    onSubmitted: (_) => _passwordLogin(),
                    decoration: const InputDecoration(
                      labelText: 'Password',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: _loading ? null : _passwordLogin,
                    child: Text(_loading ? 'Signing in…' : 'Sign in'),
                  ),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: _loading
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => RegisterPage(
                                client: widget.client,
                                initialHomeserver: _homeserver.text.trim(),
                              ),
                            ),
                          ),
                    child: const Text('New to Matrix? Create an account'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
