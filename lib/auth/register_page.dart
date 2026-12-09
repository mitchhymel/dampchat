import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../widgets/fold.dart';
import 'oauth_login.dart';
import 'uia.dart';

/// Usernames the spec allows: lowercase letters, digits and `._=-/+`.
final _localpart = RegExp(r'^[a-z0-9._=\-/+]+$');

/// Why [username] can't be used, or null if it looks fine.
String? usernameProblem(String username) {
  if (username.isEmpty) return 'Choose a username';
  if (username.startsWith('@')) return 'Just the name, without the @';
  if (username.contains(':')) return 'Just the name, without the server';
  if (!_localpart.hasMatch(username)) {
    return 'Use lowercase letters, numbers and . _ = - / + only';
  }
  return null;
}

/// Sign-up: creates an account on a homeserver. Servers on next-gen auth
/// (matrix.org and others with an account page) sign people up in the
/// browser; older ones use the in-app form, with whatever extra steps
/// they ask for (terms, a registration token, a CAPTCHA or email in the
/// browser). On success the new account is signed in.
class RegisterPage extends StatefulWidget {
  final Client client;
  final String initialHomeserver;

  const RegisterPage({
    required this.client,
    this.initialHomeserver = 'matrix.org',
    super.key,
  });

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  late final _homeserver = TextEditingController(
    text: widget.initialHomeserver,
  );
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _loading = false;
  String? _error;
  String? _usernameError;

  /// Null until the homeserver is checked; then whether it signs up in the
  /// browser.
  bool? _browserSignUp;
  String? _checkedServer;

  Client get client => widget.client;

  @override
  void initState() {
    super.initState();
    _probe();
  }

  /// Checks the server quietly, so the right form shows before submitting.
  Future<void> _probe() async {
    try {
      await _checkHomeserver();
    } catch (_) {}
  }

  @override
  void dispose() {
    _homeserver.dispose();
    _username.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  /// Resolves the homeserver and works out how it signs people up.
  Future<bool> _checkHomeserver() async {
    final server = _homeserver.text.trim();
    if (_checkedServer == server && _browserSignUp != null) {
      return _browserSignUp!;
    }
    final uri = server.startsWith('http')
        ? Uri.parse(server)
        : Uri.https(server, '');
    final (_, _, _, authMetadata) = await client.checkHomeserver(uri);
    _checkedServer = server;
    final browser = authMetadata != null;
    if (mounted) setState(() => _browserSignUp = browser);
    return browser;
  }

  Future<void> _run(Future<void> Function() attempt) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await attempt();
    } on UiaCancelled {
      // Backed out of a step: stay on the form.
    } on OidcException catch (e) {
      if (mounted) setState(() => _error = e.errorDescription ?? e.error);
    } on PlatformException catch (e) {
      if (mounted && e.code != 'CANCELED') {
        setState(() => _error = e.message ?? e.code);
      }
    } on MatrixException catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _friendly(MatrixException e) {
    if (e.errcode == 'M_WEAK_PASSWORD') {
      return 'Choose a stronger password. ${e.errorMessage}';
    }
    return switch (e.error) {
      MatrixError.M_USER_IN_USE => 'That username is taken. Try another.',
      MatrixError.M_INVALID_USERNAME => "That username isn't allowed here.",
      MatrixError.M_FORBIDDEN
          when e.errorMessage.toLowerCase().contains('registration') =>
        "This homeserver isn't taking new sign-ups. Pick another server "
            '(see servers.joinmatrix.org).',
      _ => e.errorMessage,
    };
  }

  /// Back to the root route: the app shows the home screen once signed in.
  void _done() {
    if (!mounted || !client.isLogged()) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _continue() => _run(() async {
    final browser = await _checkHomeserver();
    if (browser) {
      await oauthLogin(client, prompt: 'create');
      _done();
      return;
    }
    final username = _username.text.trim().toLowerCase();
    final problem = usernameProblem(username);
    if (problem != null) {
      setState(() => _usernameError = problem);
      return;
    }
    if (_password.text.length < 8) {
      throw Exception('Use a password of at least 8 characters.');
    }
    if (_password.text != _confirm.text) {
      throw Exception("The passwords don't match.");
    }
    try {
      final available = await client.checkUsernameAvailability(username);
      if (available == false) {
        setState(() => _usernameError = 'That username is taken');
        return;
      }
    } on MatrixException catch (e) {
      if (e.error == MatrixError.M_USER_IN_USE) {
        setState(() => _usernameError = 'That username is taken');
        return;
      }
      if (e.error == MatrixError.M_INVALID_USERNAME) {
        setState(() => _usernameError = e.errorMessage);
        return;
      }
      // Servers may not support the check; registration will tell.
    }
    if (!mounted) return;
    await runWithUia(
      context,
      client,
      (auth) => client.register(
        username: username,
        password: _password.text,
        initialDeviceDisplayName: 'dampchat',
        auth: auth,
      ),
    );
    _done();
  });

  @override
  Widget build(BuildContext context) {
    final browser = _browserSignUp == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Create a Matrix account')),
      body: OnePane(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: AutofillGroup(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    'Your account lives on a homeserver. matrix.org is the '
                    'biggest; any server works, and you can chat with '
                    'people on every other one.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _homeserver,
                    enabled: !_loading,
                    keyboardType: TextInputType.url,
                    onChanged: (_) => setState(() => _browserSignUp = null),
                    onSubmitted: (_) => _probe(),
                    decoration: const InputDecoration(
                      labelText: 'Homeserver',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (browser) ...[
                    const SizedBox(height: 16),
                    Text(
                      '${_homeserver.text.trim()} signs people up on its own '
                      'page. Continue there, then you\'ll come straight '
                      'back signed in.',
                    ),
                  ] else ...[
                    const SizedBox(height: 16),
                    TextField(
                      controller: _username,
                      enabled: !_loading,
                      autofillHints: const [AutofillHints.newUsername],
                      onChanged: (_) {
                        if (_usernameError != null) {
                          setState(() => _usernameError = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Username',
                        border: const OutlineInputBorder(),
                        errorText: _usernameError,
                        helperText: _username.text.trim().isEmpty
                            ? null
                            : 'You\'ll be @${_username.text.trim().toLowerCase()}:'
                                  '${_homeserver.text.trim()}',
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _password,
                      enabled: !_loading,
                      obscureText: true,
                      autofillHints: const [AutofillHints.newPassword],
                      decoration: const InputDecoration(
                        labelText: 'Password',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _confirm,
                      enabled: !_loading,
                      obscureText: true,
                      onSubmitted: (_) => _continue(),
                      decoration: const InputDecoration(
                        labelText: 'Confirm password',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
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
                  FilledButton(
                    onPressed: _loading ? null : _continue,
                    child: Text(
                      _loading
                          ? 'Working…'
                          : browser
                          ? 'Continue in browser'
                          : 'Create account',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _loading
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('I already have an account'),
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
