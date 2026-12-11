import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../home/room_list_panel.dart';
import '../rooms/member_colors.dart';
import '../theme/dampchat_theme.dart';
import 'appearance_settings.dart';

/// A small made-up conversation drawn the way the room shows messages with
/// the current Settings › Appearance choices: Flat or Cards, card width,
/// card tint, corner roundness, avatar shape, text size and colors. It
/// follows those settings live, so a change can be judged as it's made.
///
/// It mimics MessageRow's layout rather than using it, since a real row
/// needs a room, a timeline and events.
class MessageStylePreview extends StatelessWidget {
  /// Also draw the composer under the messages (its corners follow the
  /// corner roundness setting).
  final bool showComposer;

  const MessageStylePreview({this.showComposer = true, super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppearancePrefs.messageListStyle,
        AppearancePrefs.cardWidth,
        AppearancePrefs.tintCards,
      ]),
      builder: (context, _) {
        final c = DampColors.of(context);
        final style = DampStyle.of(context);
        final cards =
            AppearancePrefs.messageListStyle.value == MessageListStyle.cards;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Semantics(
            label: 'Preview of how messages look',
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    color: c.chat,
                    borderRadius: BorderRadius.circular(style.scaled(12)),
                    border: Border.all(color: c.divider),
                  ),
                  clipBehavior: Clip.antiAlias,
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final m in _messages)
                        cards
                            ? _CardMessage(
                                message: m,
                                width: AppearancePrefs.cardWidth.value,
                                tint: AppearancePrefs.tintCards.value,
                              )
                            : _FlatMessage(message: m),
                      const SizedBox(height: 10),
                      if (showComposer) const _Composer(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Sample {
  final String name;
  final String time;
  final String text;
  final bool own;
  final bool startsGroup;

  /// A member color a space gave this person, if any.
  final Color? color;

  const _Sample(
    this.name,
    this.text, {
    this.time = 'Today at 9:41 AM',
    this.own = false,
    this.startsGroup = true,
    this.color,
  });
}

const _messages = [
  _Sample(
    'Sam',
    'Are we still on for Saturday?',
    time: 'Today at 9:38 AM',
    color: Color(0xFF26A69A),
  ),
  _Sample(
    'Sam',
    'I can bring snacks 🍿',
    startsGroup: false,
    color: Color(0xFF26A69A),
  ),
  _Sample('You', 'Yes! See you at 2', own: true),
];

/// The preview's avatar: a coloured initial in the avatar shape setting.
class _Avatar extends StatelessWidget {
  final String name;
  final double size;

  const _Avatar(this.name, this.size);

  @override
  Widget build(BuildContext context) {
    final radius = switch (DampStyle.of(context).avatarShape) {
      AvatarShape.circle => size / 2,
      AvatarShape.rounded => size * 0.25,
      AvatarShape.square => size * 0.08,
    };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: DampColors.avatarColor(name),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Text(
        name.characters.first.toUpperCase(),
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
          fontSize: size * 0.42,
        ),
      ),
    );
  }
}

Color _nameColor(BuildContext context, _Sample m) => m.color == null
    ? DampColors.avatarColor(m.name)
    : readableOn(m.color!, DampColors.of(context).chat);

Widget _header(BuildContext context, _Sample m, {bool mirror = false}) {
  final c = DampColors.of(context);
  final name = Text(
    m.name,
    style: TextStyle(
      color: _nameColor(context, m),
      fontWeight: FontWeight.w600,
      fontSize: 15,
    ),
  );
  final time = Text(m.time, style: TextStyle(color: c.muted, fontSize: 12));
  return Row(
    mainAxisAlignment: mirror ? MainAxisAlignment.end : MainAxisAlignment.start,
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: mirror
        ? [time, const SizedBox(width: 8), name]
        : [name, const SizedBox(width: 8), time],
  );
}

class _FlatMessage extends StatelessWidget {
  final _Sample message;

  const _FlatMessage({required this.message});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final m = message;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, m.startsGroup ? 12 : 1, 16, 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: m.startsGroup
                ? Align(
                    alignment: Alignment.topLeft,
                    child: _Avatar(m.name, 40),
                  )
                : null,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (m.startsGroup)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: _header(context, m),
                  ),
                Text(m.text, style: TextStyle(color: c.text, fontSize: 15)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Matches MessageRow's card layout: a 36px avatar overlapping the first
/// card's corner, name and time beside it, own messages on the right.
class _CardMessage extends StatelessWidget {
  final _Sample message;
  final double width;
  final bool tint;

  const _CardMessage({
    required this.message,
    required this.width,
    required this.tint,
  });

  static const _avatar = 36.0;
  static const _overlap = 5.0;
  static const _ring = 2.0;

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final m = message;
    final own = m.own;
    final side = own ? Alignment.centerRight : Alignment.centerLeft;
    final plain = c.card;
    final fill = tint && m.color != null
        ? tintedCardFill(plain, m.color!, c.text, c.muted)
        : plain;
    final edge = Color.lerp(fill, c.muted, 0.25)!;
    final card = Container(
      padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(DampStyle.of(context).scaled(10)),
        border: Border.all(color: edge.withValues(alpha: 0.6)),
      ),
      child: Text(m.text, style: TextStyle(color: c.text, fontSize: 15)),
    );
    Widget body = card;
    if (m.startsGroup) {
      body = Stack(
        clipBehavior: Clip.none,
        children: [
          Column(
            crossAxisAlignment: own
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: _avatar - _overlap,
                child: Padding(
                  padding: own
                      ? const EdgeInsets.only(right: _avatar + 8)
                      : const EdgeInsets.only(left: _avatar + 8),
                  child: Align(
                    alignment: side,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: _header(context, m, mirror: own),
                    ),
                  ),
                ),
              ),
              card,
            ],
          ),
          Positioned(
            left: own ? null : -_ring,
            right: own ? -_ring : null,
            top: -_ring,
            child: Container(
              padding: const EdgeInsets.all(_ring),
              decoration: BoxDecoration(color: c.chat, shape: BoxShape.circle),
              child: _Avatar(m.name, _avatar),
            ),
          ),
        ],
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(16, m.startsGroup ? 12 : 2, 16, 2),
      child: Align(
        alignment: side,
        child: FractionallySizedBox(widthFactor: width, child: body),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer();

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: c.input,
          borderRadius: BorderRadius.circular(DampStyle.of(context).scaled(10)),
        ),
        child: Row(
          children: [
            Icon(Icons.add_circle_outline, color: c.muted, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Message',
                style: TextStyle(color: c.muted, fontSize: 15),
              ),
            ),
            Icon(Icons.emoji_emotions_outlined, color: c.muted, size: 20),
          ],
        ),
      ),
    );
  }
}

/// The first few rooms of the user's room list, drawn with the real room
/// rows at the spacing setting, so the slider shows what it does.
class RoomListSpacingPreview extends StatelessWidget {
  final Client client;

  const RoomListSpacingPreview({required this.client, super.key});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final rooms = RoomListPanel.sortedRooms(client, null).take(3).toList();
    if (rooms.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Semantics(
        label: 'Preview of the room list',
        child: ExcludeSemantics(
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                color: c.sidebar,
                borderRadius: BorderRadius.circular(
                  DampStyle.of(context).scaled(12),
                ),
                border: Border.all(color: c.divider),
              ),
              clipBehavior: Clip.antiAlias,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ValueListenableBuilder<double>(
                valueListenable: AppearancePrefs.roomListSpacing,
                builder: (context, spacing, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final room in rooms)
                      RoomTile(
                        room: room,
                        spacing: RoomListSpacing(spacing),
                        selected: false,
                        onTap: () {},
                        onLongPress: () {},
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
