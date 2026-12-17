import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../formatting/links.dart';

/// Which site a [PostEmbed] is from.
enum PostSite { x, reddit, instagram }

/// A link to one post on a site whose own embed (the box the site gives
/// other websites to show its posts) the app shows under the message, in
/// a webview.
@immutable
class PostEmbed {
  final PostSite site;

  /// The link as it was in the message.
  final String url;

  /// The post's id on its site, for keys.
  final String id;

  /// The site's embed page for the post, in the given theme.
  final Uri Function({required bool dark}) embedUri;

  /// Pages starting with this stay in the webview; anything else (a link
  /// in the post) opens in the browser.
  final String embedPrefix;

  const PostEmbed._({
    required this.site,
    required this.url,
    required this.id,
    required this.embedUri,
    required this.embedPrefix,
  });

  String get siteName => switch (site) {
    PostSite.x => 'X',
    PostSite.reddit => 'Reddit',
    PostSite.instagram => 'Instagram',
  };

  @override
  bool operator ==(Object other) =>
      other is PostEmbed && other.site == site && other.id == id;

  @override
  int get hashCode => Object.hash(site, id);
}

// ---- X (Twitter) ----------------------------------------------------------

const _xHosts = {
  'x.com',
  'twitter.com',
  'mobile.twitter.com',
  'mobile.x.com',
  'fxtwitter.com',
  'vxtwitter.com',
  'fixupx.com',
  'fixvx.com',
};

const xEmbedPrefix = 'https://platform.twitter.com/embed/';

/// The X post [url] links to (`x.com/<user>/status/<id>`, the same on
/// twitter.com, mobile.twitter.com and the fxtwitter / vxtwitter / fixupx
/// domains people paste instead), or null.
PostEmbed? xPostFor(String url) {
  final uri = _httpUri(url);
  if (uri == null || !_xHosts.contains(_host(uri))) return null;
  final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  // /<user>/status/<id>, /i/web/status/<id>, /i/status/<id>, maybe
  // followed by /photo/1 and the like.
  for (var i = 0; i + 1 < segs.length; i++) {
    final s = segs[i].toLowerCase();
    if (s != 'status' && s != 'statuses') continue;
    final id = segs[i + 1];
    if (!RegExp(r'^\d{1,25}$').hasMatch(id)) return null;
    return PostEmbed._(
      site: PostSite.x,
      url: url,
      id: id,
      // What X's widgets.js puts in its iframe. `dnt` asks X not to use
      // the embed for personalisation.
      embedUri: ({required dark}) => Uri.https(
        'platform.twitter.com',
        '/embed/Tweet.html',
        {'id': id, 'theme': dark ? 'dark' : 'light', 'dnt': 'true'},
      ),
      embedPrefix: xEmbedPrefix,
    );
  }
  return null;
}

// ---- Reddit ---------------------------------------------------------------

const redditEmbedPrefix = 'https://embed.reddit.com/';

/// The Reddit post or comment [url] links to, or null:
/// `reddit.com/r/<sub>/comments/<id>/<slug>/` (optionally followed by a
/// comment id), on www., old., new. and m. too, or `redd.it/<id>`. Share links (`/r/<sub>/s/<code>`) don't say
/// which post they are; RedditShareResolver (reddit_share.dart) finds the
/// post link for them first.
PostEmbed? redditPostFor(String url) {
  final uri = _httpUri(url);
  if (uri == null) return null;
  final host = _host(uri);
  final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  String path;
  String id;
  if (host == 'redd.it') {
    if (segs.length != 1 || !_redditId.hasMatch(segs.first)) return null;
    id = segs.first;
    path = '/comments/$id/';
  } else if (host == 'reddit.com' ||
      host == 'old.reddit.com' ||
      host == 'new.reddit.com' ||
      host == 'm.reddit.com' ||
      host == 'np.reddit.com') {
    final at = segs.indexOf('comments');
    if (at < 0 || at + 1 >= segs.length || !_redditId.hasMatch(segs[at + 1])) {
      return null;
    }
    // Keep /r/<sub>/comments/<id>/<slug>/<comment id>: a link to one
    // comment embeds that comment.
    final keep = segs.sublist(0, (at + 4).clamp(0, segs.length));
    id = keep.length > at + 3 ? '${segs[at + 1]}/${keep.last}' : segs[at + 1];
    path = '/${keep.map(Uri.encodeComponent).join('/')}/';
  } else {
    return null;
  }
  return PostEmbed._(
    site: PostSite.reddit,
    url: url,
    id: id,
    embedUri: ({required dark}) => Uri.parse(
      'https://embed.reddit.com$path?embed=true&showmedia=true'
      '&showmore=false&depth=1&theme=${dark ? 'dark' : 'light'}',
    ),
    embedPrefix: redditEmbedPrefix,
  );
}

final _redditId = RegExp(r'^[a-z0-9]{3,12}$');

// ---- Instagram ------------------------------------------------------------

const _instagramHosts = {
  'instagram.com',
  'm.instagram.com',
  'instagr.am',
  // Fixer domains people paste so other apps show the video.
  'ddinstagram.com',
  'd.ddinstagram.com',
  'g.ddinstagram.com',
  'kkinstagram.com',
  'instagramez.com',
};

final _instagramCode = RegExp(r'^[A-Za-z0-9_-]{5,64}$');

/// The Instagram post, reel or IGTV video [url] links to, or null:
/// `instagram.com/p/<code>/`, `/reel/<code>/`, `/reels/<code>/`,
/// `/tv/<code>/`, also after a user name (`/<user>/p/<code>/`), on m.,
/// instagr.am and the ddinstagram-style fixer domains. Share links
/// (`/share/<code>`) don't say which post they are, so they get a website
/// preview instead.
///
/// The embed is Instagram's own (what its "Embed" button gives websites),
/// with the caption when [captioned] is true. Instagram has no dark
/// version: it's always a white card.
PostEmbed? instagramPostFor(String url, {bool captioned = false}) {
  final uri = _httpUri(url);
  if (uri == null || !_instagramHosts.contains(_host(uri))) return null;
  final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  for (var i = 0; i + 1 < segs.length && i < 2; i++) {
    final kind = switch (segs[i].toLowerCase()) {
      'p' => 'p',
      'reel' || 'reels' => 'reel',
      'tv' => 'tv',
      _ => null,
    };
    if (kind == null) continue;
    final code = segs[i + 1];
    if (!_instagramCode.hasMatch(code)) return null;
    final page = '/$kind/$code/embed/';
    return PostEmbed._(
      site: PostSite.instagram,
      url: url,
      id: code,
      embedUri: ({required dark}) => Uri.https(
        'www.instagram.com',
        captioned ? '${page}captioned/' : page,
      ),
      embedPrefix: 'https://www.instagram.com$page',
    );
  }
  return null;
}

// ---- Finding them in a message --------------------------------------------

/// The post [url] links to on a site that's turned on, or null.
/// [instagramCaptions] picks Instagram's embed with the caption.
PostEmbed? postEmbedFor(
  String url, {
  bool x = true,
  bool reddit = true,
  bool instagram = true,
  bool instagramCaptions = false,
}) =>
    (x ? xPostFor(url) : null) ??
    (reddit ? redditPostFor(url) : null) ??
    (instagram ? instagramPostFor(url, captioned: instagramCaptions) : null);

/// Links in [text] to X, Reddit and Instagram posts (each kind only when
/// on), at most [max], in the order they appear. The same post linked
/// twice shows once.
List<PostEmbed> postEmbedsIn(
  String text, {
  bool x = true,
  bool reddit = true,
  bool instagram = true,
  bool instagramCaptions = false,
  int max = 2,
}) {
  final out = <PostEmbed>[];
  if (!x && !reddit && !instagram) return out;
  for (final m in bareUrlPattern.allMatches(text)) {
    var url = m.group(0)!;
    if (url.toLowerCase().startsWith('www.')) url = 'https://$url';
    final post = postEmbedFor(
      url,
      x: x,
      reddit: reddit,
      instagram: instagram,
      instagramCaptions: instagramCaptions,
    );
    if (post != null && !out.contains(post)) out.add(post);
    if (out.length >= max) break;
  }
  return out;
}

Uri? _httpUri(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
    return null;
  }
  return uri;
}

String _host(Uri uri) {
  final h = uri.host.toLowerCase();
  return h.startsWith('www.') ? h.substring(4) : h;
}

// ---- Talking to the embed page --------------------------------------------

/// The height in a message an embed page posts to the page around it:
/// X's `{"twttr.embed": {"method": "twttr.private.resize", "params":
/// [{"height": h}]}}`, Reddit's `{"type": "resize.embed", "data": h}` or
/// Instagram's `{"type": "MEASURE", "details": {"height": h}}`, either as
/// an object or a JSON string. Null for other messages.
double? embedHeightFromMessage(Object? data) {
  Object? msg = data;
  if (msg is String) {
    try {
      msg = jsonDecode(msg);
    } catch (_) {
      return null;
    }
  }
  if (msg is! Map) return null;
  num? h;
  final embed = msg['twttr.embed'];
  if (embed is Map && embed['method'] == 'twttr.private.resize') {
    final params = embed['params'];
    if (params is List && params.isNotEmpty && params.first is Map) {
      h = switch ((params.first as Map)['height']) {
        final num n => n,
        _ => null,
      };
    }
  } else if (msg['type'] == 'resize.embed') {
    h = switch (msg['data']) {
      final num n => n,
      final String s => num.tryParse(s),
      _ => null,
    };
  } else if (msg['type'] == 'MEASURE') {
    final details = msg['details'];
    if (details is Map) {
      h = switch (details['height']) {
        final num n => n,
        _ => null,
      };
    }
  }
  return h == null || h <= 0 ? null : h.toDouble();
}

/// Script run in the embed page in native webviews, where it is the whole
/// page rather than an iframe. Clears the page background, stops the page
/// itself scrolling (so the mouse wheel scrolls the chat), and reports the
/// post's height whenever it changes: through the JavaScript channel
/// [channel] (webview_flutter), or WebView2's `chrome.webview.postMessage`
/// when null. It measures the page, and also passes on the resize messages
/// the embed posts to its "parent" (itself, here).
String embedMeasureScript(String? channel) {
  final post = channel == null
      ? 'window.chrome&&window.chrome.webview&&'
            'window.chrome.webview.postMessage({h:h});'
      : 'window[${jsonEncode(channel)}]&&'
            'window[${jsonEncode(channel)}].postMessage(String(h));';
  return '''
(function(){
  if (window.__dampEmbed) return; window.__dampEmbed = true;
  var last = 0, told = 0;
  function report(h){ h = Math.ceil(h); if (h > 0 && h !== last) { last = h; $post } }
  function send(){ if (told) return; var b = document.body; if (b) report(b.scrollHeight); }
  window.addEventListener('message', function(e){
    var d = e.data, h = 0;
    try { if (typeof d === 'string') d = JSON.parse(d); } catch (_) { return; }
    if (!d) return;
    if (d.type === 'resize.embed') h = Number(d.data);
    if (d.type === 'MEASURE' && d.details) h = Number(d.details.height);
    var t = d['twttr.embed'];
    if (t && t.method === 'twttr.private.resize' && t.params && t.params[0]) h = Number(t.params[0].height);
    if (h > 0) { told = 1; report(h); }
  });
  function start(){
    var s = document.createElement('style');
    s.textContent = 'html,body{background:transparent!important;overflow:hidden!important;margin:0!important}';
    (document.head || document.documentElement).appendChild(s);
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

/// Script run in an embed page in native webviews when the user has
/// turned on autoplay for link previews: starts each video in the post
/// (also inside the page's web components, like Reddit's player), muted
/// and inline, once. A video the user pauses or unmutes afterwards is left
/// alone. Players that only make their video after a while are found by
/// looking again for the first half minute.
const embedAutoplayScript = '''
(function(){
  if (window.__dampAutoplay) return; window.__dampAutoplay = true;
  var started = new WeakSet(), tries = new WeakMap();
  function videos(root, out){
    var all = root.querySelectorAll('*');
    for (var i = 0; i < all.length; i++) {
      var el = all[i];
      if (el.tagName === 'VIDEO') out.push(el);
      var tag = el.tagName.toLowerCase();
      if (tag.indexOf('shreddit-player') === 0 && !el.hasAttribute('autoplay')) {
        el.setAttribute('autoplay', '');
      }
      if (el.shadowRoot) videos(el.shadowRoot, out);
    }
    return out;
  }
  function start(v){
    if (started.has(v)) return;
    var n = tries.get(v) || 0;
    if (n >= 5) return;
    tries.set(v, n + 1);
    v.muted = true; v.defaultMuted = true;
    v.playsInline = true; v.setAttribute('playsinline', ''); v.setAttribute('muted', '');
    if (!v.paused) { started.add(v); return; }
    try {
      var p = v.play();
      if (p && p.then) p.then(function(){ started.add(v); }, function(){});
      else started.add(v);
    } catch (_) {}
  }
  function scan(){ var b = document.body; if (b) videos(document, []).forEach(start); }
  var queued = 0;
  function soon(){ if (queued) return; queued = setTimeout(function(){ queued = 0; scan(); }, 250); }
  function begin(){
    scan();
    var watch = new MutationObserver(soon);
    watch.observe(document.documentElement, {childList:true, subtree:true});
    var n = 0, h = setInterval(function(){
      scan();
      if (++n >= 30) { clearInterval(h); watch.disconnect(); }
    }, 1000);
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', begin); else begin();
})();
''';

/// Script run in an embed page in native webviews when autoplay for link
/// previews is off. Some embeds (Reddit's player) start their video by
/// themselves, muted, as soon as it is on screen; this stops that, so a
/// video only plays after the user presses play.
///
/// It takes the `autoplay` attribute off videos and players (also inside
/// the page's web components), and pauses any video that starts without a
/// click, tap or key press just before. Once the user has started a video,
/// the page may play and resume it as it likes.
const embedNoAutoplayScript = '''
(function(){
  if (window.__dampNoAutoplay) return; window.__dampNoAutoplay = true;
  var lastInput = 0, allowed = new WeakSet(), watched = new WeakSet();
  function input(){ lastInput = Date.now(); }
  ['pointerdown','mousedown','touchstart','keydown','click'].forEach(function(t){
    window.addEventListener(t, input, true);
  });
  function byUser(){ return Date.now() - lastInput < 1500; }
  function stop(v){
    if (allowed.has(v)) return;
    if (byUser()) { allowed.add(v); return; }
    try { v.pause(); } catch (_) {}
  }
  var play = HTMLMediaElement.prototype.play;
  HTMLMediaElement.prototype.play = function(){
    if (this.tagName === 'VIDEO' && !allowed.has(this)) {
      if (byUser()) allowed.add(this);
      else return Promise.reject(new DOMException('Autoplay is off', 'NotAllowedError'));
    }
    return play.apply(this, arguments);
  };
  function fix(v){
    if (!allowed.has(v)) {
      v.autoplay = false; v.removeAttribute('autoplay');
      if (!v.paused) stop(v);
    }
    if (watched.has(v)) return;
    watched.add(v);
    v.addEventListener('play', function(){ stop(v); });
    v.addEventListener('playing', function(){ stop(v); });
  }
  function scan(root){
    var all = root.querySelectorAll('*');
    for (var i = 0; i < all.length; i++) {
      var el = all[i];
      if (el.tagName === 'VIDEO') fix(el);
      else if (el.tagName.toLowerCase().indexOf('shreddit-player') === 0 &&
          el.hasAttribute('autoplay')) el.removeAttribute('autoplay');
      if (el.shadowRoot) scan(el.shadowRoot);
    }
  }
  var queued = 0;
  function soon(){ if (queued) return; queued = setTimeout(function(){ queued = 0; scan(document); }, 100); }
  function begin(){
    scan(document);
    new MutationObserver(soon).observe(document.documentElement, {childList:true, subtree:true, attributes:true, attributeFilter:['autoplay']});
    var n = 0, h = setInterval(function(){ scan(document); if (++n >= 60) clearInterval(h); }, 500);
  }
  if (document.documentElement) begin(); else document.addEventListener('DOMContentLoaded', begin);
})();
''';
