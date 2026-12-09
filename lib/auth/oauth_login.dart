import 'package:flutter/foundation.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:matrix/matrix.dart';

/// Homepage registered with the homeserver's OAuth server. Redirect URIs with
/// a custom scheme must be this host reversed, so it also fixes [_appScheme].
final _clientUri = Uri.parse('https://github.com/mitchhymel/dampchat');
const _appScheme = 'com.github.mitchhymel.dampchat';

/// Loopback port the desktop builds listen on for the redirect.
const _desktopPort = 3001;

bool get _usesAppScheme =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// Signs in through the homeserver's own login page in a browser (Matrix
/// OAuth 2.0 API, the "next-gen auth" used by matrix.org). This is the only
/// way to use an email address on servers running Matrix Authentication
/// Service, whose password API accepts usernames only.
///
/// [Client.checkHomeserver] must have succeeded and returned auth metadata.
/// [prompt] `create` opens the server's sign-up page instead of sign-in.
Future<void> oauthLogin(Client client, {String? prompt}) async {
  final Uri redirectUri;
  final String callbackUrlScheme;
  if (kIsWeb) {
    // web/auth.html posts the callback URL back to the app and closes itself.
    redirectUri = Uri(
      scheme: Uri.base.scheme,
      host: Uri.base.host,
      port: Uri.base.port,
      path: '/auth.html',
    );
    callbackUrlScheme = redirectUri.scheme;
  } else if (_usesAppScheme) {
    redirectUri = Uri.parse('$_appScheme:/login');
    callbackUrlScheme = _appScheme;
  } else {
    // Windows and Linux open the system browser and catch the redirect on a
    // local HTTP server.
    redirectUri = Uri.parse('http://localhost:$_desktopPort/login');
    callbackUrlScheme = 'http://localhost:$_desktopPort';
  }

  // Native clients may use loopback or custom-scheme redirects; a web client
  // would need an https redirect on the client_uri host, which only a hosted
  // build has, so local web builds register as native too.
  final clientData = await client.registerOidcClient(
    redirectUris: [redirectUri],
    applicationType: OidcApplicationType.native,
    clientInformation: OidcClientInformation(
      clientName: 'dampchat',
      clientUri: _clientUri,
      logoUri: null,
      tosUri: null,
      policyUri: null,
    ),
  );
  final session = await client.initOidcLoginSession(
    oidcClientData: clientData,
    redirectUri: redirectUri,
    prompt: prompt,
  );

  final result = await FlutterWebAuth2.authenticate(
    url: session.authenticationUri.toString(),
    callbackUrlScheme: callbackUrlScheme,
    options: const FlutterWebAuth2Options(useWebview: false),
  );

  final resultUri = Uri.parse(result);
  // https redirects get the response in the fragment, others in the query.
  final params = resultUri.fragment.isNotEmpty
      ? Uri.splitQueryString(resultUri.fragment)
      : resultUri.queryParameters;
  final error = params['error'];
  if (error != null) {
    throw OidcException(
      error: error,
      errorDescription: params['error_description'],
    );
  }
  final code = params['code'];
  final state = params['state'];
  if (code == null || state == null) {
    throw Exception('The sign-in page returned no authorization code.');
  }
  await client.oidcLogin(session: session, code: code, state: state);
}
