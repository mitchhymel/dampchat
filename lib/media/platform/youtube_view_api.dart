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
