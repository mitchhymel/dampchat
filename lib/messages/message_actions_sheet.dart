import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../media/copy_image.dart';
import '../inbox/saved_messages.dart';
import '../moderation/report.dart';
import '../theme/dampchat_theme.dart';
import 'message_editing.dart';
import 'message_row.dart';
import 'message_source.dart';
import 'message_text.dart';
import 'pinned_messages.dart';
import 'message_gestures.dart';
import 'quick_reaction.dart';
import 'reaction_bar.dart';
import 'reactions.dart';
import 'select_text.dart';
import 'recent_emoji.dart';
import '../widgets/hover_ink.dart';

/// The sheet a long press (or right-click) on a message opens: who sent it
/// and exactly when, the user's most used emoji to react with, then reply,
/// edit, reply in thread, copy text, select text (phones), mark as unread,
/// copy image, pin, view source and remove.
Future<void> showMessageActions(
  BuildContext context,
  Event event,
  MessageListScope scope,
) {
  final c = DampColors.of(context);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: c.sidebar,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) =>
        _MessageActionsSheet(event: event, scope: scope, hostContext: context),
  );
}

class _MessageActionsSheet extends StatelessWidget {
  final Event event;
  final MessageListScope scope;

  /// Used for dialogs, pickers and snackbars once the sheet has closed.
  final BuildContext hostContext;

  const _MessageActionsSheet({
    required this.event,
    required this.scope,
    required this.hostContext,
  });

  Room get room => event.room;

  void _snack(String text) {
    if (!hostContext.mounted) return;
    ScaffoldMessenger.of(hostContext)
        .showSnackBar(SnackBar(content: Text(text)));
  }

  /// Closes the sheet, then runs [action] with the host's context.
  void _closeThen(BuildContext context, void Function(BuildContext) action) {
    Navigator.pop(context);
    if (hostContext.mounted) action(hostContext);
  }

  Future<void> _copy() async {
    final text = copyableText(event.getDisplayEvent(scope.timeline));
    if (text == null) return;
    await Clipboard.setData(ClipboardData(text: text));
    // Android shows its own "Copied" toast.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) return;
    _snack('Copied');
  }

  Future<void> _remove(BuildContext host) async {
    final c = DampColors.of(host);
    final own = event.senderId == room.client.userID;
    final ok = await showDialog<bool>(
      context: host,
      builder: (context) => AlertDialog(
        title: const Text('Remove message?'),
        content: Text(
          own
              ? 'It will be removed for everyone in the room. This '
                    "can't be undone."
              : 'You are removing a message someone else sent. It will be '
                    "removed for everyone in the room. This can't be undone.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: c.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await event.redactEvent();
    } catch (e) {
      _snack("Couldn't remove the message: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final image = CopyableImage.of(
      event,
      text: copyableText(event.getDisplayEvent(scope.timeline)),
    );
    final canReact = room.canSendEvent(EventTypes.Reaction);
    final canSend = room.canSendDefaultMessages;
    final pinned = room.pinnedEventIds.contains(event.eventId);
    final mine = {
      for (final g in reactionGroups(event, scope.timeline))
        if (g.mine != null) g.key,
    };
    // The user's six picks from Settings › Reactions, or else the gesture
    // reaction first (it may be a custom emoji), then the most used emoji.
    final double = MessageGestures.of(room.client).favouriteReaction;
    final bar = ReactionBar.of(room.client);
    final quick = bar.useChosen
        ? bar.chosen
        : [
            ReactionBarEmoji(
              double.key,
              shortcode: double.isCustom ? double.shortcode : null,
            ),
            for (final k in frequentEmoji(room.client))
              if (k != double.key) ReactionBarEmoji(k),
          ].take(reactionBarSize).toList();

    Widget tile(
      IconData icon,
      String label,
      VoidCallback onTap, {
      Color? color,
    }) => ListTile(
      leading: Icon(icon, color: color ?? c.muted),
      title: Text(label, style: TextStyle(color: color ?? c.text)),
      onTap: onTap,
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MessageInfoHeader(
              event: event,
              scope: scope,
              onOpenSender: () =>
                  _closeThen(context, (host) => scope.showSender(host, event)),
            ),
            if (canReact)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final e in quick)
                      _QuickEmoji(
                        emoji: e.key,
                        client: room.client,
                        tooltip: e.isCustom
                            ? ':${e.shortcode ?? 'custom emoji'}:'
                            : null,
                        selected: mine.contains(e.key),
                        onTap: () => _closeThen(
                          context,
                          (host) => toggleReaction(
                            host,
                            event,
                            scope.timeline,
                            e.key,
                            shortcode: e.shortcode,
                          ),
                        ),
                      ),
                    _QuickEmoji(
                      icon: Icons.add_reaction_outlined,
                      tooltip: 'More emoji',
                      onTap: () => _closeThen(
                        context,
                        (host) => pickReaction(host, event, scope.timeline),
                      ),
                    ),
                  ],
                ),
              ),
            if (canSend)
              tile(
                Icons.reply,
                'Reply',
                () => _closeThen(context, (_) => scope.onReply(event)),
              ),
            if (scope.canEdit(event))
              tile(
                Icons.edit_outlined,
                editLabel(event, scope.timeline),
                () => _closeThen(context, (_) => scope.onEdit!(event)),
              ),
            if (canSend && scope.onOpenThread != null && canStartThread(event))
              tile(
                Icons.forum_outlined,
                'Reply in thread',
                () => _closeThen(context, (_) => scope.onOpenThread!(event)),
              ),
            if (copyableText(event) != null)
              tile(
                Icons.copy,
                'Copy text',
                () => _closeThen(context, (_) => _copy()),
              ),
            if (touchFirst &&
                canSelectText(event.getDisplayEvent(scope.timeline)))
              tile(
                Icons.text_fields,
                'Select text',
                () => _closeThen(
                  context,
                  (host) => showSelectText(host, event, scope),
                ),
              ),
            if (scope.onMarkUnread != null &&
                event.status.isSynced &&
                room.membership == Membership.join)
              tile(
                Icons.mark_chat_unread_outlined,
                'Mark as unread',
                () => _closeThen(context, (_) => scope.onMarkUnread!(event)),
              ),
            if (image != null)
              tile(
                Icons.image_outlined,
                'Copy image',
                () => _closeThen(
                  context,
                  (host) => copyImageToClipboard(host, image),
                ),
              ),
            if (canSaveForLater(event))
              SavedMessages.of(room.client).isSaved(event.eventId)
                  ? tile(
                      Icons.bookmark,
                      'Remove from saved',
                      () => _closeThen(
                        context,
                        (host) => toggleSavedForLater(host, event),
                      ),
                    )
                  : tile(
                      Icons.bookmark_border,
                      'Save for later',
                      () => _closeThen(
                        context,
                        (host) => toggleSavedForLater(host, event),
                      ),
                    ),
            if (room.canChangeStateEvent(EventTypes.RoomPinnedEvents))
              tile(
                pinned ? Icons.push_pin : Icons.push_pin_outlined,
                pinned ? 'Unpin' : 'Pin',
                () => _closeThen(context, (host) => togglePinned(host, event)),
              ),
            tile(
              Icons.code,
              'View source',
              () =>
                  _closeThen(context, (host) => showMessageSource(host, event)),
            ),
            if (event.senderId != room.client.userID && event.status.isSent)
              tile(
                Icons.flag_outlined,
                'Report',
                () => _closeThen(
                  context,
                  (host) => showReportDialog(host, ReportMessage(event)),
                ),
                color: c.danger,
              ),
            if (event.canRedact)
              tile(
                Icons.delete_outline,
                'Remove',
                () => _closeThen(context, _remove),
                color: c.danger,
              ),
          ],
        ),
      ),
    );
  }
}

/// A round emoji (or icon) button in the sheet's quick-react row.
class _QuickEmoji extends StatelessWidget {
  final String? emoji;
  final Client? client;
  final IconData? icon;
  final String? tooltip;
  final bool selected;
  final VoidCallback onTap;

  const _QuickEmoji({
    required this.onTap,
    this.emoji,
    this.client,
    this.icon,
    this.tooltip,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final button = Material(
      color: selected ? c.accent.withValues(alpha: 0.2) : c.input,
      shape: CircleBorder(
        side: BorderSide(color: selected ? c.accent : c.input),
      ),
      child: InkWell(
        mouseCursor: clickCursor,
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox.square(
          dimension: 46,
          child: Center(
            child: emoji != null
                ? (emoji!.startsWith('mxc://') && client != null
                      ? ReactionGlyph(
                          client: client!,
                          reactionKey: emoji!,
                          size: 28,
                        )
                      : Text(emoji!, style: const TextStyle(fontSize: 24)))
                : Icon(icon, color: c.muted),
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}
