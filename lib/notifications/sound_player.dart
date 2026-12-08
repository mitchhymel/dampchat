// Plays a short sound once, for notification sounds and their previews.
export 'platform/sound_player_io.dart'
    if (dart.library.js_interop) 'platform/sound_player_web.dart';
