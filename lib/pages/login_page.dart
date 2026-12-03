import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Password login against any homeserver. The identifier field accepts a
/// Matrix username, a full user ID (@name:server) or an email address.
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
  AuthenticationIdentifier _buildIdentifier(String input) {
    final looksLikeEmail = input.contains('@') && !input.startsWith('@');
    if (looksLikeEmail) {
      return AuthenticationThirdPartyIdentifier(
        medium: 'email',
        address: input,
      );
    }
    return AuthenticationUserIdentifier(user: input);
  }

  Future<void> _login() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final server = _homeserver.text.trim();
      final uri = server.startsWith('http')
          ? Uri.parse(server)
          : Uri.https(server, '');
      // Resolves .well-known delegation and checks password login is offered.
      await widget.client.checkHomeserver(uri);
      await widget.client.login(
        LoginType.mLoginPassword,
        identifier: _buildIdentifier(_identifier.text.trim()),
        password: _password.text,
        initialDeviceDisplayName: 'dampchat',
      );
      // On success the login state stream swaps this page for the room list.
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sign in to dampchat')),
      body: Center(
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
                  onSubmitted: (_) => _login(),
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
                FilledButton(
                  onPressed: _loading ? null : _login,
                  child: Text(_loading ? 'Signing in…' : 'Sign in'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
