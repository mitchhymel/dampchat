import 'package:material_ui/material_ui.dart';

import '../theme/dampchat_theme.dart';
import 'key_labels.dart';

/// One line of the help dialog: the keys (each a list of keycaps, any of
/// which works) and what they do.
class _Entry {
  final List<List<String>> keys;
  final String label;

  const _Entry(this.keys, this.label);
}

List<(String, List<_Entry>)> _sections() {
  final mod = primaryKeyLabel;
  final alt = altKeyLabel;
  final shift = shiftKeyLabel;
  return [
    (
      'Navigation',
      [
        _Entry([
          [mod, 'K'],
        ], 'Quick switcher: jump to any room, person or space'),
        _Entry([
          [alt, '↑'],
          [alt, '↓'],
        ], 'Previous or next room in the list'),
        _Entry([
          [alt, shift, '↑'],
          [alt, shift, '↓'],
        ], 'Previous or next unread room'),
        _Entry([
          [mod, 'F'],
        ], 'Search this room'),
        _Entry([
          [mod, shift, 'F'],
        ], 'Search all chats'),
        _Entry([
          [mod, shift, 'I'],
        ], 'Open your inbox: mentions and replies'),
        _Entry([
          [mod, ','],
        ], 'Open settings'),
        _Entry([
          [mod, 'F'],
        ], 'In settings: search settings'),
        _Entry([
          [mod, shift, 'D'],
        ], 'Collapse or expand the room list'),
        _Entry([
          [mod, '+'],
          [mod, '−'],
        ], 'Bigger or smaller text (also $mod+scroll or a pinch)'),
        _Entry([
          [mod, '0'],
        ], 'Text size back to 14 pt'),
        _Entry([
          [mod, '/'],
        ], 'Show these shortcuts'),
      ],
    ),
    (
      'Reading',
      [
        _Entry([
          ['Esc'],
        ], 'Mark this room read and jump to the newest message'),
        _Entry([
          [shift, 'Esc'],
        ], 'Mark every room in this space (or Home) read'),
        _Entry([
          ['Any letter'],
        ], 'Start typing a message, wherever focus is'),
      ],
    ),
    (
      'Writing',
      [
        _Entry([
          ['Enter'],
        ], 'Send'),
        _Entry([
          [shift, 'Enter'],
        ], 'New line'),
        _Entry([
          ['↑'],
        ], 'Edit your last message (empty composer)'),
        _Entry([
          ['Esc'],
        ], 'Cancel the reply or edit'),
        _Entry([
          ['←'],
          ['→'],
        ], 'Pick an :emoji: suggestion'),
        _Entry([
          ['Tab'],
          ['Enter'],
        ], 'Insert the picked :emoji: suggestion'),
        _Entry([
          [mod, shift, 'U'],
        ], 'Upload a file'),
        _Entry([
          [mod, 'V'],
        ], 'Paste an image to send it'),
      ],
    ),
    (
      'Formatting',
      [
        _Entry([
          [mod, 'B'],
        ], 'Bold'),
        _Entry([
          [mod, 'I'],
        ], 'Italic'),
        _Entry([
          [mod, 'U'],
        ], 'Underline'),
        _Entry([
          [mod, shift, 'X'],
        ], 'Strikethrough'),
        _Entry([
          [mod, 'E'],
        ], 'Inline code'),
        _Entry([
          [mod, shift, 'S'],
        ], 'Spoiler'),
        _Entry([
          [mod, 'K'],
        ], 'Link (with text selected)'),
      ],
    ),
    (
      'Images and videos',
      [
        _Entry([
          ['+'],
          ['−'],
          ['0'],
        ], 'Zoom in, out, or reset (image viewer)'),
        _Entry([
          ['Space'],
          ['K'],
        ], 'Play or pause (video player)'),
        _Entry([
          ['J'],
          ['L'],
        ], 'Back or forward 10 seconds'),
        _Entry([
          ['M'],
        ], 'Mute'),
        _Entry([
          ['Esc'],
        ], 'Close'),
      ],
    ),
  ];
}

/// The keyboard shortcuts list (Ctrl/⌘+/).
Future<void> showShortcutsHelp(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _ShortcutsHelp());

class _ShortcutsHelp extends StatelessWidget {
  const _ShortcutsHelp();

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final sections = _sections();
    return Dialog(
      backgroundColor: c.sidebar,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820, maxHeight: 640),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Keyboard shortcuts',
                      style: TextStyle(
                        color: c.text,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final twoColumns = constraints.maxWidth >= 640;
                    final width = twoColumns
                        ? (constraints.maxWidth - 32) / 2
                        : constraints.maxWidth;
                    return Wrap(
                      spacing: 32,
                      runSpacing: 16,
                      children: [
                        for (final (title, entries) in sections)
                          SizedBox(
                            width: width,
                            child: _Section(title: title, entries: entries),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<_Entry> entries;

  const _Section({required this.title, required this.entries});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            title.toUpperCase(),
            style: TextStyle(
              color: c.muted,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
        ),
        for (final e in entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    e.label,
                    style: TextStyle(color: c.text, fontSize: 14),
                  ),
                ),
                const SizedBox(width: 12),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final (i, combo) in e.keys.indexed) ...[
                      if (i > 0) Text('/', style: TextStyle(color: c.muted)),
                      for (final k in combo) _Keycap(k),
                    ],
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Keycap extends StatelessWidget {
  final String label;

  const _Keycap(this.label);

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 26),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: c.input,
        borderRadius: BorderRadius.circular(5),
        border: Border(bottom: BorderSide(color: c.divider, width: 2)),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: c.text,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
