import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/setting_anchor.dart';
import '../theme/dampchat_theme.dart';
import 'shortcut_bindings.dart';
import 'shortcuts_help.dart';

/// Settings › Keyboard shortcuts: every shortcut the user can change, with
/// its keys. Saved on this device, since keyboards differ between devices.
class ShortcutSettings extends StatelessWidget {
  const ShortcutSettings({super.key});

  Future<void> _resetAll(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset all shortcuts?'),
        content: const Text(
          'Every keyboard shortcut goes back to what dampchat started with.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset all'),
          ),
        ],
      ),
    );
    if (ok == true) await ShortcutBindings.instance.resetAll();
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final bindings = ShortcutBindings.instance;
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: const Text('Keyboard shortcuts'),
      ),
      body: ListenableBuilder(
        listenable: bindings,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Click a shortcut to change it. Shortcuts are saved '
                      'on this device.',
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SettingAnchor(
                    id: 'shortcuts.reset-all',
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.restart_alt, size: 18),
                      label: const Text('Reset all'),
                      onPressed: bindings.anyCustom
                          ? () => _resetAll(context)
                          : null,
                    ),
                  ),
                ],
              ),
            ),
            for (final group in ShortcutGroup.values) ...[
              _Heading(group.title),
              for (final a in ShortcutAction.values)
                if (a.group == group) _ShortcutTile(action: a),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                'Enter, Shift+Enter, Tab, copy, paste, undo and the image '
                'and video viewer keys stay as they are.',
                style: TextStyle(color: c.muted, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;

  const _Heading(this.text);

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        text,
        style: TextStyle(
          color: c.accent,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// The keys of one shortcut as keycaps, "/" between alternatives.
class ShortcutKeys extends StatelessWidget {
  final List<KeyCombo> combos;

  const ShortcutKeys(this.combos, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    if (combos.isEmpty) {
      return Text(
        'Not set',
        style: TextStyle(color: c.muted, fontStyle: FontStyle.italic),
      );
    }
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (i, combo) in combos.indexed) ...[
          if (i > 0) Text('/', style: TextStyle(color: c.muted)),
          for (final k in combo.keycaps) Keycap(k),
        ],
      ],
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  final ShortcutAction action;

  const _ShortcutTile({required this.action});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final bindings = ShortcutBindings.instance;
    final custom = bindings.isCustom(action);
    return SettingAnchor(
      id: action.settingId,
      child: ListTile(
        title: Text(action.label),
        subtitle: action.hint.isEmpty && !custom
            ? null
            : Text(
                [
                  if (action.hint.isNotEmpty) action.hint,
                  if (custom) 'Changed',
                ].join(' · '),
              ),
        trailing: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: ShortcutKeys(bindings.of(action))),
              if (custom)
                IconButton(
                  tooltip: 'Back to default',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.undo, size: 18, color: c.muted),
                  onPressed: () => bindings.reset(action),
                )
              else
                const SizedBox(width: 40),
            ],
          ),
        ),
        onTap: () => showShortcutEditor(context, action),
      ),
    );
  }
}

/// Asks for new keys for [action] and saves them.
Future<void> showShortcutEditor(BuildContext context, ShortcutAction action) =>
    showDialog<void>(
      context: context,
      builder: (_) => _ShortcutEditor(action: action),
    );

class _ShortcutEditor extends StatefulWidget {
  final ShortcutAction action;

  const _ShortcutEditor({required this.action});

  @override
  State<_ShortcutEditor> createState() => _ShortcutEditorState();
}

class _ShortcutEditorState extends State<_ShortcutEditor> {
  final _focus = FocusNode(debugLabel: 'shortcut recorder');
  KeyCombo? _recorded;
  String? _error;
  bool _keepCurrent = false;

  ShortcutBindings get _bindings => ShortcutBindings.instance;
  ShortcutAction get _action => widget.action;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    if (_wasFocused) ShortcutBindings.recording--;
    _focus.removeListener(_onFocus);
    _focus.dispose();
    super.dispose();
  }

  bool _wasFocused = false;

  /// While the box has focus, keys go to it and run nothing else.
  void _onFocus() {
    if (_focus.hasFocus == _wasFocused) return;
    _wasFocused = _focus.hasFocus;
    ShortcutBindings.recording += _focus.hasFocus ? 1 : -1;
    setState(() {});
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.handled;
    if (KeyCombo.isModifier(event.logicalKey)) return KeyEventResult.handled;
    final combo = KeyCombo.fromEvent(event, HardwareKeyboard.instance);
    setState(() {
      _error = whyNotAllowed(combo);
      _recorded = _error == null ? combo : null;
    });
    return KeyEventResult.handled;
  }

  List<KeyCombo> get _current => _bindings.of(_action);

  List<KeyCombo> get _result => [if (_keepCurrent) ..._current, ?_recorded];

  ShortcutAction? get _conflict =>
      _recorded == null ? null : _bindings.conflictFor(_action, _recorded!);

  Future<void> _save(List<KeyCombo> combos) async {
    await _bindings.assign(_action, combos);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final conflict = _conflict;
    final recording = _focus.hasFocus;
    return AlertDialog(
      backgroundColor: c.sidebar,
      title: Text(_action.label),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Now: ', style: TextStyle(color: c.muted)),
                Flexible(child: ShortcutKeys(_current)),
              ],
            ),
            const SizedBox(height: 16),
            Focus(
              focusNode: _focus,
              autofocus: true,
              onKeyEvent: _onKey,
              child: GestureDetector(
                onTap: _focus.requestFocus,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Container(
                    height: 72,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.input,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: recording ? c.accent : c.divider,
                        width: recording ? 2 : 1,
                      ),
                    ),
                    child: _recorded != null
                        ? ShortcutKeys([_recorded!])
                        : Text(
                            recording
                                ? 'Press the new shortcut…'
                                : 'Click here, then press the new shortcut',
                            style: TextStyle(color: c.muted),
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (_error != null)
              Text(_error!, style: TextStyle(color: c.danger, fontSize: 13))
            else if (conflict != null)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: Colors.amber,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${_recorded!.label} is already "${conflict.label}". '
                      'Saving moves it here, and "${conflict.label}" loses '
                      'it.',
                      style: TextStyle(color: c.text, fontSize: 13),
                    ),
                  ),
                ],
              ),
            if (_current.isNotEmpty)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                value: _keepCurrent,
                onChanged: (v) => setState(() => _keepCurrent = v ?? false),
                title: const Text('Keep the current keys too'),
              ),
          ],
        ),
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        Wrap(
          spacing: 4,
          children: [
            TextButton(
              onPressed: () => _save(_action.defaults),
              child: const Text('Default'),
            ),
            if (_current.isNotEmpty)
              TextButton(
                onPressed: () => _save(const []),
                child: Text('Remove', style: TextStyle(color: c.danger)),
              ),
          ],
        ),
        Wrap(
          spacing: 4,
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: _recorded == null ? null : () => _save(_result),
              child: const Text('Save'),
            ),
          ],
        ),
      ],
    );
  }
}
