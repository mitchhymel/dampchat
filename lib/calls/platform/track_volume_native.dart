import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;

/// Sets how loud a remote participant plays on this device, 0 to 1.
Future<void> setTrackVolume(lk.RemoteAudioTrack track, double volume) =>
    rtc.Helper.setVolume(volume, track.mediaStreamTrack);
