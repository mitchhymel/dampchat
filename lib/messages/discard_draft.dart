import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../media/pending_attachments.dart';

/// Empties a composer (its text, attached files and reply) in one go, with
/// Undo on a snack bar in case it was a slip. The page's draft listeners
/// save the empty composer, which removes the room's saved draft.
void discardDraft(
  BuildContext context, {
  required TextEditingController input,
  required PendingAttachments pending,
  required Event? replyTo,
  required void Function(Event? reply) setReply,
}) {
  final text = input.value;
  final files = pending.take();
  final reply = replyTo;
  input.clear();
  if (reply != null) setReply(null);
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      content: const Text('Draft discarded'),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          if (input.text.isEmpty) input.value = text;
          pending.add(files);
          if (reply != null) setReply(reply);
        },
      ),
    ),
  );
}
