import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../formatting/send_formatted.dart';
import '../media/media_info.dart';
import '../theme/dampchat_theme.dart';
import 'message_text.dart';

/// Whether the user can edit [event]: one of their own text messages
/// (plain, /me or notice), or the caption of one of their own images,
/// videos, audio messages or files, that has reached the server and wasn't
/// removed.
bool canEditMessage(Event event) =>
    event.senderId == event.room.client.userID &&
    event.type == EventTypes.Message &&
    !event.redacted &&
    event.status.isSent &&
    event.relationshipType != RelationshipTypes.edit &&
    const {
      MessageTypes.Text,
      MessageTypes.Emote,
      MessageTypes.Notice,
      ...captionTypes,
    }.contains(event.messageType) &&
    event.room.canSendDefaultMessages;

/// Message types whose edits change the caption, not the text.
const captionTypes = {
  MessageTypes.Image,
  MessageTypes.Video,
  MessageTypes.Audio,
  MessageTypes.File,
};

/// Whether editing [event] edits a media caption.
bool isCaptionEdit(Event event) =>
    event.type == EventTypes.Message &&
    captionTypes.contains(event.messageType);

/// "Edit" for a text message, "Edit caption" or "Add caption" for media.
String editLabel(Event event, Timeline timeline) {
  if (!isCaptionEdit(event)) return 'Edit';
  return event.getDisplayEvent(timeline).mediaCaption == null
      ? 'Add caption'
      : 'Edit caption';
}

/// The composer's hint while editing [event].
String editHint(Event event) =>
    isCaptionEdit(event) ? 'Add a caption' : 'Edit message';

/// The text the composer starts with when editing [display] (a message as
/// last edited): its text, or a media message's caption.
String editableText(Event display) =>
    isCaptionEdit(display) ? (display.mediaCaption ?? '') : display.body;

/// The latest valid edit of [event] (one by its sender), or null when it
/// was never edited.
Event? latestEdit(Event event, Timeline timeline) {
  if (!event.hasAggregatedEvents(timeline, RelationshipTypes.edit)) {
    return null;
  }
  final edits = event
      .aggregatedEvents(timeline, RelationshipTypes.edit)
      .where(
        (e) =>
            e.senderId == event.senderId &&
            e.type == EventTypes.Message &&
            !e.redacted,
      )
      .toList();
  if (edits.isEmpty) return null;
  edits.sort((a, b) => a.originServerTs.compareTo(b.originServerTs));
  return edits.last;
}

/// The user's newest message among [newestFirst] that they can edit, for
/// Up arrow in an empty composer.
Event? lastEditable(Iterable<Event> newestFirst) =>
    newestFirst.where(canEditMessage).firstOrNull;

/// The composer's edit mode: which message is being edited, and the draft
/// that was in the composer before, which comes back when editing ends.
class ComposerEdit {
  final TextEditingController input;

  ComposerEdit(this.input);

  /// The message being edited (the original event, not its latest edit).
  Event? event;
  TextEditingValue? _draft;

  bool get active => event != null;

  /// The text to keep as the composer's draft: what was there before
  /// editing began, or what's there now when not editing.
  String get draftText => active ? (_draft?.text ?? '') : input.text;

  /// Puts [original]'s current text in the composer.
  void start(Event original, Timeline timeline) {
    if (event == null) _draft = input.value;
    event = original;
    final text = editableText(original.getDisplayEvent(timeline));
    input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// Leaves edit mode and restores the earlier draft.
  void end() {
    event = null;
    input.value = _draft ?? TextEditingValue.empty;
    _draft = null;
  }

  /// Sends the composer's [text] as an edit (unless it's unchanged) and
  /// leaves edit mode. Empty text does nothing for a text message (removing
  /// is its own action); for media it removes the caption.
  bool save(String text, Timeline timeline) {
    final original = event;
    if (original == null) return false;
    final previous = original.getDisplayEvent(timeline);
    if (isCaptionEdit(original)) {
      if (text.trim().isEmpty) text = '';
      if (text != (previous.mediaCaption ?? '')) {
        sendCaptionEdit(original.room, original, text, previous: previous);
      }
    } else {
      if (text.trim().isEmpty) return false;
      if (text != previous.body) {
        sendMarkdownEdit(original.room, original, text, previous: previous);
      }
    }
    end();
    return true;
  }
}

/// Above the composer while editing: what's being edited and a button to
/// cancel.
class EditBar extends StatelessWidget {
  final Event event;
  final Timeline timeline;
  final VoidCallback onCancel;

  const EditBar({
    required this.event,
    required this.timeline,
    required this.onCancel,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.selected)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 2, 2, 2),
      child: Row(
        children: [
          Icon(Icons.edit_outlined, size: 16, color: c.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: isCaptionEdit(event)
                        ? 'Editing caption'
                        : 'Editing message',
                    style: TextStyle(
                      color: c.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  TextSpan(
                    text: '  ${eventSnippet(event.getDisplayEvent(timeline))}',
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
          IconButton(
            tooltip: 'Cancel edit',
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            color: c.muted,
            onPressed: onCancel,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}
