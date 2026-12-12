import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../desktop/background_pause.dart';
import '../settings/privacy_settings.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';

/// Tells the room the user is typing while [controller] has text, unless
/// they turned typing indicators off (Settings › Privacy). Stops after a
/// few idle seconds, when the text is cleared (sent) and on [dispose].
class TypingSender {
  final Room room;
  final TextEditingController controller;

  /// How long a "typing" notice lasts on the server, and how often it's
  /// renewed while the user keeps typing.
  static const _serverTimeout = Duration(seconds: 30);
  static const _renewAfter = Duration(seconds: 20);
  static const _idle = Duration(seconds: 5);

  bool _typing = false;
  DateTime _sentAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _idleTimer;
  String _lastText;

  TypingSender({required this.room, required this.controller})
    : _lastText = controller.text {
    controller.addListener(_onChanged);
  }

  void _onChanged() {
    final text = controller.text;
    if (text == _lastText) return; // Only the cursor moved.
    _lastText = text;
    if (text.trim().isEmpty || !PrivacyPrefs.of(room.client).typing) {
      stop();
      return;
    }
    _idleTimer?.cancel();
    _idleTimer = Timer(_idle, stop);
    final now = DateTime.now();
    if (!_typing || now.difference(_sentAt) > _renewAfter) {
      _typing = true;
      _sentAt = now;
      _send(true);
    }
  }

  /// [text] is about to be put in the composer by the app (a restored
  /// draft), not typed: don't tell the room.
  void expectText(String text) => _lastText = text;

  void stop() {
    _idleTimer?.cancel();
    if (!_typing) return;
    _typing = false;
    _send(false);
  }

  void _send(bool typing) {
    final client = room.client;
    final userId = client.userID;
    if (userId == null) return;
    client
        .setTyping(
          userId,
          room.id,
          typing,
          timeout: typing ? _serverTimeout.inMilliseconds : null,
        )
        .catchError((Object e) => Logs().v('Could not send typing', e));
  }

  void dispose() {
    controller.removeListener(_onChanged);
    stop();
  }
}

/// "Alice is typing…" above the composer, with the typers' avatars and
/// bouncing dots. Takes no space when nobody is typing.
class TypingIndicator extends StatelessWidget {
  final Room room;

  const TypingIndicator({required this.room, super.key});

  static String describe(List<User> users) {
    String n(User u) => u.calcDisplayname();
    return switch (users.length) {
      1 => '${n(users[0])} is typing',
      2 => '${n(users[0])} and ${n(users[1])} are typing',
      3 => '${n(users[0])}, ${n(users[1])} and ${n(users[2])} are typing',
      _ =>
        '${n(users[0])}, ${n(users[1])} and ${users.length - 2} others '
            'are typing',
    };
  }

  @override
  Widget build(BuildContext context) {
    // Typing arrives as an ephemeral event in sync, not in the timeline.
    return StreamBuilder(
      stream: room.client.onSync.stream.where(
        (s) =>
            s.rooms?.join?[room.id]?.ephemeral?.any(
              (e) => e.type == 'm.typing',
            ) ??
            false,
      ),
      builder: (context, _) {
        final me = room.client.userID;
        final users = room.typingUsers.where((u) => u.id != me).toList();
        // The line's space is always reserved (an invisible copy of it sits
        // underneath), so messages above never shift when someone starts or
        // stops typing. The copy uses the same text style, so the slot grows
        // with the user's text size.
        return Stack(
          children: [
            const _TypingPlaceholder(),
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 150),
                child: users.isEmpty
                    ? const SizedBox.shrink()
                    : _TypingLine(client: room.client, users: users),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Shared look of the typing line, so the placeholder and the real line are
/// always the same height.
const _linePadding = EdgeInsets.fromLTRB(16, 2, 16, 2);
const _avatarSize = 16.0;
const _lineFontSize = 12.5;

/// Invisible stand-in that holds the typing line's height.
class _TypingPlaceholder extends StatelessWidget {
  const _TypingPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const ExcludeSemantics(
      child: Opacity(
        opacity: 0,
        child: Padding(
          padding: _linePadding,
          child: Row(
            children: [
              SizedBox(width: _avatarSize, height: _avatarSize),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: 'Someone is typing',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  maxLines: 1,
                  style: TextStyle(fontSize: _lineFontSize),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TypingLine extends StatelessWidget {
  final Client client;
  final List<User> users;

  const _TypingLine({required this.client, required this.users});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final avatars = users.take(3).toList();
    return Padding(
      padding: _linePadding,
      child: Row(
        children: [
          for (final u in avatars)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: MxcAvatar(
                client: client,
                mxc: u.avatarUrl,
                name: u.calcDisplayname(),
                size: _avatarSize,
              ),
            ),
          const SizedBox(width: 4),
          // The dots stop bouncing while the window is in the background.
          PauseInBackground(child: _BouncingDots(color: c.muted)),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: TypingIndicator.describe(users),
                    style: TextStyle(
                      color: c.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const TextSpan(text: '…'),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.muted, fontSize: _lineFontSize),
            ),
          ),
        ],
      ),
    );
  }
}

class _BouncingDots extends StatefulWidget {
  final Color color;

  const _BouncingDots({required this.color});

  @override
  State<_BouncingDots> createState() => _BouncingDotsState();
}

class _BouncingDotsState extends State<_BouncingDots>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++)
            Transform.translate(
              offset: Offset(0, _lift(i)),
              child: Container(
                width: 5,
                height: 5,
                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Each dot hops in turn, then rests.
  double _lift(int i) {
    final t = (_controller.value - i * 0.15) % 1.0;
    if (t > 0.4) return 0;
    return -3 * math.sin(t / 0.4 * math.pi);
  }
}
