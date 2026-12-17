import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';

import '../calls/call_prefs.dart';
import '../calls/platform/headset_mute.dart';
import '../calls/room_call.dart';
import '../theme/dampchat_theme.dart';
import 'setting_anchor.dart';

/// Settings › Voice & video: pick and test the camera, microphone and
/// speakers used in calls, and how calls behave. Saved on this device.
class CallSettings extends StatefulWidget {
  /// Shown from inside a call: pickers and switches only, no tests.
  final bool inCallSheet;

  const CallSettings({this.inCallSheet = false, super.key});

  @override
  State<CallSettings> createState() => _CallSettingsState();
}

class _CallSettingsState extends State<CallSettings> {
  List<lk.MediaDevice> _cameras = const [];
  List<lk.MediaDevice> _mics = const [];
  List<lk.MediaDevice> _speakers = const [];
  StreamSubscription<List<lk.MediaDevice>>? _deviceSub;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await CallPrefs.load();
    _deviceSub = lk.Hardware.instance.onDeviceChange.stream.listen(
      (_) => _refreshDevices(),
    );
    await _refreshDevices();
    if (mounted) setState(() => _loaded = true);
  }

  /// Device names are only known once the app may use them (browsers), so
  /// this runs again after each test starts.
  Future<void> _refreshDevices() async {
    try {
      final all = await lk.Hardware.instance.enumerateDevices();
      if (!mounted) return;
      setState(() {
        _cameras = all.where((d) => d.kind == 'videoinput').toList();
        _mics = all.where((d) => d.kind == 'audioinput').toList();
        _speakers = all.where((d) => d.kind == 'audiooutput').toList();
      });
    } catch (e) {
      debugPrint('[Settings] Could not list devices: $e');
    }
  }

  @override
  void dispose() {
    _deviceSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    if (widget.inCallSheet) return _buildSheet(context);
    final inCall = RoomCall.active.value != null;
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: const Text('Voice & video'),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                if (inCall)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Text(
                      "You're in a call: changes apply to it right away. "
                      'Testing is off until you leave it.',
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                  ),
                _header(context, 'Camera'),
                SettingAnchor(
                  id: 'calls.camera',
                  child: _CameraTest(
                    cameras: _cameras,
                    enabled: !inCall,
                    onStarted: _refreshDevices,
                  ),
                ),
                _header(context, 'Microphone'),
                SettingAnchor(
                  id: 'calls.microphone',
                  child: _MicTest(
                    mics: _mics,
                    enabled: !inCall,
                    onStarted: _refreshDevices,
                  ),
                ),
                ..._speakerAndProcessing(),
                _header(context, 'During calls'),
                ..._duringCalls(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text(
                    'These are saved on this device only.',
                    style: TextStyle(color: c.muted, fontSize: 13),
                  ),
                ),
              ],
            ),
    );
  }

  /// The same settings inside a call (the call's settings button): device
  /// pickers without the tests, applied to the call right away.
  Widget _buildSheet(BuildContext context) {
    final c = DampColors.of(context);
    return Material(
      color: c.chat,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Voice & video',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
          ),
          Flexible(
            child: !_loaded
                ? const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: 16),
                    children: [
                      if (!CallPrefs.isPhone)
                        _DevicePicker(
                          label: 'Camera',
                          icon: Icons.videocam_outlined,
                          devices: _cameras,
                          value: CallPrefs.cameraId,
                          onChanged: CallPrefs.setCamera,
                        ),
                      if (CallPrefs.canPickMic)
                        _DevicePicker(
                          label: 'Microphone',
                          icon: Icons.mic_none,
                          devices: _mics,
                          value: CallPrefs.micId,
                          onChanged: CallPrefs.setMic,
                        ),
                      ..._speakerAndProcessing(),
                      ..._duringCalls(inCall: true),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Text(
                          'Changes apply right away and are saved on this '
                          'device. Test your camera and microphone in '
                          'Settings › Voice & video.',
                          style: TextStyle(color: c.muted, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  List<Widget> _speakerAndProcessing() => [
    if (CallPrefs.canPickSpeaker)
      SettingAnchor(
        id: 'calls.speaker',
        child: _DevicePicker(
          label: 'Speakers or headphones',
          icon: Icons.headphones_outlined,
          devices: _speakers,
          value: CallPrefs.speakerId,
          onChanged: (id) async {
            await CallPrefs.setSpeaker(id);
            await CallPrefs.applyOutput();
          },
        ),
      ),
    ValueListenableBuilder<bool>(
      valueListenable: CallPrefs.noiseSuppression,
      builder: (context, v, _) => SettingAnchor(
        id: 'calls.noise-suppression',
        child: SwitchListTile(
          value: v,
          onChanged: CallPrefs.setNoiseSuppression,
          title: const Text('Noise suppression'),
          subtitle: const Text(
            'Filter out background noise like fans and typing',
          ),
        ),
      ),
    ),
    ValueListenableBuilder<bool>(
      valueListenable: CallPrefs.echoCancellation,
      builder: (context, v, _) => SettingAnchor(
        id: 'calls.echo-cancellation',
        child: SwitchListTile(
          value: v,
          onChanged: CallPrefs.setEchoCancellation,
          title: const Text('Echo cancellation'),
          subtitle: const Text(
            "Stop others hearing themselves through your "
            'speakers. Turn off only with headphones.',
          ),
        ),
      ),
    ),
    ValueListenableBuilder<bool>(
      valueListenable: CallPrefs.autoGain,
      builder: (context, v, _) => SettingAnchor(
        id: 'calls.auto-gain',
        child: SwitchListTile(
          value: v,
          onChanged: CallPrefs.setAutoGain,
          title: const Text('Automatic volume'),
          subtitle: const Text('Even out how loud your microphone is'),
        ),
      ),
    ),
  ];

  /// Speakerphone (phones; a call has its own speaker button) and the
  /// floating window.
  List<Widget> _duringCalls({bool inCall = false}) => [
    if (CallPrefs.isPhone && !inCall)
      ValueListenableBuilder<bool>(
        valueListenable: CallPrefs.speakerphone,
        builder: (context, v, _) => SettingAnchor(
          id: 'calls.speakerphone',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ListTile(
                title: Text('Sound comes out of'),
                subtitle: Text(
                  'Where calls start. Switch any time with the '
                  'speaker button in a call. Headphones always '
                  'win.',
                ),
              ),
              RadioGroup<bool>(
                groupValue: v,
                onChanged: (v) {
                  if (v != null) CallPrefs.setSpeakerphone(v);
                },
                child: const Column(
                  children: [
                    RadioListTile<bool>(
                      value: true,
                      secondary: Icon(Icons.volume_up),
                      title: Text('Speaker'),
                      subtitle: Text('Loud, for video calls'),
                    ),
                    RadioListTile<bool>(
                      value: false,
                      secondary: Icon(Icons.phone_in_talk),
                      title: Text('Earpiece'),
                      subtitle: Text(
                        'Quiet, held to your ear like a phone '
                        'call',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ValueListenableBuilder<bool>(
      valueListenable: CallPrefs.pip,
      builder: (context, v, _) => SettingAnchor(
        id: 'calls.pip',
        child: SwitchListTile(
          value: v,
          onChanged: CallPrefs.setPip,
          title: const Text('Floating call window'),
          subtitle: const Text(
            'When you leave the call screen, keep the call in a '
            'small window over the app. Tap it to go back, drag '
            'it to any corner.',
          ),
        ),
      ),
    ),
    ValueListenableBuilder<bool>(
      valueListenable: CallPrefs.reactionSounds,
      builder: (context, v, _) => SettingAnchor(
        id: 'calls.reaction-sounds',
        child: SwitchListTile(
          value: v,
          onChanged: CallPrefs.setReactionSounds,
          title: const Text('Reaction sounds'),
          subtitle: const Text(
            'Play a sound for reactions and raised hands, like a '
            'bark for 🐶 or applause for 👏',
          ),
        ),
      ),
    ),
    const SettingAnchor(
      id: 'calls.reaction-volume',
      child: _ReactionVolumeSlider(),
    ),
    if (HeadsetMute.supported)
      ValueListenableBuilder<bool>(
        valueListenable: CallPrefs.headsetMute,
        builder: (context, v, _) => SettingAnchor(
          id: 'calls.headset-mute',
          child: SwitchListTile(
            value: v,
            onChanged: CallPrefs.setHeadsetMute,
            title: const Text('Headset mute button'),
            subtitle: Text(
              defaultTargetPlatform == TargetPlatform.android
                  ? 'The mute or play/pause button on a Bluetooth or wired '
                        'headset mutes and unmutes you in calls'
                  : 'The mute button or gesture on your headset mutes and '
                        'unmutes you in calls',
            ),
          ),
        ),
      ),
  ];

  Widget _header(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text,
      style: TextStyle(
        color: DampColors.of(context).accent,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// A dropdown of devices of one kind, "System default" first.
class _DevicePicker extends StatelessWidget {
  final String label;
  final IconData icon;
  final List<lk.MediaDevice> devices;
  final ValueNotifier<String?> value;
  final Future<void> Function(String? id) onChanged;

  const _DevicePicker({
    required this.label,
    required this.icon,
    required this.devices,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: value,
      builder: (context, current, _) {
        // A saved device that's unplugged shows as the default.
        final known = devices.any((d) => d.deviceId == current);
        final seen = <String>{};
        final unique = [
          for (final d in devices)
            if (d.deviceId.isNotEmpty &&
                d.deviceId != 'default' &&
                seen.add(d.deviceId))
              d,
        ];
        return ListTile(
          leading: Icon(icon),
          title: Text(label),
          subtitle: DropdownButton<String?>(
            isExpanded: true,
            value: known ? current : null,
            onChanged: (id) => onChanged(id),
            items: [
              const DropdownMenuItem(
                value: null,
                child: Text('System default'),
              ),
              for (final (i, d) in unique.indexed)
                DropdownMenuItem(
                  value: d.deviceId,
                  child: Text(
                    d.label.isEmpty ? '$label ${i + 1}' : d.label,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Camera picker (computers) and a live preview.
class _CameraTest extends StatefulWidget {
  final List<lk.MediaDevice> cameras;
  final bool enabled;
  final VoidCallback onStarted;
  const _CameraTest({
    required this.cameras,
    required this.enabled,
    required this.onStarted,
  });

  @override
  State<_CameraTest> createState() => _CameraTestState();
}

class _CameraTestState extends State<_CameraTest> {
  lk.LocalVideoTrack? _track;
  bool _starting = false;
  String? _error;
  lk.CameraPosition _position = lk.CameraPosition.front;

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      final track = await lk.LocalVideoTrack.createCameraTrack(
        CallPrefs.cameraOptions(position: _position),
      );
      if (!mounted) {
        await track.stop();
        return;
      }
      setState(() => _track = track);
      widget.onStarted();
    } catch (e) {
      if (mounted) setState(() => _error = "Couldn't start the camera: $e");
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _stop() async {
    final track = _track;
    setState(() => _track = null);
    await track?.stop();
  }

  Future<void> _restart() async {
    if (_track == null) return;
    await _stop();
    await _start();
  }

  @override
  void dispose() {
    _track?.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final track = _track;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!CallPrefs.isPhone)
          _DevicePicker(
            label: 'Camera',
            icon: Icons.videocam_outlined,
            devices: widget.cameras,
            value: CallPrefs.cameraId,
            onChanged: (id) async {
              await CallPrefs.setCamera(id);
              await _restart();
            },
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ColoredBox(
                    color: const Color(0xFF1E1F22),
                    child: track != null
                        ? lk.VideoTrackRenderer(
                            track,
                            fit: lk.VideoViewFit.cover,
                          )
                        : Center(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                _error ??
                                    'Check how you look before a call. '
                                        'Only you see this.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white70),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: !widget.enabled || _starting
                    ? null
                    : track == null
                    ? _start
                    : _stop,
                icon: Icon(track == null ? Icons.videocam : Icons.videocam_off),
                label: Text(track == null ? 'Test camera' : 'Stop camera'),
              ),
              if (CallPrefs.isPhone && track != null)
                OutlinedButton.icon(
                  onPressed: () async {
                    _position = _position.switched();
                    await track.setCameraPosition(_position);
                  },
                  icon: const Icon(Icons.cameraswitch),
                  label: const Text('Switch camera'),
                ),
            ],
          ),
        ),
        if (!widget.enabled)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              'Your camera is in use by the call.',
              style: TextStyle(color: c.muted, fontSize: 12),
            ),
          ),
      ],
    );
  }
}

/// Microphone picker (computers), a level meter, and "Hear yourself",
/// which plays the microphone back through the speakers. Runs the sound
/// through a WebRTC connection to itself, like a call does, so what you
/// hear has the same noise suppression and echo cancellation.
class _MicTest extends StatefulWidget {
  final List<lk.MediaDevice> mics;
  final bool enabled;
  final VoidCallback onStarted;
  const _MicTest({
    required this.mics,
    required this.enabled,
    required this.onStarted,
  });

  @override
  State<_MicTest> createState() => _MicTestState();
}

class _MicTestState extends State<_MicTest> {
  _Loopback? _loop;
  bool _starting = false;
  bool _hear = false;
  String? _error;

  /// 0 to 1, smoothed.
  double _level = 0;
  double _peak = 0;
  Timer? _poll;

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      await CallPrefs.applyOutput();
      final loop = await _Loopback.start(CallPrefs.audioOptions());
      if (!mounted) {
        await loop.dispose();
        return;
      }
      loop.setPlayback(_hear);
      setState(() => _loop = loop);
      _poll = Timer.periodic(const Duration(milliseconds: 80), (_) async {
        final raw = await loop.level();
        if (!mounted) return;
        setState(() {
          // Rise fast, fall slowly, like a real meter.
          _level = raw > _level ? raw : _level * 0.8 + raw * 0.2;
          _peak = max(_level, _peak - 0.01);
        });
      });
      widget.onStarted();
    } catch (e) {
      if (mounted) {
        setState(() => _error = "Couldn't start the microphone: $e");
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _stop() async {
    _poll?.cancel();
    final loop = _loop;
    setState(() {
      _loop = null;
      _level = 0;
      _peak = 0;
    });
    await loop?.dispose();
  }

  Future<void> _restart() async {
    if (_loop == null) return;
    await _stop();
    await _start();
  }

  @override
  void initState() {
    super.initState();
    // Restart with new processing settings so the test sounds like a call.
    for (final n in _processing) {
      n.addListener(_restart);
    }
  }

  List<ValueNotifier<bool>> get _processing => [
    CallPrefs.noiseSuppression,
    CallPrefs.echoCancellation,
    CallPrefs.autoGain,
  ];

  @override
  void dispose() {
    for (final n in _processing) {
      n.removeListener(_restart);
    }
    _poll?.cancel();
    _loop?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final running = _loop != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (CallPrefs.canPickMic)
          _DevicePicker(
            label: 'Microphone',
            icon: Icons.mic_none,
            devices: widget.mics,
            value: CallPrefs.micId,
            onChanged: (id) async {
              await CallPrefs.setMic(id);
              await _restart();
            },
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: _LevelMeter(level: _level, peak: _peak, active: running),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text(
            _error ??
                (running
                    ? (_level > 0.05
                          ? 'We hear you.'
                          : 'Say something: the bars should move.')
                    : 'Test your microphone: the bars move when you talk.'),
            style: TextStyle(
              color: _error != null ? c.danger : c.muted,
              fontSize: 13,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.tonalIcon(
                onPressed: !widget.enabled || _starting
                    ? null
                    : running
                    ? _stop
                    : _start,
                icon: Icon(running ? Icons.stop : Icons.mic),
                label: Text(running ? 'Stop test' : 'Test microphone'),
              ),
              FilterChip(
                selected: _hear,
                onSelected: (v) {
                  setState(() => _hear = v);
                  _loop?.setPlayback(v);
                },
                avatar: const Icon(Icons.hearing, size: 18),
                label: const Text('Hear yourself'),
              ),
            ],
          ),
        ),
        if (_hear)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Text(
              'Plays your microphone back to you as others would hear it. '
              'Use headphones, or it may echo.',
              style: TextStyle(color: c.muted, fontSize: 12),
            ),
          ),
      ],
    );
  }
}

/// A row of segments lighting up with the microphone level.
class _LevelMeter extends StatelessWidget {
  final double level;
  final double peak;
  final bool active;
  const _LevelMeter({
    required this.level,
    required this.peak,
    required this.active,
  });

  @override
  Widget build(BuildContext context) {
    const segments = 24;
    final c = DampColors.of(context);
    final lit = (level * segments).round();
    final peakAt = (peak * segments).round() - 1;
    return Semantics(
      label: 'Microphone level ${(level * 100).round()} percent',
      child: SizedBox(
        height: 14,
        child: Row(
          children: [
            for (var i = 0; i < segments; i++)
              Expanded(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    color: !active
                        ? c.muted.withValues(alpha: 0.2)
                        : i < lit || i == peakAt
                        ? (i >= segments * 0.85
                              ? const Color(0xFFF23F43)
                              : i >= segments * 0.65
                              ? const Color(0xFFF0B232)
                              : const Color(0xFF3BA55C))
                        : c.muted.withValues(alpha: 0.2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The microphone sent over a WebRTC connection to ourselves: gives a
/// level reading on every platform (from the connection's stats) and lets
/// the far end be played back.
class _Loopback {
  final lk.LocalAudioTrack track;
  final rtc.RTCPeerConnection sender;
  final rtc.RTCPeerConnection receiver;
  final rtc.RTCVideoRenderer renderer;
  rtc.MediaStreamTrack? _remote;
  bool _playback = false;

  _Loopback._(this.track, this.sender, this.receiver, this.renderer);

  static Future<_Loopback> start(lk.AudioCaptureOptions options) async {
    final track = await lk.LocalAudioTrack.create(options);
    const config = {'iceServers': <Object>[], 'sdpSemantics': 'unified-plan'};
    final a = await rtc.createPeerConnection(config);
    final b = await rtc.createPeerConnection(config);
    final renderer = rtc.RTCVideoRenderer();
    await renderer.initialize();
    final loop = _Loopback._(track, a, b, renderer);
    a.onIceCandidate = (c) => b.addCandidate(c).catchError((_) {});
    b.onIceCandidate = (c) => a.addCandidate(c).catchError((_) {});
    b.onTrack = (e) {
      loop._remote = e.track;
      e.track.enabled = loop._playback;
      if (kIsWeb && e.streams.isNotEmpty) {
        // Browsers play remote sound through a media element.
        renderer.srcObject = e.streams.first;
        renderer.muted = !loop._playback;
      }
    };
    await a.addTrack(track.mediaStreamTrack, track.mediaStream);
    final offer = await a.createOffer();
    await a.setLocalDescription(offer);
    await b.setRemoteDescription(offer);
    final answer = await b.createAnswer();
    await b.setLocalDescription(answer);
    await a.setRemoteDescription(answer);
    return loop;
  }

  void setPlayback(bool on) {
    _playback = on;
    _remote?.enabled = on;
    if (kIsWeb) renderer.muted = !on;
  }

  /// The microphone's level, 0 to 1.
  Future<double> level() async {
    var level = 0.0;
    try {
      for (final pc in [sender, receiver]) {
        for (final report in await pc.getStats()) {
          if (report.type != 'media-source' && report.type != 'inbound-rtp') {
            continue;
          }
          final v = report.values['audioLevel'];
          if (v is num) level = max(level, v.toDouble());
        }
      }
    } catch (_) {}
    // audioLevel is linear; speech sits low on it, so lift it to read well.
    return sqrt(level.clamp(0, 1));
  }

  Future<void> dispose() async {
    try {
      renderer.srcObject = null;
      await renderer.dispose();
      await sender.close();
      await receiver.close();
      await track.stop();
    } catch (_) {}
  }
}

/// How loud reaction and raised hand sounds play in calls. Letting go of
/// the slider plays a sample at the new volume.
class _ReactionVolumeSlider extends StatelessWidget {
  const _ReactionVolumeSlider();

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: CallPrefs.reactionSounds,
      builder: (context, on, _) => ValueListenableBuilder<double>(
        valueListenable: CallPrefs.reactionVolume,
        builder: (context, volume, _) {
          final percent = (volume * 100).round();
          return ListTile(
            enabled: on,
            leading: Icon(
              volume == 0
                  ? Icons.volume_off
                  : volume < 0.5
                  ? Icons.volume_down
                  : Icons.volume_up,
            ),
            title: const Text('Reaction sound volume'),
            subtitle: Row(
              children: [
                Expanded(
                  child: Slider(
                    value: volume,
                    divisions: 20,
                    label: '$percent%',
                    onChanged: on
                        ? (v) => CallPrefs.setReactionVolume(v, save: false)
                        : null,
                    onChangeEnd: (v) {
                      CallPrefs.setReactionVolume(v);
                      RoomCall.previewReactionSound();
                    },
                  ),
                ),
                SizedBox(
                  width: 44,
                  child: Text(
                    '$percent%',
                    textAlign: TextAlign.end,
                    style: TextStyle(color: c.muted),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
