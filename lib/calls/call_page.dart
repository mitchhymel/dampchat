import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';

import '../widgets/mxc_avatar.dart';
import 'call_prejoin_page.dart' show CallToggleButton;
import 'room_call.dart';
import 'rtc_membership.dart';
import '../widgets/hover_ink.dart';

const _callBackground = Color(0xFF111214);
const _tileBackground = Color(0xFF26272B);
const _speakingColor = Color(0xFF3BA55C);

/// The call screen: a grid of square tiles, one per participant, or one
/// participant filling the view when focused.
class CallPage extends StatefulWidget {
  final RoomCall session;
  const CallPage({required this.session, super.key});

  static const routeName = 'call';

  static Route<void> route(RoomCall session) => MaterialPageRoute(
    builder: (_) => CallPage(session: session),
    settings: const RouteSettings(name: routeName),
  );

  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  RoomCall get session => widget.session;

  @override
  void initState() {
    super.initState();
    session.addListener(_onChanged);
  }

  @override
  void dispose() {
    session.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    if (session.phase == CallPhase.ended) {
      final reason = session.endedReason;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).popUntil((r) => r.settings.name != 'call');
      if (reason != null) {
        messenger.showSnackBar(SnackBar(content: Text(reason)));
      }
      return;
    }
    setState(() {});
  }

  Future<void> _hangUp() async {
    if (!canEndCallForAll(session.room) || session.members.length <= 1) {
      await session.leave();
      return;
    }
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.call_end),
              title: const Text('Leave call'),
              subtitle: const Text('The call keeps going for everyone else'),
              onTap: () => Navigator.pop(context, 'leave'),
            ),
            ListTile(
              leading: Icon(
                Icons.cancel,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                'End call for everyone',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              subtitle: const Text('Disconnects everyone in the call'),
              onTap: () => Navigator.pop(context, 'end'),
            ),
          ],
        ),
      ),
    );
    if (choice == 'leave') await session.leave();
    if (choice == 'end') await session.endForAll();
  }

  Future<void> _toggleScreenShare() async {
    if (session.screenSharing) {
      await session.stopScreenShare();
      return;
    }
    String? sourceId;
    final desktopApp =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.macOS);
    if (desktopApp) {
      // Browsers and Android show their own picker; desktop apps ask here.
      final source = await showDialog<rtc.DesktopCapturerSource>(
        context: context,
        builder: (_) => lk.ScreenSelectDialog(),
      );
      if (source == null) return;
      sourceId = source.id;
    }
    try {
      await session.startScreenShare(sourceId: sourceId);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share your screen: $e')),
      );
    }
  }

  Future<void> _pickReaction() async {
    final emoji = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF2B2D31),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final emoji in reactionNames.keys)
                InkWell(
                  mouseCursor: clickCursor,
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => Navigator.pop(context, emoji),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(emoji, style: const TextStyle(fontSize: 30)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (emoji != null) await session.sendReaction(emoji);
  }

  @override
  Widget build(BuildContext context) {
    final tiles = session.tiles;
    final focused = tiles.where((t) => t.key == session.focusedKey).firstOrNull;
    final isMobile =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final count = session.members.map((m) => m.userId).toSet().length;

    return PopScope(
      // Back leaves focus first, then minimises the call (it keeps going;
      // the room shows a banner to come back).
      canPop: focused == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && focused != null) session.setFocus(null);
      },
      child: Scaffold(
        backgroundColor: _callBackground,
        appBar: AppBar(
          backgroundColor: _callBackground,
          foregroundColor: Colors.white,
          leading: focused != null
              ? IconButton(
                  tooltip: 'Back to everyone',
                  icon: const Icon(Icons.grid_view),
                  onPressed: () => session.setFocus(null),
                )
              : IconButton(
                  tooltip: 'Back to chat (stay in call)',
                  icon: const Icon(Icons.keyboard_arrow_down),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                session.room.getLocalizedDisplayname(),
                style: const TextStyle(fontSize: 16),
              ),
              Text(
                session.phase == CallPhase.connecting
                    ? 'Connecting…'
                    : session.reconnecting
                    ? 'Reconnecting…'
                    : '$count ${count == 1 ? 'person' : 'people'}'
                          '${session.encrypted ? ' · End-to-end encrypted' : ''}',
                style: const TextStyle(fontSize: 12, color: Colors.white60),
              ),
            ],
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: focused != null
                      ? _FocusView(
                          session: session,
                          focused: focused,
                          others: tiles.where((t) => t != focused).toList(),
                        )
                      : _Grid(session: session, tiles: tiles),
                ),
              ),
              _Controls(
                session: session,
                showFlip: isMobile,
                showSpeaker: isMobile,
                onReact: _pickReaction,
                onShareScreen: RoomCall.canShareScreen
                    ? _toggleScreenShare
                    : null,
                onHangUp: _hangUp,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lays tiles out as large squares as fit, centred.
class _Grid extends StatelessWidget {
  final RoomCall session;
  final List<CallTile> tiles;
  const _Grid({required this.session, required this.tiles});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final n = tiles.length;
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        var best = 0.0;
        for (var cols = 1; cols <= n; cols++) {
          final rows = (n / cols).ceil();
          final size = min(
            (w - gap * (cols - 1)) / cols,
            (h - gap * (rows - 1)) / rows,
          );
          best = max(best, size);
        }
        return Center(
          child: SingleChildScrollView(
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final tile in tiles)
                  SizedBox.square(
                    dimension: max(best, 80),
                    child: CallTileView(
                      key: ValueKey(tile.key),
                      session: session,
                      tile: tile,
                      onTap: () => session.setFocus(tile.key),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// One participant fills the view; the rest sit in a strip below (or to
/// the side on wide screens).
class _FocusView extends StatelessWidget {
  final RoomCall session;
  final CallTile focused;
  final List<CallTile> others;
  const _FocusView({
    required this.session,
    required this.focused,
    required this.others,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth > constraints.maxHeight;
        final strip = others.isEmpty
            ? null
            : SizedBox(
                width: wide ? 120 : null,
                height: wide ? null : 120,
                child: ListView.separated(
                  scrollDirection: wide ? Axis.vertical : Axis.horizontal,
                  itemCount: others.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: 8, height: 8),
                  itemBuilder: (context, i) => SizedBox.square(
                    dimension: 112,
                    child: CallTileView(
                      key: ValueKey(others[i].key),
                      session: session,
                      tile: others[i],
                      compact: true,
                      onTap: () => session.setFocus(others[i].key),
                    ),
                  ),
                ),
              );
        final main = CallTileView(
          key: ValueKey('focus-${focused.key}'),
          session: session,
          tile: focused,
          fit: lk.VideoViewFit.contain,
          onTap: () => session.setFocus(null),
        );
        final children = [
          Expanded(child: main),
          if (strip != null) ...[const SizedBox(width: 8, height: 8), strip],
        ];
        return wide ? Row(children: children) : Column(children: children);
      },
    );
  }
}

/// A participant's square: video or avatar, name, mic state, a green
/// border while they speak, and their latest reaction.
class CallTileView extends StatelessWidget {
  final RoomCall session;
  final CallTile tile;
  final VoidCallback onTap;
  final bool compact;
  final lk.VideoViewFit fit;

  const CallTileView({
    required this.session,
    required this.tile,
    required this.onTap,
    this.compact = false,
    this.fit = lk.VideoViewFit.cover,
    super.key,
  });

  Future<void> _showVolume(BuildContext context, String name) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) =>
          _VolumeSheet(session: session, userId: tile.userId, name: name),
    );
  }

  @override
  Widget build(BuildContext context) {
    final room = session.room;
    final user = room.unsafeGetUserFromMemoryOrFallback(tile.userId);
    final person = tile.isLocal ? 'You' : user.calcDisplayname();
    final name = !tile.isScreen
        ? person
        : tile.isLocal
        ? 'Your screen'
        : '$person\'s screen';
    final video = tile.videoTrack;
    final reaction = tile.isScreen ? null : session.reactions[tile.key];
    final volume = session.volumeOf(tile.userId);
    final micOn = tile.isLocal ? session.micEnabled : tile.micOn;

    final quality = tile.quality;
    String? status;
    if (!tile.isLocal) {
      if (tile.participant == null) {
        status = 'Connecting…';
      } else if (!tile.hasKey) {
        status = 'Waiting for encryption keys…';
      }
    }
    if (status == null && quality == lk.ConnectionQuality.lost) {
      status = tile.isLocal
          ? 'Your connection was lost. Reconnecting…'
          : 'Connection lost';
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: tile.isLocal ? null : () => _showVolume(context, person),
        onSecondaryTap: tile.isLocal
            ? null
            : () => _showVolume(context, person),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: _tileBackground,
            borderRadius: BorderRadius.circular(compact ? 10 : 16),
            border: Border.all(
              color: tile.speaking && micOn && !tile.isScreen
                  ? _speakingColor
                  : Colors.transparent,
              width: compact ? 2 : 3,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(compact ? 8 : 13),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (video != null)
                  lk.VideoTrackRenderer(
                    video,
                    key: ValueKey(video.sid ?? video.getCid()),
                    // Never crop a screen; never mirror one either.
                    fit: tile.isScreen ? lk.VideoViewFit.contain : fit,
                    mirrorMode: tile.isScreen
                        ? lk.VideoViewMirrorMode.off
                        : lk.VideoViewMirrorMode.auto,
                  )
                else
                  Center(
                    child: LayoutBuilder(
                      builder: (context, c) => MxcAvatar(
                        client: room.client,
                        mxc: user.avatarUrl,
                        name: user.calcDisplayname(),
                        size: (min(c.maxWidth, c.maxHeight) * 0.35).clamp(
                          24,
                          160,
                        ),
                      ),
                    ),
                  ),
                if (status != null)
                  Positioned(
                    top: 8,
                    left: 8,
                    right: 8,
                    child: Text(
                      status,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ),
                if (reaction != null)
                  Center(child: _ReactionBurst(emoji: reaction.emoji)),
                if (!tile.isScreen && quality != lk.ConnectionQuality.unknown)
                  Positioned(
                    top: compact ? 4 : 6,
                    left: compact ? 4 : 6,
                    child: ConnectionQualityBadge(
                      quality: quality,
                      who: tile.isLocal ? 'Your' : "$person's",
                      compact: compact,
                    ),
                  ),
                Positioned(
                  left: 6,
                  bottom: 6,
                  right: 6,
                  child: Row(
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (tile.isScreen) ...[
                                const Icon(
                                  Icons.screen_share,
                                  size: 14,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 4),
                              ] else if (!micOn) ...[
                                const Icon(
                                  Icons.mic_off,
                                  size: 14,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 4),
                              ],
                              if (!tile.isLocal &&
                                  !tile.isScreen &&
                                  volume < 1) ...[
                                Icon(
                                  volume == 0
                                      ? Icons.volume_off
                                      : Icons.volume_down,
                                  size: 14,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Flexible(
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: compact ? 11 : 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!tile.isLocal && !compact && !tile.isScreen)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: IconButton(
                      tooltip: 'Volume for $person',
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black38,
                      ),
                      icon: const Icon(
                        Icons.volume_up,
                        size: 18,
                        color: Colors.white,
                      ),
                      onPressed: () => _showVolume(context, person),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pops a reaction in and floats it up while it shows.
class _ReactionBurst extends StatelessWidget {
  final String emoji;
  const _ReactionBurst({required this.emoji});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      key: ValueKey(emoji),
      tween: Tween(begin: 0, end: 1),
      duration: RoomCall.reactionDuration,
      builder: (context, t, child) {
        final scale = t < 0.15 ? t / 0.15 : 1.0;
        final opacity = t > 0.8 ? (1 - t) / 0.2 : 1.0;
        return Opacity(
          opacity: opacity.clamp(0, 1),
          child: Transform.translate(
            offset: Offset(0, -40 * t),
            child: Transform.scale(scale: 0.5 + scale * 0.5, child: child),
          ),
        );
      },
      child: Text(emoji, style: const TextStyle(fontSize: 64)),
    );
  }
}

class _VolumeSheet extends StatefulWidget {
  final RoomCall session;
  final String userId;
  final String name;
  const _VolumeSheet({
    required this.session,
    required this.userId,
    required this.name,
  });

  @override
  State<_VolumeSheet> createState() => _VolumeSheetState();
}

class _VolumeSheetState extends State<_VolumeSheet> {
  late double _value = widget.session.volumeOf(widget.userId);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Volume for ${widget.name}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Only changes how loud they are for you.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                IconButton(
                  tooltip: _value == 0 ? 'Unmute' : 'Mute for me',
                  icon: Icon(_value == 0 ? Icons.volume_off : Icons.volume_up),
                  onPressed: () {
                    setState(() => _value = _value == 0 ? 1 : 0);
                    widget.session.setVolume(widget.userId, _value);
                  },
                ),
                Expanded(
                  child: Slider(
                    value: _value,
                    divisions: 20,
                    label: '${(_value * 100).round()}%',
                    onChanged: (v) {
                      setState(() => _value = v);
                      widget.session.setVolume(widget.userId, v);
                    },
                  ),
                ),
                SizedBox(
                  width: 44,
                  child: Text(
                    '${(_value * 100).round()}%',
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Signal bars on a tile showing how stable someone's connection is, as
/// the call server measures it. Coloured so a bad one stands out.
class ConnectionQualityBadge extends StatelessWidget {
  final lk.ConnectionQuality quality;

  /// "Your" or "Ann's", for the tooltip.
  final String who;
  final bool compact;

  const ConnectionQualityBadge({
    required this.quality,
    required this.who,
    this.compact = false,
    super.key,
  });

  static (IconData, Color, String) describe(lk.ConnectionQuality q) =>
      switch (q) {
        lk.ConnectionQuality.excellent => (
          Icons.signal_cellular_alt,
          const Color(0xFF3BA55C),
          'excellent',
        ),
        lk.ConnectionQuality.good => (
          Icons.signal_cellular_alt_2_bar,
          const Color(0xFFF0B232),
          'good, a little unstable',
        ),
        lk.ConnectionQuality.poor => (
          Icons.signal_cellular_alt_1_bar,
          const Color(0xFFF23F43),
          'poor, expect lag or dropouts',
        ),
        lk.ConnectionQuality.lost => (
          Icons.signal_cellular_connected_no_internet_0_bar,
          const Color(0xFFF23F43),
          'lost',
        ),
        lk.ConnectionQuality.unknown => (
          Icons.signal_cellular_null,
          Colors.white54,
          'unknown',
        ),
      };

  @override
  Widget build(BuildContext context) {
    final (icon, color, label) = describe(quality);
    return Tooltip(
      message: '$who connection: $label',
      child: Container(
        padding: EdgeInsets.all(compact ? 2 : 3),
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Semantics(
          label: '$who connection: $label',
          child: quality == lk.ConnectionQuality.lost
              ? Icon(icon, size: compact ? 12 : 16, color: color)
              : _Bars(
                  lit: switch (quality) {
                    lk.ConnectionQuality.excellent => 3,
                    lk.ConnectionQuality.good => 2,
                    lk.ConnectionQuality.poor => 1,
                    _ => 0,
                  },
                  color: color,
                  size: compact ? 12 : 16,
                ),
        ),
      ),
    );
  }
}

/// Three signal bars, [lit] of them coloured, the rest dim.
class _Bars extends StatelessWidget {
  final int lit;
  final Color color;
  final double size;
  const _Bars({required this.lit, required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    final w = size / 5;
    return SizedBox.square(
      dimension: size,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) SizedBox(width: w / 2),
            Container(
              width: w,
              height: size * (0.4 + 0.3 * i),
              decoration: BoxDecoration(
                color: i < lit ? color : Colors.white24,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  final RoomCall session;
  final bool showFlip;
  final bool showSpeaker;
  final VoidCallback onReact;
  final VoidCallback? onShareScreen;
  final VoidCallback onHangUp;

  const _Controls({
    required this.session,
    required this.showFlip,
    required this.showSpeaker,
    required this.onReact,
    required this.onShareScreen,
    required this.onHangUp,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 16,
        runSpacing: 8,
        children: [
          CallToggleButton(
            on: session.micEnabled,
            onIcon: Icons.mic,
            offIcon: Icons.mic_off,
            label: session.micEnabled ? 'Mute' : 'Unmute',
            onPressed: () => session.setMic(!session.micEnabled),
          ),
          CallToggleButton(
            on: session.cameraEnabled,
            onIcon: Icons.videocam,
            offIcon: Icons.videocam_off,
            label: session.cameraEnabled ? 'Turn camera off' : 'Turn camera on',
            onPressed: () => session.setCamera(!session.cameraEnabled),
          ),
          if (showSpeaker)
            CallToggleButton(
              on: true,
              onIcon: session.speakerOn ? Icons.volume_up : Icons.phone_in_talk,
              offIcon: Icons.phone_in_talk,
              label: session.speakerOn
                  ? 'Speaker on (tap for earpiece)'
                  : 'Earpiece (tap for speaker)',
              onPressed: () => session.setSpeakerphone(!session.speakerOn),
            ),
          if (showFlip && session.cameraEnabled)
            CallToggleButton(
              on: true,
              onIcon: Icons.cameraswitch,
              offIcon: Icons.cameraswitch,
              label: 'Switch camera',
              onPressed: session.flipCamera,
            ),
          if (onShareScreen != null)
            CallToggleButton(
              // Highlighted (the "off" look) while sharing, so it stands out.
              on: !session.screenSharing,
              onIcon: Icons.screen_share_outlined,
              offIcon: Icons.stop_screen_share_outlined,
              label: session.screenSharing
                  ? 'Stop sharing your screen'
                  : 'Share your screen',
              onPressed: onShareScreen!,
            ),
          CallToggleButton(
            on: true,
            onIcon: Icons.add_reaction_outlined,
            offIcon: Icons.add_reaction_outlined,
            label: 'React',
            onPressed: onReact,
          ),
          Tooltip(
            message: 'Leave',
            child: Material(
              color: const Color(0xFFDA373C),
              shape: const StadiumBorder(),
              child: InkWell(
                mouseCursor: clickCursor,
                customBorder: const StadiumBorder(),
                onTap: onHangUp,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                  child: Icon(Icons.call_end, color: Colors.white),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
