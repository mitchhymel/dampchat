import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'spaces.dart';

/// The far-left column: Home (direct messages and loose rooms), then one
/// round icon per top-level space, then a button to start or join a chat.
class SpaceRail extends StatelessWidget {
  final Client client;

  /// Null means Home is selected.
  final String? selectedSpaceId;
  final ValueChanged<String?> onSelect;
  final VoidCallback onAdd;

  const SpaceRail({
    required this.client,
    required this.selectedSpaceId,
    required this.onSelect,
    required this.onAdd,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final spaces = client.topLevelSpaces;
    final inSpaces = client.roomIdsInSpaces;
    final homeUnread = client.rooms.any(
      (r) => !r.isSpace && !inSpaces.contains(r.id) && r.isUnreadOrInvited,
    );
    final homeBadge = client.rooms
        .where((r) => !r.isSpace && r.isDirectChat)
        .fold<int>(0, (sum, r) => sum + r.notificationCount);

    return Container(
      width: 72,
      color: c.rail,
      child: SafeArea(
        right: false,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            _RailItem(
              tooltip: 'Home',
              selected: selectedSpaceId == null,
              unread: homeUnread,
              badge: homeBadge,
              onTap: () => onSelect(null),
              builder: (active) => Container(
                color: active ? c.accent : c.input,
                alignment: Alignment.center,
                child: Icon(
                  Icons.water_drop,
                  color: active ? c.onAccent : c.accent,
                  size: 26,
                ),
              ),
            ),
            Center(
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 8),
                width: 32,
                height: 2,
                decoration: BoxDecoration(
                  color: c.selected,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
            for (final space in spaces)
              Builder(
                builder: (context) {
                  final unread = client.spaceUnread(space);
                  final name = space.getLocalizedDisplayname();
                  return _RailItem(
                    tooltip: name,
                    selected: selectedSpaceId == space.id,
                    unread: unread.unread,
                    badge: unread.highlights,
                    onTap: () => onSelect(space.id),
                    builder: (_) => MxcAvatar(
                      client: client,
                      mxc: space.avatar,
                      name: name,
                      size: 48,
                      radius: 0,
                    ),
                  );
                },
              ),
            _RailItem(
              tooltip: 'Start or join a chat',
              selected: false,
              onTap: onAdd,
              builder: (active) => Container(
                color: active ? c.accent : c.input,
                alignment: Alignment.center,
                child: Icon(Icons.add, color: active ? c.onAccent : c.accent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One rail icon. It's a circle that morphs into a rounded square when
/// hovered or selected, with a pill on the left edge showing unread
/// (short), hover (medium) or selected (tall).
class _RailItem extends StatefulWidget {
  final String tooltip;
  final bool selected;
  final bool unread;
  final int badge;
  final VoidCallback onTap;
  final Widget Function(bool active) builder;

  const _RailItem({
    required this.tooltip,
    required this.selected,
    required this.onTap,
    required this.builder,
    this.unread = false,
    this.badge = 0,
  });

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final active = widget.selected || _hover;
    final pill = widget.selected
        ? 40.0
        : _hover
        ? 20.0
        : widget.unread
        ? 8.0
        : 0.0;
    const duration = Duration(milliseconds: 150);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        height: 48,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: AnimatedContainer(
                duration: duration,
                width: 4,
                height: pill,
                decoration: BoxDecoration(
                  color: c.text,
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(4),
                  ),
                ),
              ),
            ),
            Center(
              child: Tooltip(
                message: widget.tooltip,
                preferBelow: false,
                waitDuration: const Duration(milliseconds: 300),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => setState(() => _hover = true),
                  onExit: (_) => setState(() => _hover = false),
                  child: GestureDetector(
                    onTap: widget.onTap,
                    child: AnimatedContainer(
                      duration: duration,
                      width: 48,
                      height: 48,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(active ? 16 : 24),
                      ),
                      child: widget.builder(active),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.badge > 0)
              Positioned(
                right: 8,
                bottom: -2,
                child: _CountBadge(count: widget.badge, border: c.rail),
              ),
          ],
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  final int count;
  final Color border;

  const _CountBadge({required this.count, required this.border});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: c.danger,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: border, width: 3),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
