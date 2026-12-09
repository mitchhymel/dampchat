import 'dart:math';

import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';

import '../widgets/mxc_avatar.dart';
import 'call_dock.dart';
import 'call_page.dart';
import 'call_prefs.dart';
import 'room_call.dart';

/// Watches the app's root navigator so the floating call window knows when
/// the call screen itself is showing (it hides then).
class CallRouteObserver extends NavigatorObserver {
  CallRouteObserver._();
  static final instance = CallRouteObserver._();

  /// True while the call screen is the top page. Dialogs and sheets over it
  /// don't count: the call screen is still what you're looking at.
  final callShowing = ValueNotifier<bool>(false);

  /// True while the app's first page (home) is on top, so a call docked
  /// beside the chat is in view.
  final atHome = ValueNotifier<bool>(true);

  final _routes = <Route<dynamic>>[];

  void _update() {
    final top = _routes.where((r) => r is! PopupRoute).lastOrNull;
    callShowing.value = top?.settings.name == CallPage.routeName;
    atHome.value = top == null || identical(top, _routes.firstOrNull);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    _update();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _update();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _update();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (newRoute != null) {
      if (i >= 0) {
        _routes[i] = newRoute;
      } else {
        _routes.add(newRoute);
      }
    } else if (i >= 0) {
      _routes.removeAt(i);
    }
    _update();
  }
}

/// A small floating window with the call, shown over the rest of the app
/// while you're in a call but not on the call screen. Tap it to go back,
/// drag it to any corner, or mute or hang up right from it.
///
/// Sits above the root navigator (in `MaterialApp.builder`), so it stays
/// put whatever page you open.
class CallPip extends StatelessWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  const CallPip({required this.navigatorKey, super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<RoomCall?>(
      valueListenable: RoomCall.active,
      builder: (context, session, _) => ValueListenableBuilder<bool>(
        valueListenable: CallRouteObserver.instance.callShowing,
        builder: (context, onCallScreen, _) => ListenableBuilder(
          listenable: Listenable.merge([
            CallPrefs.pip,
            CallDock.showing,
            CallRouteObserver.instance.atHome,
          ]),
          builder: (context, _) {
            final enabled = CallPrefs.pip.value;
            // Docked beside the chat, and the chat is showing.
            final docked =
                CallDock.showing.value &&
                CallRouteObserver.instance.atHome.value;
            if (session == null || onCallScreen || !enabled || docked) {
              return const SizedBox.shrink();
            }
            return _FloatingCall(
              key: ValueKey(session),
              session: session,
              onOpen: () =>
                  navigatorKey.currentState?.push(CallPage.route(session)),
            );
          },
        ),
      ),
    );
  }
}

/// Which corner the window sits in; remembered while the app runs.
Alignment _corner = Alignment.topRight;

class _FloatingCall extends StatefulWidget {
  final RoomCall session;
  final VoidCallback onOpen;
  const _FloatingCall({required this.session, required this.onOpen, super.key});

  @override
  State<_FloatingCall> createState() => _FloatingCallState();
}

class _FloatingCallState extends State<_FloatingCall> {
  /// Where the window is while being dragged; null when resting in
  /// [_corner].
  Offset? _drag;

  /// The member last seen speaking, so the window doesn't flick back to
  /// someone else the moment they pause.
  String? _lastSpeaker;

  RoomCall get session => widget.session;

  /// The tile to show: whoever is focused on the call screen, else the
  /// last person who spoke, else someone with video, else anyone, else us.
  CallTile? _pick(List<CallTile> tiles) {
    final focused = tiles.where((t) => t.key == session.focusedKey).firstOrNull;
    if (focused != null) return focused;
    final remote = tiles.where((t) => !t.isLocal && !t.isScreen).toList();
    final speaking = remote.where((t) => t.speaking && t.micOn).firstOrNull;
    if (speaking != null) _lastSpeaker = speaking.key;
    return remote.where((t) => t.key == _lastSpeaker).firstOrNull ??
        remote.where((t) => t.videoTrack != null).firstOrNull ??
        remote.firstOrNull ??
        tiles.where((t) => t.isLocal && !t.isScreen).firstOrNull;
  }

  Size _size(Size screen) {
    // Portrait-ish on phones, landscape on bigger windows.
    if (screen.shortestSide < 600) return const Size(116, 156);
    return const Size(256, 160);
  }

  Offset _cornerOffset(
    Alignment corner,
    Size screen,
    Size size,
    EdgeInsets pad,
  ) {
    const margin = 12.0;
    // Below a typical app bar at the top, above a composer at the bottom.
    final top = pad.top + kToolbarHeight + margin;
    final bottom = screen.height - pad.bottom - size.height - 88;
    final left = pad.left + margin;
    final right = screen.width - pad.right - size.width - margin;
    return Offset(
      corner.x < 0 ? left : right,
      corner.y < 0 ? top : max(top, bottom),
    );
  }

  void _settle(Size screen, Size size) {
    final pos = _drag;
    if (pos == null) return;
    final centre = pos + Offset(size.width / 2, size.height / 2);
    setState(() {
      _corner = Alignment(
        centre.dx < screen.width / 2 ? -1 : 1,
        centre.dy < screen.height / 2 ? -1 : 1,
      );
      _drag = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final screen = mq.size;
    final size = _size(screen);
    final rest = _cornerOffset(_corner, screen, size, mq.padding);
    final pos = _drag ?? rest;

    return Stack(
      children: [
        AnimatedPositioned(
          duration: _drag == null
              ? const Duration(milliseconds: 220)
              : Duration.zero,
          curve: Curves.easeOutCubic,
          left: pos.dx,
          top: pos.dy,
          width: size.width,
          height: size.height,
          child: GestureDetector(
            onPanStart: (_) => setState(() => _drag = pos),
            onPanUpdate: (d) => setState(() {
              final p = (_drag ?? pos) + d.delta;
              _drag = Offset(
                p.dx.clamp(0, screen.width - size.width),
                p.dy.clamp(0, screen.height - size.height),
              );
            }),
            onPanEnd: (_) => _settle(screen, size),
            onPanCancel: () => _settle(screen, size),
            onTap: widget.onOpen,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: ListenableBuilder(
                listenable: session,
                builder: (context, _) => _content(context, size),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _content(BuildContext context, Size size) {
    final tile = _pick(session.tiles);
    final video = tile?.videoTrack;
    final room = session.room;
    final user = tile == null
        ? null
        : room.unsafeGetUserFromMemoryOrFallback(tile.userId);
    final alone = session.members.where((m) => m.key != session.ownKey).isEmpty;
    final label = session.phase == CallPhase.connecting
        ? 'Connecting…'
        : session.reconnecting
        ? 'Reconnecting…'
        : alone
        ? 'Waiting for others'
        : tile == null || tile.isLocal
        ? 'You'
        : tile.isScreen
        ? "${user!.calcDisplayname()}'s screen"
        : user!.calcDisplayname();
    final speaking =
        tile != null && !tile.isScreen && tile.speaking && tile.micOn;

    return Semantics(
      button: true,
      label: 'Call in ${room.getLocalizedDisplayname()}. Tap to return.',
      child: Material(
        color: const Color(0xFF1E1F22),
        elevation: 10,
        shadowColor: Colors.black,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Container(
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: speaking ? const Color(0xFF3BA55C) : Colors.white12,
              width: speaking ? 2.5 : 1,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (video != null)
                lk.VideoTrackRenderer(
                  video,
                  key: ValueKey(video.sid ?? video.getCid()),
                  fit: tile!.isScreen
                      ? lk.VideoViewFit.contain
                      : lk.VideoViewFit.cover,
                  mirrorMode: tile.isScreen
                      ? lk.VideoViewMirrorMode.off
                      : lk.VideoViewMirrorMode.auto,
                )
              else if (user != null)
                Center(
                  child: MxcAvatar(
                    client: room.client,
                    mxc: user.avatarUrl,
                    name: user.calcDisplayname(),
                    size: min(size.width, size.height) * 0.38,
                  ),
                ),
              // Name and room at the top.
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black87, Colors.transparent],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        room.getLocalizedDisplayname(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Mute and hang up at the bottom.
              Positioned(
                left: 0,
                right: 0,
                bottom: 6,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _PipButton(
                      icon: session.micEnabled ? Icons.mic : Icons.mic_off,
                      label: session.micEnabled ? 'Mute' : 'Unmute',
                      background: session.micEnabled
                          ? Colors.black54
                          : Colors.white,
                      foreground: session.micEnabled
                          ? Colors.white
                          : Colors.black,
                      onPressed: () => session.setMic(!session.micEnabled),
                    ),
                    if (size.width > 200) ...[
                      const SizedBox(width: 8),
                      _PipButton(
                        icon: Icons.open_in_full,
                        label: 'Back to the call',
                        background: Colors.black54,
                        foreground: Colors.white,
                        onPressed: widget.onOpen,
                      ),
                    ],
                    const SizedBox(width: 8),
                    _PipButton(
                      icon: Icons.call_end,
                      label: 'Leave call',
                      background: const Color(0xFFDA373C),
                      foreground: Colors.white,
                      onPressed: session.leave,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small round button on the floating window. No tooltip: the window
/// sits above the navigator's overlay, where tooltips can't show.
class _PipButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onPressed;

  const _PipButton({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: background,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(7),
            child: Icon(icon, size: 18, color: foreground),
          ),
        ),
      ),
    );
  }
}
