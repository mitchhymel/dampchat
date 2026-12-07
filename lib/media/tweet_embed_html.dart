import 'dart:convert';

/// Where X's own embedded posts are served. Pages under it stay in the
/// webview; any other page (a link in the post) opens in the browser.
const tweetEmbedPrefix = 'https://platform.twitter.com/embed/';

/// The embed page for post [id], as X's widgets.js would put in its
/// iframe. `dnt` asks X not to use the embed for personalisation.
Uri tweetEmbedUri(String id, {required bool dark}) => Uri.https(
  'platform.twitter.com',
  '/embed/Tweet.html',
  {'id': id, 'theme': dark ? 'dark' : 'light', 'dnt': 'true'},
);

/// Script run in the embed page (native webviews) that clears the page
/// background, stops the page itself scrolling (so the mouse wheel scrolls
/// the chat) and reports the post's height whenever it changes: through the
/// JavaScript channel [channel] (webview_flutter), or WebView2's
/// `chrome.webview.postMessage` when null.
String tweetEmbedMeasureScript(String? channel) {
  final post = channel == null
      ? 'window.chrome&&window.chrome.webview&&'
            'window.chrome.webview.postMessage({h:h});'
      : 'window[${jsonEncode(channel)}]&&'
            'window[${jsonEncode(channel)}].postMessage(String(h));';
  return '''
(function(){
  if (window.__dampTweet) return; window.__dampTweet = true;
  var last = 0;
  function send(){
    var b = document.body; if (!b) return;
    var h = Math.ceil(b.scrollHeight);
    if (h > 0 && h !== last) { last = h; $post }
  }
  function start(){
    var s = document.createElement('style');
    s.textContent = 'html,body{background:transparent!important;overflow:hidden!important;margin:0!important}';
    document.head.appendChild(s);
    send();
    if (window.ResizeObserver) new ResizeObserver(send).observe(document.body);
    new MutationObserver(send).observe(document.body, {childList:true, subtree:true, attributes:true});
    window.addEventListener('load', send);
    setTimeout(send, 300); setTimeout(send, 1500); setTimeout(send, 4000);
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start); else start();
})();
''';
}

/// The height in X's `twttr.private.resize` message, which the embed page
/// posts to the page hosting its iframe (web). Null for other messages.
double? tweetEmbedHeightFromMessage(Object? data) {
  Object? msg = data;
  if (msg is String) {
    try {
      msg = jsonDecode(msg);
    } catch (_) {
      return null;
    }
  }
  if (msg is! Map) return null;
  final embed = msg['twttr.embed'];
  if (embed is! Map || embed['method'] != 'twttr.private.resize') return null;
  final params = embed['params'];
  if (params is! List || params.isEmpty || params.first is! Map) return null;
  final h = (params.first as Map)['height'];
  return h is num && h > 0 ? h.toDouble() : null;
}
