import 'package:matrix/matrix.dart';

import 'polls.dart';

/// A one-line summary of [event] for reply quotes, thread summaries and the
/// pinned list, e.g. "see you there" or "Image".
String eventSnippet(Event event) {
  if (event.redacted) return 'Message deleted';
  if (event.type == EventTypes.Encrypted) return 'Encrypted message';
  if (event.type == EventTypes.Sticker) return 'Sticker';
  if (isPollStart(event)) return pollSnippet(event);
  switch (event.messageType) {
    case MessageTypes.Image:
      return 'Image';
    case MessageTypes.Video:
      return 'Video';
    case MessageTypes.Audio:
      return event.content.containsKey('org.matrix.msc3245.voice')
          ? 'Voice message'
          : 'Audio';
    case MessageTypes.File:
      return 'File: ${event.body}';
  }
  try {
    return event
        .calcLocalizedBody(
          const MatrixDefaultLocalizations(),
          hideReply: true,
          hideEdit: true,
          plaintextBody: true,
          removeMarkdown: true,
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  } catch (_) {
    return event.body;
  }
}

/// The text "Copy text" puts on the clipboard: the message without any
/// reply fallback, or null for messages with no text (images, files).
String? copyableText(Event event) {
  if (event.type != EventTypes.Message) return null;
  const textTypes = {
    MessageTypes.Text,
    MessageTypes.Notice,
    MessageTypes.Emote,
  };
  if (!textTypes.contains(event.messageType)) return null;
  return event.calcLocalizedBody(
    const MatrixDefaultLocalizations(),
    hideReply: true,
    hideEdit: true,
    plaintextBody: true,
  );
}
