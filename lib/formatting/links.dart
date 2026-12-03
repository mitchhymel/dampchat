import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Bare URLs in plain text: `http(s)://…` or `www.…`. Trailing punctuation
/// that usually ends a sentence isn't part of the link.
final bareUrlPattern = RegExp(
  r'''\b(?:https?://|www\.)[^\s<>"]+[^\s<>".,:;!?'")\]}]''',
  caseSensitive: false,
);

/// Link schemes the Matrix spec allows in `<a href>`.
const _allowedSchemes = {'http', 'https', 'ftp', 'mailto', 'magnet', 'matrix'};

/// [href] if it's a link we're willing to open, otherwise null.
String? safeLinkTarget(String? href) {
  if (href == null) return null;
  final uri = Uri.tryParse(href.trim());
  if (uri == null || !_allowedSchemes.contains(uri.scheme.toLowerCase())) {
    return null;
  }
  return uri.toString();
}

/// The Matrix id (`@user:server`) a matrix.to or matrix: link points to, if
/// it points to a user. Those render as mention pills.
String? matrixToIdentifier(String href) {
  final uri = Uri.tryParse(href);
  if (uri == null) return null;
  String? id;
  if (uri.host == 'matrix.to' && uri.fragment.startsWith('/')) {
    id = Uri.decodeComponent(uri.fragment.substring(1).split('?').first);
  } else if (uri.scheme == 'matrix' && uri.path.startsWith('u/')) {
    id = '@${uri.path.substring(2)}';
  }
  if (id == null || !id.startsWith('@')) return null;
  return id;
}

/// Opens [url] in the browser or the app that handles it.
Future<void> openLink(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final uri = Uri.tryParse(url);
  var ok = false;
  if (uri != null) {
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
  }
  if (!ok) {
    messenger?.showSnackBar(SnackBar(content: Text("Couldn't open $url")));
  }
}
