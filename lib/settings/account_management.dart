import 'dart:convert';

import 'package:matrix/matrix.dart';

/// Used when the homeserver doesn't advertise its own account page.
const defaultAccountManagementUrl = 'https://account.matrix.org';

/// Finds the web page where the user manages their account and devices.
///
/// Homeservers that use next-gen auth (MSC2965/MSC3861, such as matrix.org
/// with Matrix Authentication Service) publish `account_management_uri` in
/// their auth metadata. Older servers may only list it in .well-known as
/// `org.matrix.msc2965.authentication.account`. Falls back to
/// [defaultAccountManagementUrl] when neither is found.
Future<Uri> accountManagementUri(Client client) async {
  final homeserver = client.homeserver;
  if (homeserver != null) {
    for (final path in const [
      '_matrix/client/v1/auth_metadata',
      '_matrix/client/unstable/org.matrix.msc2965/auth_metadata',
    ]) {
      final uri = _accountUriFrom(
        await _getJson(client, homeserver.resolve(path)),
        'account_management_uri',
      );
      if (uri != null) return uri;
    }
  }
  final domain = client.userID?.domain;
  if (domain != null) {
    final wellKnown = await _getJson(
      client,
      Uri.https(domain, '/.well-known/matrix/client'),
    );
    final auth = wellKnown?['org.matrix.msc2965.authentication'];
    if (auth is Map<String, dynamic>) {
      final uri = _accountUriFrom(auth, 'account');
      if (uri != null) return uri;
    }
  }
  return Uri.parse(defaultAccountManagementUrl);
}

Uri? _accountUriFrom(Map<String, dynamic>? json, String key) {
  final value = json?[key];
  if (value is! String) return null;
  final uri = Uri.tryParse(value);
  if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) {
    return null;
  }
  return uri;
}

Future<Map<String, dynamic>?> _getJson(Client client, Uri uri) async {
  try {
    final response = await client.httpClient
        .get(uri)
        .timeout(const Duration(seconds: 5));
    if (response.statusCode != 200) return null;
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    return body is Map<String, dynamic> ? body : null;
  } catch (_) {
    return null;
  }
}
