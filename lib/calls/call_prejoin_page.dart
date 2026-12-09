import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../widgets/mxc_avatar.dart';
import 'call_page.dart';
import 'call_pip.dart';
import 'call_prefs.dart';
import 'room_call.dart';
import 'rtc_membership.dart';
import '../widgets/hover_ink.dart';

/// Opens the room's call: the pre-join screen, or the call itself if we're
/// already in it.
Future<void> openCall(BuildContext context, Room room) async {
  final active = RoomCall.active.value;
  if (active != null && active.room.id == room.id) {
    // Already on the call screen (its chat panel): nothing to open.
    if (CallRouteObserver.instance.callShowing.value) return;
    await Navigator.of(context).push(CallPage.route(active));
    return;
  }
  await Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => CallPrejoinPage(room: room)));
}

/// Lets the user pick camera and microphone on or off, with a preview of
/// their camera, before joining (or starting) the room's call.
class CallPrejoinPage extends StatefulWidget {
  final Room room;
  const CallPrejoinPage({required this.room, super.key});

  @override
  State<CallPrejoinPage> createState() => _CallPrejoinPageState();
}

class _CallPrejoinPageState extends State<CallPrejoinPage> {
  bool _camera = true;
  bool _mic = true;
  lk.LocalVideoTrack? _preview;
  String? _cameraError;
  bool _joining = false;

  /// Set once the preview track is handed to the call, so we don't stop it.
  bool _handedOver = false;

  @override
  void initState() {
    super.initState();
    // A camera picked in the settings shows in the preview right away.
    CallPrefs.cameraId.addListener(_restartPreview);
    _startPreview();
  }

  Future<void> _restartPreview() async {
    if (!_camera || _handedOver) return;
    final old = _preview;
    setState(() => _preview = null);
    await old?.stop();
    await _startPreview();
  }

  Future<void> _startPreview() async {
    try {
      await CallPrefs.load();
      final track = await lk.LocalVideoTrack.createCameraTrack(
        CallPrefs.cameraOptions(),
      );
      if (!mounted || !_camera) {
        await track.stop();
        return;
      }
      final old = _preview;
      setState(() {
        _preview = track;
        _cameraError = null;
      });
      // Two restarts in a row: keep only the newest camera.
      if (old != null && !identical(old, track)) await old.stop();
    } catch (e) {
      if (mounted) setState(() => _cameraError = 'Camera unavailable');
    }
  }

  Future<void> _toggleCamera() async {
    setState(() => _camera = !_camera);
    if (_camera) {
      await _startPreview();
    } else {
      final track = _preview;
      setState(() => _preview = null);
      await track?.stop();
    }
  }

  Future<void> _join() async {
    setState(() => _joining = true);
    final navigator = Navigator.of(context);
    _handedOver = true;
    final session = await RoomCall.join(
      widget.room,
      mic: _mic,
      camera: _camera && _cameraError == null,
      preview: _camera ? _preview : null,
    );
    navigator.pushReplacement(CallPage.route(session));
  }

  @override
  void dispose() {
    CallPrefs.cameraId.removeListener(_restartPreview);
    if (!_handedOver) _preview?.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final members = callMembersOf(room);
    final userIds = <String>{for (final m in members) m.userId}.toList();
    final names = userIds
        .map((id) => room.unsafeGetUserFromMemoryOrFallback(id))
        .map((u) => u.calcDisplayname())
        .toList();
    final ongoing = members.isNotEmpty;
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(room.getLocalizedDisplayname()),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: ColoredBox(
                      color: const Color(0xFF1E1F22),
                      child: _camera && _preview != null
                          ? lk.VideoTrackRenderer(
                              _preview!,
                              fit: lk.VideoViewFit.cover,
                            )
                          : Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  MxcAvatar(
                                    client: room.client,
                                    mxc: room
                                        .unsafeGetUserFromMemoryOrFallback(
                                          room.client.userID!,
                                        )
                                        .avatarUrl,
                                    name: room
                                        .unsafeGetUserFromMemoryOrFallback(
                                          room.client.userID!,
                                        )
                                        .calcDisplayname(),
                                    size: 96,
                                  ),
                                  if (_camera && _cameraError != null) ...[
                                    const SizedBox(height: 12),
                                    Text(
                                      _cameraError!,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CallToggleButton(
                      on: _mic,
                      onIcon: Icons.mic,
                      offIcon: Icons.mic_off,
                      label: _mic ? 'Microphone on' : 'Microphone off',
                      onPressed: () => setState(() => _mic = !_mic),
                    ),
                    const SizedBox(width: 20),
                    CallToggleButton(
                      on: _camera,
                      onIcon: Icons.videocam,
                      offIcon: Icons.videocam_off,
                      label: _camera ? 'Camera on' : 'Camera off',
                      onPressed: _toggleCamera,
                    ),
                    const SizedBox(width: 20),
                    CallToggleButton(
                      on: true,
                      onIcon: Icons.settings_outlined,
                      offIcon: Icons.settings_outlined,
                      label: 'Voice & video settings',
                      onPressed: () => showCallSettings(context),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Text(
                  ongoing
                      ? _whoIsHere(names)
                      : 'No one is in the call yet. Starting it lets '
                            'everyone in the room know.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.primary,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: _joining ? null : _join,
                  icon: _joining
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(ongoing ? Icons.call : Icons.video_call),
                  label: Text(ongoing ? 'Join call' : 'Start call'),
                ),
                if (kIsWeb) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Your browser will ask to use your camera and microphone.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white38, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _whoIsHere(List<String> names) => switch (names.length) {
    1 => '${names[0]} is in the call',
    2 => '${names[0]} and ${names[1]} are in the call',
    _ =>
      '${names[0]}, ${names[1]} and ${names.length - 2} '
          '${names.length == 3 ? 'other' : 'others'} are in the call',
  };
}

/// A round on/off button for the microphone or camera.
class CallToggleButton extends StatelessWidget {
  final bool on;
  final IconData onIcon;
  final IconData offIcon;
  final String label;
  final VoidCallback onPressed;

  const CallToggleButton({
    required this.on,
    required this.onIcon,
    required this.offIcon,
    required this.label,
    required this.onPressed,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: Material(
        color: on ? const Color(0xFF3A3B40) : Colors.white,
        shape: const CircleBorder(),
        child: InkWell(
          mouseCursor: clickCursor,
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Icon(
              on ? onIcon : offIcon,
              color: on ? Colors.white : Colors.black,
              semanticLabel: label,
            ),
          ),
        ),
      ),
    );
  }
}
