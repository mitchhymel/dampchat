import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher.dart';

/// Thrown when the user backs out of a sign-in step.
class UiaCancelled implements Exception {
  const UiaCancelled();
  @override
  String toString() => 'Cancelled';
}

/// Stages handled in the app, in the order they're preferred when the
/// server offers a choice. Anything else goes through the homeserver's
/// own web page for that stage (the spec's "fallback").
const _nativeStages = [
  AuthenticationTypes.dummy,
  'm.login.registration_token',
  'm.login.terms',
  AuthenticationTypes.password,
];

/// Picks the next stage to do from those the server allows.
String pickStage(Set<String> stages) {
  for (final s in _nativeStages) {
    if (stages.contains(s)) return s;
  }
  // Prefer a stage the user can finish in a browser over one that needs a
  // phone, and anything over SSO-style stages that redirect elsewhere.
  const lastResort = {'m.login.msisdn', AuthenticationTypes.sso};
  return stages.firstWhere(
    (s) => !lastResort.contains(s),
    orElse: () => stages.first,
  );
}

/// The homeserver's web page for [stage] (spec: "Fallback"). Opening it
/// and then retrying with just the session finishes the stage.
Uri uiaFallbackUri(Uri homeserver, String stage, String session) =>
    homeserver.replace(
      path:
          '${homeserver.path.replaceAll(RegExp(r'/$'), '')}'
          '/_matrix/client/v3/auth/${Uri.encodeComponent(stage)}/fallback/web',
      queryParameters: {'session': session},
    );

/// Runs [request], stepping the user through any User-Interactive
/// Authentication the server asks for (password, terms, a registration
/// token, a CAPTCHA...). Throws [UiaCancelled] if they back out.
///
/// [userId] fills the password stage's identifier (defaults to the signed
/// in user). [password] is used for the first password stage without
/// asking, e.g. the one just typed on the registration form.
Future<T> runWithUia<T>(
  BuildContext context,
  Client client,
  Future<T> Function(AuthenticationData? auth) request, {
  String? userId,
  String? password,
  String? title,
}) {
  final completer = Completer<T>();
  var usedPassword = false;
  var busy = false;
  late final UiaRequest<T> uia;

  Future<void> step() async {
    if (busy) return;
    busy = true;
    try {
      final session = uia.session;
      final stage = pickStage(uia.nextStages);
      AuthenticationData? auth;
      switch (stage) {
        case AuthenticationTypes.dummy:
          auth = AuthenticationData(
            type: AuthenticationTypes.dummy,
            session: session,
          );
        case 'm.login.registration_token':
          final token = await _askText(
            context,
            title: 'Registration token',
            body:
                'This homeserver only lets people with a registration token '
                'sign up. Ask its admin for one.',
            label: 'Token',
          );
          if (token == null) throw const UiaCancelled();
          auth = AuthenticationData(
            type: 'm.login.registration_token',
            session: session,
            additionalFields: {'token': token},
          );
        case 'm.login.terms':
          if (!context.mounted ||
              !await _acceptTerms(context, uia.params['m.login.terms'])) {
            throw const UiaCancelled();
          }
          auth = AuthenticationData(type: 'm.login.terms', session: session);
        case AuthenticationTypes.password:
          var pw = !usedPassword ? password : null;
          usedPassword = true;
          pw ??= await _askText(
            context,
            title: title ?? 'Confirm it\'s you',
            body: 'Enter your account password to continue.',
            label: 'Password',
            obscure: true,
          );
          if (pw == null) throw const UiaCancelled();
          auth = AuthenticationPassword(
            session: session,
            password: pw,
            identifier: AuthenticationUserIdentifier(
              user: userId ?? client.userID!,
            ),
          );
        default:
          final homeserver = client.homeserver;
          if (homeserver == null || session == null) {
            throw Exception(
              'The homeserver asked for "$stage", which '
              "dampchat can't do here.",
            );
          }
          final oauthUrl = uia.params[stage] is Map
              ? (uia.params[stage] as Map)['url'] as String?
              : null;
          final url = oauthUrl != null
              ? Uri.parse(oauthUrl)
              : uiaFallbackUri(homeserver, stage, session);
          if (!context.mounted ||
              !await _browserStep(context, stage: stage, url: url)) {
            throw const UiaCancelled();
          }
          auth = AuthenticationData(session: session);
      }
      busy = false;
      await uia.completeStage(auth);
    } catch (e) {
      busy = false;
      uia.cancel(e is Exception ? e : Exception(e));
    }
  }

  uia = UiaRequest<T>(
    request: request,
    onUpdate: (state) {
      switch (state) {
        case UiaRequestState.done:
          if (!completer.isCompleted) completer.complete(uia.result as T);
        case UiaRequestState.fail:
          if (!completer.isCompleted) {
            completer.completeError(uia.error ?? Exception('Failed'));
          }
        case UiaRequestState.waitForUser:
          step();
        case UiaRequestState.loading:
          break;
      }
    },
  );
  return completer.future;
}

Future<String?> _askText(
  BuildContext context, {
  required String title,
  required String body,
  required String label,
  bool obscure = false,
}) {
  if (!context.mounted) return Future.value();
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) {
      void submit() {
        final text = controller.text;
        if (text.isEmpty) return;
        Navigator.pop(context, text);
      }

      return AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(body),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              obscureText: obscure,
              onSubmitted: (_) => submit(),
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: label,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: submit, child: const Text('Continue')),
        ],
      );
    },
  ).whenComplete(controller.dispose);
}

/// The policies in an `m.login.terms` stage's params, as (name, url).
List<(String, Uri)> termsPolicies(Object? params) {
  final out = <(String, Uri)>[];
  if (params is! Map) return out;
  final policies = params['policies'];
  if (policies is! Map) return out;
  for (final policy in policies.values) {
    if (policy is! Map) continue;
    // Each policy has one entry per language; prefer English.
    final lang =
        (policy['en'] ??
        policy.values.firstWhere((v) => v is Map, orElse: () => null));
    if (lang is! Map) continue;
    final url = Uri.tryParse(lang['url']?.toString() ?? '');
    if (url == null) continue;
    out.add((lang['name']?.toString() ?? url.host, url));
  }
  return out;
}

Future<bool> _acceptTerms(BuildContext context, Object? params) async {
  final policies = termsPolicies(params);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) {
      var checked = false;
      return StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Terms and policies'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('This homeserver asks you to accept:'),
              const SizedBox(height: 8),
              for (final (name, url) in policies)
                TextButton.icon(
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: Text(name),
                  onPressed: () =>
                      launchUrl(url, mode: LaunchMode.externalApplication),
                ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: checked,
                onChanged: (v) => setState(() => checked = v ?? false),
                title: const Text('I accept these'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: checked ? () => Navigator.pop(context, true) : null,
              child: const Text('Continue'),
            ),
          ],
        ),
      );
    },
  );
  return ok ?? false;
}

String _stageName(String stage) => switch (stage) {
  AuthenticationTypes.recaptcha => 'Prove you\'re not a robot',
  AuthenticationTypes.emailIdentity => 'Confirm your email',
  AuthenticationTypes.msisdn => 'Confirm your phone number',
  AuthenticationTypes.sso => 'Sign in again',
  _ => 'One more step',
};

/// Opens [url] in the browser for a stage the app can't do itself, then
/// waits for the user to say they've finished it.
Future<bool> _browserStep(
  BuildContext context, {
  required String stage,
  required Uri url,
}) async {
  await launchUrl(url, mode: LaunchMode.externalApplication);
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: Text(_stageName(stage)),
      content: const Text(
        'Your homeserver opened a page in your browser. Finish the step '
        'there, then come back and press Continue.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => launchUrl(url, mode: LaunchMode.externalApplication),
          child: const Text('Open again'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Continue'),
        ),
      ],
    ),
  );
  return ok ?? false;
}
