import 'package:material_ui/material_ui.dart';

import '../theme/dampchat_theme.dart';
import 'key_labels.dart';
import 'shortcut_bindings.dart';

/// One line of the help dialog: the keys (each a list of keycaps, any of
/// which works) and what they do.
class _Entry {
  final List<List<String>> keys;
  final String label;

  const _Entry(this.keys, this.label);
}

/// A shortcut the user picked keys for: its current keys, or "Not set".
_Entry _bound(ShortcutAction action, [String? label]) {
  final combos = ShortcutBindings.instance.of(action);
  return _Entry([for (final c in combos) c.keycaps], label ?? action.label);
}

List<_Entry> _group(ShortcutGroup group) => [
  for (final a in ShortcutAction.values)
    if (a.group == group)
      _bound(
        a,
        a.hint.isEmpty || a == ShortcutAction.zoomIn
            ? a.label
            : '${a.label} (${a.hint[0].toLowerCase()}${a.hint.substring(1)})',
      ),
];

List<(String, List<_Entry>)> _sections() {
  final mod = primaryKeyLabel;
  final shift = shiftKeyLabel;
  return [
    (ShortcutGroup.navigation.title, _group(ShortcutGroup.navigation)),
    (
      ShortcutGroup.reading.title,
      [
        ..._group(ShortcutGroup.reading),
        const _Entry([
          ['Any letter'],
        ], 'Start typing a message, wherever focus is'),
      ],
    ),
    (
      ShortcutGroup.writing.title,
      [
        const _Entry([
          ['Enter'],
        ], 'Send'),
        _Entry([
          [shift, 'Enter'],
        ], 'New line'),
        ..._group(ShortcutGroup.writing),
        const _Entry([
          ['Esc'],
        ], 'Cancel the reply or edit'),
        const _Entry([
          ['←'],
          ['→'],
        ], 'Pick an :emoji: suggestion'),
        const _Entry([
          ['Tab'],
          ['Enter'],
        ], 'Insert the picked :emoji: suggestion'),
        _Entry([
          [mod, 'V'],
        ], 'Paste an image to send it'),
      ],
    ),
    (ShortcutGroup.formatting.title, _group(ShortcutGroup.formatting)),
    (ShortcutGroup.textSize.title, _group(ShortcutGroup.textSize)),
    (
      'Images and videos',
      const [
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

/// The keyboard shortcuts list (Ctrl/⌘+/ by default). [onCustomize] adds
/// a button that opens Settings › Keyboard shortcuts.
Future<void> showShortcutsHelp(
  BuildContext context, {
  VoidCallback? onCustomize,
}) => showDialog<void>(
  context: context,
  builder: (_) => _ShortcutsHelp(onCustomize: onCustomize),
);

class _ShortcutsHelp extends StatelessWidget {
  final VoidCallback? onCustomize;

  const _ShortcutsHelp({this.onCustomize});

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
                  if (onCustomize != null)
                    TextButton.icon(
                      icon: const Icon(Icons.tune, size: 18),
                      label: const Text('Customize'),
                      onPressed: () {
                        Navigator.of(context).pop();
                        onCustomize!();
                      },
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
                    if (e.keys.isEmpty)
                      Text(
                        'Not set',
                        style: TextStyle(color: c.muted, fontSize: 12.5),
                      ),
                    for (final (i, combo) in e.keys.indexed) ...[
                      if (i > 0) Text('/', style: TextStyle(color: c.muted)),
                      for (final k in combo) Keycap(k),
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

/// One key drawn as a keyboard key.
class Keycap extends StatelessWidget {
  final String label;

  const Keycap(this.label, {super.key});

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
