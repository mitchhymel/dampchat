import 'dart:convert';

/// The made-up https site our player page claims to be. YouTube refuses
/// embeds from a page with no origin ("Error 153"), so native apps load the
/// page as if from here: with a base URL on Android/iOS, and through a
/// WebView2 virtual host on Windows. Nothing is fetched from it.
const playerHost = 'player.dampchat.invalid';
const playerOrigin = 'https://$playerHost';

/// A page that fills the webview with YouTube's player iframe ([src], an
/// embed URL; without it the page takes `?src=` from its own address) and
/// keeps track of where the video is, which the app reads with `dcTime()`
/// and `dcPlaying()`. It uses YouTube's iframe message protocol directly
/// rather than loading the IFrame API script from youtube.com.
String youtubePlayerHtml({Uri? src}) {
  final fixed = src == null ? 'null' : jsonEncode(src.toString());
  return '''<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>
html,body{margin:0;padding:0;width:100%;height:100%;background:#000;overflow:hidden}
iframe{position:fixed;top:0;left:0;width:100%;height:100%;border:0}
</style>
</head>
<body>
<script>
var dc = {t: 0, playing: false};
var src = $fixed || new URLSearchParams(location.search).get('src') || '';
if (src.indexOf('https://www.youtube-nocookie.com/embed/') !== 0) src = 'about:blank';
var m = /[?&]start=(\\d+)/.exec(src);
if (m) dc.t = +m[1];
var f = document.createElement('iframe');
f.allow = 'autoplay; encrypted-media; picture-in-picture';
f.referrerPolicy = 'strict-origin-when-cross-origin';
f.src = src;
document.body.appendChild(f);
function send(o) {
  if (f.contentWindow) f.contentWindow.postMessage(JSON.stringify(o), '*');
}
function listen() { send({event: 'listening', id: 'dc', channel: 'widget'}); }
f.addEventListener('load', function () {
  listen();
  var n = 0;
  var h = setInterval(function () { listen(); if (++n > 10) clearInterval(h); }, 500);
});
window.addEventListener('message', function (e) {
  if (e.source !== f.contentWindow) return;
  var d;
  try { d = typeof e.data === 'string' ? JSON.parse(e.data) : e.data; } catch (_) { return; }
  if (!d) return;
  var i = d.info;
  if (d.event === 'onStateChange' && typeof i === 'number') {
    dc.playing = i === 1;
  } else if (i && typeof i === 'object') {
    if (typeof i.currentTime === 'number') dc.t = i.currentTime;
    if (typeof i.playerState === 'number') dc.playing = i.playerState === 1;
  }
});
function dcTime() { return dc.t; }
function dcPlaying() { return dc.playing; }
function dcCommand(name, args) { send({event: 'command', func: name, args: args || []}); }
</script>
</body>
</html>
''';
}
