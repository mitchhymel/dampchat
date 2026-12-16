/// How this device can play YouTube videos inside the app.
enum YoutubeInlineSupport {
  /// The YouTube iframe straight in the page (web). YouTube's own
  /// full-screen button works there.
  iframe,

  /// Our page hosting the YouTube iframe in a webview; the app does full
  /// window itself.
  webview,

  /// No webview here (Linux, or Windows without the WebView2 runtime):
  /// videos open in the browser.
  none,
}

/// Lets the card ask a playing player where it is, so full window can pick
/// up from the same spot.
abstract class YoutubePlayerHandle {
  /// Where the video is now, or null if the player can't tell.
  Future<Duration?> position();

  /// Whether it's playing (not paused, ended or still loading).
  Future<bool> isPlaying();
}

/// Why YouTube's player refused a video, from its `onError` code.
enum YoutubeRefusal {
  /// 100: the video was removed or is private.
  unavailable,

  /// 101 / 150: YouTube only plays it on YouTube itself. Age-restricted
  /// videos land here, signed in or not, as do videos whose owner turned
  /// off playing on other sites.
  onlyOnYoutube,

  /// Anything else (2: bad request, 5: the player couldn't play it).
  other;

  static YoutubeRefusal fromCode(int code) => switch (code) {
    100 => unavailable,
    101 || 150 => onlyOnYoutube,
    _ => other,
  };

  String get message => switch (this) {
    unavailable => 'This video was removed or is private.',
    onlyOnYoutube =>
      "YouTube won't play this video in other apps. It's probably "
          'age-restricted (watch it on YouTube, signed in) or its owner '
          'turned off playing it elsewhere.',
    other => "YouTube couldn't play this video here.",
  };
}
