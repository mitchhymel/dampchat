import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';

import '../pages/room_page.dart';
import '../settings/call_settings.dart';
import '../widgets/mxc_avatar.dart';
import 'call_dock.dart';
import 'call_prejoin_page.dart' show CallToggleButton;
import 'room_call.dart';
import 'rtc_membership.dart';
import '../widgets/hover_ink.dart';

const callBackground = Color(0xFF111214);

/// Raised hands stand out in amber.
const handColor = Color(0xFFF0B232);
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

  /// The room's chat beside the full-screen call; remembered while the app
  /// runs.
  static bool _chatOpen = false;

  /// Windows at least this wide can show the chat beside the call.
  static const _chatMinWidth = 800.0;
  static const _chatWidth = 400.0;

  @override
  void initState() {
    super.initState();
    // Opening the full call screen takes the call out of the side panel
    // (after this frame: the home page rebuilds when it changes).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      CallDock.docked.value = false;
    });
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

  /// Moves the call into a panel beside the chat (wide windows).
  void _dock() {
    CallDock.docked.value = true;
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final focused = session.tiles
        .where((t) => t.key == session.focusedKey)
        .firstOrNull;
    final count = session.members.map((m) => m.userId).toSet().length;
    final width = MediaQuery.sizeOf(context).width;
    final canDock = width >= CallDock.minWindowWidth;
    final canChat = width >= _chatMinWidth;
    final showChat = canChat && _chatOpen;

    return PopScope(
      // Back leaves focus first, then minimises the call (it keeps going;
      // the room shows a banner to come back).
      canPop: focused == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && focused != null) session.setFocus(null);
      },
      child: Scaffold(
        backgroundColor: callBackground,
        appBar: AppBar(
          backgroundColor: callBackground,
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
          actions: [
            RaisedHandsButton(session: session),
            if (canChat)
              IconButton(
                tooltip: showChat
                    ? 'Hide the chat'
                    : 'Show the chat beside the call',
                isSelected: showChat,
                icon: const Icon(Icons.chat_outlined),
                selectedIcon: const Icon(Icons.chat),
                onPressed: () => setState(() => _chatOpen = !_chatOpen),
              ),
            if (canDock)
              IconButton(
                tooltip: 'Move to side panel (see the chat too)',
                icon: const Icon(Icons.view_sidebar_outlined),
                onPressed: _dock,
              ),
            const SizedBox(width: 8),
          ],
        ),
        body: Row(
          children: [
            Expanded(
              child: SafeArea(child: CallView(session: session)),
            ),
            if (showChat) ...[
              const VerticalDivider(width: 1, color: Colors.white12),
              SizedBox(
                width: _chatWidth,
                child: RoomView(
                  key: ValueKey('call-chat-${session.room.id}'),
                  room: session.room,
                  // Left the room from its menu: the call ends anyway.
                  onLeft: () => setState(() => _chatOpen = false),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The call itself: tiles and controls. Fills the call screen, or the
/// side panel when docked ([compact]).
class CallView extends StatefulWidget {
  final RoomCall session;
  final bool compact;
  const CallView({required this.session, this.compact = false, super.key});

  @override
  State<CallView> createState() => _CallViewState();
}

class _CallViewState extends State<CallView> {
  RoomCall get session => widget.session;

  @override
  void initState() {
    super.initState();
    session.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(CallView old) {
    super.didUpdateWidget(old);
    if (old.session != session) {
      old.session.removeListener(_onChanged);
      session.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    session.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted && session.phase != CallPhase.ended) setState(() {});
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
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: EdgeInsets.all(widget.compact ? 6 : 8),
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
          compact: widget.compact,
          showFlip: isMobile,
          showSpeaker: isMobile,
          onReact: _pickReaction,
          onShareScreen: RoomCall.canShareScreen ? _toggleScreenShare : null,
          onSettings: () => showCallSettings(context),
          onHangUp: _hangUp,
        ),
      ],
    );
  }
}

/// Opens the Voice & video settings over the call: a dialog on wide
/// windows, a sheet on phones. Changes apply to the call right away.
Future<void> showCallSettings(BuildContext context) {
  if (MediaQuery.sizeOf(context).width >= 600) {
    return showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 520,
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: const CallSettings(inCallSheet: true),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    clipBehavior: Clip.antiAlias,
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: const CallSettings(inCallSheet: true),
    ),
  );
}

/// "✋ 2" in the call's header while hands are up; opens the queue.
class RaisedHandsButton extends StatelessWidget {
  final RoomCall session;
  const RaisedHandsButton({required this.session, super.key});

  @override
  Widget build(BuildContext context) {
    final count = session.handQueue.length;
    if (count == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Tooltip(
        message: '$count raised ${count == 1 ? 'hand' : 'hands'}',
        child: ActionChip(
          avatar: const Icon(Icons.back_hand, size: 16, color: Colors.black),
          label: Text('$count'),
          labelStyle: const TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.w600,
          ),
          backgroundColor: handColor,
          side: BorderSide.none,
          mouseCursor: clickCursor,
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            builder: (_) => _HandsSheet(session: session),
          ),
        ),
      ),
    );
  }
}

/// Everyone with a raised hand, in the order they raised it.
class _HandsSheet extends StatelessWidget {
  final RoomCall session;
  const _HandsSheet({required this.session});

  String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inSeconds < 60) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    return '${d.inHours} h ${d.inMinutes % 60} min ago';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final queue = session.handQueue;
        final room = session.room;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                child: Text(
                  'Raised hands',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'In the order they were raised.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (queue.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 24),
                  child: Text('No hands are up.'),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final (i, key) in queue.indexed)
                      Builder(
                        builder: (context) {
                          final hand = session.raisedHands[key]!;
                          final userId = session.members
                              .firstWhere((m) => m.key == key)
                              .userId;
                          final user = room.unsafeGetUserFromMemoryOrFallback(
                            userId,
                          );
                          final mine = key == session.ownKey;
                          final canLower = mine || session.canLowerOthersHands;
                          return ListTile(
                            leading: SizedBox(
                              width: 72,
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 24,
                                    child: Text(
                                      '${i + 1}',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  MxcAvatar(
                                    client: room.client,
                                    mxc: user.avatarUrl,
                                    name: user.calcDisplayname(),
                                    size: 36,
                                  ),
                                ],
                              ),
                            ),
                            title: Text(mine ? 'You' : user.calcDisplayname()),
                            subtitle: Text('Raised ${_ago(hand.time)}'),
                            trailing: canLower
                                ? TextButton(
                                    onPressed: () => session
                                        .lowerHand(key)
                                        .catchError((Object e) {
                                          if (!context.mounted) return;
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                "Couldn't lower the hand: $e",
                                              ),
                                            ),
                                          );
                                        }),
                                    child: Text(mine ? 'Lower yours' : 'Lower'),
                                  )
                                : null,
                          );
                        },
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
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
    final hand = tile.isScreen ? null : session.handPosition(tile.key);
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
                    child: GestureDetector(
                      onTap: () => showConnectionDetails(
                        context,
                        session: session,
                        tileKey: tile.key,
                      ),
                      child: ConnectionQualityBadge(
                        quality: quality,
                        who: tile.isLocal ? 'Your' : "$person's",
                        compact: compact,
                      ),
                    ),
                  ),
                if (hand != null)
                  Positioned(
                    right: compact ? 4 : 6,
                    bottom: compact ? 4 : 6,
                    child: _HandBadge(
                      position: hand,
                      compact: compact,
                      who: tile.isLocal ? 'You' : person,
                    ),
                  ),
                Positioned(
                  left: 6,
                  bottom: 6,
                  right: hand != null ? (compact ? 48 : 60) : 6,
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

/// A raised hand on a tile with its place in the queue.
class _HandBadge extends StatelessWidget {
  final int position;
  final bool compact;
  final String who;
  const _HandBadge({
    required this.position,
    required this.compact,
    required this.who,
  });

  @override
  Widget build(BuildContext context) {
    final label = who == 'You'
        ? 'Your hand is up (number $position)'
        : '$who raised their hand (number $position)';
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 5 : 8,
            vertical: compact ? 2 : 4,
          ),
          decoration: BoxDecoration(
            color: handColor,
            borderRadius: BorderRadius.circular(compact ? 6 : 8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.back_hand,
                size: compact ? 12 : 16,
                color: Colors.black,
              ),
              SizedBox(width: compact ? 2 : 4),
              Text(
                '$position',
                style: TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.w700,
                  fontSize: compact ? 11 : 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows how someone's connection is doing, with the numbers behind it.
Future<void> showConnectionDetails(
  BuildContext context, {
  required RoomCall session,
  required String tileKey,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _ConnectionSheet(session: session, tileKey: tileKey),
);

class _ConnectionSheet extends StatelessWidget {
  final RoomCall session;
  final String tileKey;
  const _ConnectionSheet({required this.session, required this.tileKey});

  static String _ms(double? v) => v == null ? '–' : '${v.round()} ms';
  static String _pct(double? v) =>
      v == null ? '–' : '${(v * 100).toStringAsFixed(v < 0.1 ? 1 : 0)}%';
  static String _rate(double? kbps) {
    if (kbps == null) return '–';
    if (kbps >= 1000) return '${(kbps / 1000).toStringAsFixed(1)} Mbps';
    return '${kbps.round()} kbps';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final tile = session.tiles.where((t) => t.key == tileKey).firstOrNull;
        if (tile == null) {
          return const SafeArea(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('They left the call.'),
            ),
          );
        }
        final theme = Theme.of(context);
        final user = session.room.unsafeGetUserFromMemoryOrFallback(
          tile.userId,
        );
        final name = tile.isLocal ? 'Your' : "${user.calcDisplayname()}'s";
        final server =
            tile.participant?.connectionQuality ?? lk.ConnectionQuality.unknown;
        final report = tile.report;
        final receiving = tile.receiving;
        final (_, color, label) = ConnectionQualityBadge.describe(tile.quality);
        Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(child: Text(k)),
              Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
        );
        Widget header(String text, [String? hint]) => Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                text,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (hint != null) Text(hint, style: theme.textTheme.bodySmall),
            ],
          ),
        );
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ConnectionQualityBadge(quality: tile.quality, who: name),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '$name connection',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  label[0].toUpperCase() + label.substring(1),
                  style: TextStyle(color: color, fontWeight: FontWeight.w600),
                ),
                header(
                  'Call server rating',
                  'How the call server (LiveKit) rates this connection.',
                ),
                row(
                  'Rating',
                  server == lk.ConnectionQuality.unknown
                      ? (report != null && !tile.isLocal
                            ? report.quality.name
                            : 'not reported yet')
                      : server.name,
                ),
                if (report != null) ...[
                  header(
                    tile.isLocal
                        ? 'Measured on this device'
                        : 'Measured by their app',
                    tile.isLocal
                        ? 'Shared with others in the call who use dampchat.'
                        : null,
                  ),
                  row('Round trip to the call server', _ms(report.rttMs)),
                  row('Packets lost sending', _pct(report.upLoss)),
                  row('Packets lost receiving', _pct(report.downLoss)),
                  row('Jitter', _ms(report.jitterMs)),
                  row('Upload', _rate(report.upKbps)),
                  row('Download', _rate(report.downKbps)),
                ],
                if (!tile.isLocal && receiving != null) ...[
                  header(
                    'Their audio and video reaching you',
                    'Measured on this device.',
                  ),
                  row('Packets lost', _pct(receiving.loss)),
                  row('Jitter', _ms(receiving.jitterMs)),
                  row('Bitrate', _rate(receiving.kbps)),
                ],
                if (!tile.isLocal && report == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      "Their app doesn't share its own numbers (only "
                      'dampchat does), so this shows the call server\'s '
                      'rating and how their media reaches you.',
                      style: theme.textTheme.bodySmall,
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
  final bool compact;
  final bool showFlip;
  final bool showSpeaker;
  final VoidCallback onReact;
  final VoidCallback? onShareScreen;
  final VoidCallback onSettings;
  final VoidCallback onHangUp;

  const _Controls({
    required this.session,
    required this.compact,
    required this.showFlip,
    required this.showSpeaker,
    required this.onReact,
    required this.onShareScreen,
    required this.onSettings,
    required this.onHangUp,
  });

  @override
  Widget build(BuildContext context) {
    final hand = CallToggleButton(
      // Highlighted (the "off" look) while up, so it stands out.
      on: !session.handRaised,
      onIcon: Icons.back_hand_outlined,
      offIcon: Icons.back_hand,
      label: session.handRaised ? 'Lower your hand' : 'Raise your hand',
      onPressed: session.toggleHand,
    );
    final share = onShareScreen == null
        ? null
        : CallToggleButton(
            on: !session.screenSharing,
            onIcon: Icons.screen_share_outlined,
            offIcon: Icons.stop_screen_share_outlined,
            label: session.screenSharing
                ? 'Stop sharing your screen'
                : 'Share your screen',
            onPressed: onShareScreen!,
          );
    final leave = Tooltip(
      message: 'Leave',
      child: Material(
        color: const Color(0xFFDA373C),
        shape: const StadiumBorder(),
        child: InkWell(
          mouseCursor: clickCursor,
          customBorder: const StadiumBorder(),
          onTap: onHangUp,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 16 : 22,
              vertical: 14,
            ),
            child: const Icon(Icons.call_end, color: Colors.white),
          ),
        ),
      ),
    );
    return Padding(
      padding: compact
          ? const EdgeInsets.fromLTRB(8, 4, 8, 10)
          : const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: compact ? 8 : 16,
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
          hand,
          if (!compact) ...[
            ?share,
            CallToggleButton(
              on: true,
              onIcon: Icons.add_reaction_outlined,
              offIcon: Icons.add_reaction_outlined,
              label: 'React',
              onPressed: onReact,
            ),
            CallToggleButton(
              on: true,
              onIcon: Icons.settings_outlined,
              offIcon: Icons.settings_outlined,
              label: 'Voice & video settings',
              onPressed: onSettings,
            ),
          ] else
            _MoreButton(
              sharing: session.screenSharing,
              onShareScreen: onShareScreen,
              onReact: onReact,
              onSettings: onSettings,
            ),
          leave,
        ],
      ),
    );
  }
}

/// The docked call's "more" button: screen sharing, reactions, settings.
class _MoreButton extends StatelessWidget {
  final bool sharing;
  final VoidCallback? onShareScreen;
  final VoidCallback onReact;
  final VoidCallback onSettings;

  const _MoreButton({
    required this.sharing,
    required this.onShareScreen,
    required this.onReact,
    required this.onSettings,
  });

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      builder: (context, controller, _) => CallToggleButton(
        // Highlighted while sharing, so it's clear something is on.
        on: !sharing,
        onIcon: Icons.more_horiz,
        offIcon: Icons.more_horiz,
        label: 'More',
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
      menuChildren: [
        if (onShareScreen != null)
          MenuItemButton(
            leadingIcon: Icon(
              sharing
                  ? Icons.stop_screen_share_outlined
                  : Icons.screen_share_outlined,
            ),
            onPressed: onShareScreen,
            child: Text(
              sharing ? 'Stop sharing your screen' : 'Share your screen',
            ),
          ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.add_reaction_outlined),
          onPressed: onReact,
          child: const Text('React'),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.settings_outlined),
          onPressed: onSettings,
          child: const Text('Voice & video settings'),
        ),
      ],
    );
  }
}
