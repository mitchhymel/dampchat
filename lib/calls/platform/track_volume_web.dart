import 'dart:js_interop';

import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:web/web.dart' as web;

/// Sets how loud a remote participant plays on this device, 0 to 1.
///
/// On web LiveKit plays each remote audio track through an `<audio>`
/// element whose id is `livekit_audio_` plus the track's cid.
Future<void> setTrackVolume(lk.RemoteAudioTrack track, double volume) async {
  final element = web.document.getElementById(
    'livekit_audio_${track.getCid()}',
  );
  if (element != null && element.isA<web.HTMLAudioElement>()) {
    (element as web.HTMLAudioElement).volume = volume.clamp(0, 1);
  }
}
