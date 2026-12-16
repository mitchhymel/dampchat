import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../media/media_info.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/hover_ink.dart';
import 'message_text.dart';
import 'send_failures.dart';
import 'guarded_content.dart';

/// Under a message that failed to send: why, with Retry and Delete.
class SendFailureBar extends StatefulWidget {
  final Event event;

  /// Lines the bar up on the right, under the user's own cards.
  final bool alignEnd;

  const SendFailureBar({required this.event, this.alignEnd = false, super.key});

  @override
  State<SendFailureBar> createState() => _SendFailureBarState();
}

class _SendFailureBarState extends State<SendFailureBar> {
  bool _busy = false;

  Future<void> _retry() async {
    setState(() => _busy = true);
    await retryFailedMessage(context, widget.event);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ValueListenableBuilder(
      valueListenable: SendFailures.changes,
      builder: (context, _, _) {
        final failure = SendFailures.reasonFor(widget.event);
        Widget action(String label, VoidCallback? onTap, {Color? color}) =>
            InkWell(
              mouseCursor: clickCursor,
              borderRadius: BorderRadius.circular(4),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  label,
                  style: TextStyle(
                    color: color ?? c.accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            );
        return Align(
          alignment: widget.alignEnd
              ? Alignment.centerRight
              : Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              alignment: widget.alignEnd
                  ? WrapAlignment.end
                  : WrapAlignment.start,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 2,
              children: [
                Icon(Icons.error_outline, size: 16, color: c.danger),
                const SizedBox(width: 4),
                Text(
                  'Not sent. ',
                  style: TextStyle(
                    color: c.danger,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  failure.reason,
                  style: TextStyle(color: c.muted, fontSize: 13),
                ),
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else if (failure.canRetry)
                  action('Retry', _retry),
                action(
                  'Delete',
                  _busy
                      ? null
                      : () => deleteFailedMessage(context, widget.event),
                  color: c.danger,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Tries [event] again, telling the user if it fails again.
Future<void> retryFailedMessage(BuildContext context, Event event) async {
  final messenger = ScaffoldMessenger.of(context);
  final failure = await SendFailures.retry(event);
  if (failure == null) return;
  messenger.showSnackBar(
    SnackBar(content: Text('Still not sent. ${failure.reason}')),
  );
}

/// Removes the unsent [event]. Nothing went to the server, so there's no
/// need to confirm.
Future<void> deleteFailedMessage(BuildContext context, Event event) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await SendFailures.delete(event);
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text("Couldn't delete the message: $e")),
    );
  }
}

/// What a long press (or right-click, or a tap on the red icon) on a
/// failed message offers: why, Retry, Delete, Copy text, and for a file
/// with a caption, sending just the caption.
Future<void> showFailedMessageActions(BuildContext context, Event event) {
  final c = DampColors.of(context);
  final host = context;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: c.sidebar,
    showDragHandle: true,
    builder: (sheetContext) {
      final failure = SendFailures.reasonFor(event);
      final text = copyableText(event);
      final caption = event.mediaCaption;
      void closeThen(void Function() action) {
        Navigator.pop(sheetContext);
        action();
      }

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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.error_outline, size: 20, color: c.danger),
                      const SizedBox(width: 8),
                      Text(
                        'This message was not sent',
                        style: TextStyle(
                          color: c.text,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(failure.reason, style: TextStyle(color: c.muted)),
                ],
              ),
            ),
            if (failure.canRetry)
              tile(
                Icons.refresh,
                'Retry',
                () => closeThen(() => retryFailedMessage(host, event)),
              ),
            if (caption != null)
              tile(
                Icons.short_text,
                'Send just the text',
                () => closeThen(() => _sendCaptionOnly(host, event)),
              ),
            if (text != null)
              tile(
                Icons.copy,
                'Copy text',
                () => closeThen(
                  () => Clipboard.setData(ClipboardData(text: text)),
                ),
              ),
            tile(
              Icons.delete_outline,
              'Delete',
              () => closeThen(() => deleteFailedMessage(host, event)),
              color: c.danger,
            ),
          ],
        ),
      );
    },
  );
}

/// Sends the caption of the failed file [event] as a text message, with
/// its formatting, mentions, reply and thread, then deletes the file.
Future<void> _sendCaptionOnly(BuildContext context, Event event) async {
  final content = event.content;
  final text = <String, Object?>{
    'msgtype': MessageTypes.Text,
    'body': event.mediaCaption,
    if (content['format'] != null) 'format': content['format'],
    if (content['formatted_body'] != null)
      'formatted_body': content['formatted_body'],
    if (content['m.mentions'] != null) 'm.mentions': content['m.mentions'],
    if (content['m.relates_to'] != null)
      'm.relates_to': content['m.relates_to'],
  };
  final room = event.room;
  await deleteFailedMessage(context, event);
  final txid = room.client.generateUniqueTransactionId();
  try {
    final id = await room.sendEvent(GuardedContent(text), txid: txid);
    if (id == null) {
      SendFailures.failed(txid, null, client: room.client, roomId: room.id);
    }
  } catch (e) {
    SendFailures.failed(txid, e, client: room.client, roomId: room.id);
  }
}
