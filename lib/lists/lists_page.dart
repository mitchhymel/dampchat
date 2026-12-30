import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../home/room_preview.dart';
import '../theme/dampchat_theme.dart';
import '../widgets/hover_ink.dart';
import '../widgets/side_panel.dart';
import '../widgets/timed_snack_bar.dart';
import 'list_state.dart';
import 'room_lists.dart';

/// Every shared list in a room. Anyone who may post in the room can make
/// lists and change them.
class ListsPage extends StatefulWidget {
  final Room room;

  const ListsPage({required this.room, super.key});

  @override
  State<ListsPage> createState() => _ListsPageState();
}

class _ListsPageState extends State<ListsPage> {
  late final _lists = RoomLists.of(widget.room);

  @override
  void initState() {
    super.initState();
    unawaited(_lists.askForMissing());
    _lists.toOpen.addListener(_openRequested);
    _openRequested();
  }

  @override
  void dispose() {
    _lists.toOpen.removeListener(_openRequested);
    super.dispose();
  }

  void _openRequested() {
    final id = _lists.toOpen.value;
    if (id == null) return;
    _lists.toOpen.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // In place of another list that's open.
      Navigator.of(context).popUntil((route) => route.isFirst);
      _open(id, isNew: true);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _create() async {
    final name = await askListName(
      context,
      title: 'New list',
      action: 'Create',
    );
    if (name == null || !mounted) return;
    _open(_lists.createList(name), isNew: true);
  }

  void _open(String id, {bool isNew = false}) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ListPage(room: widget.room, listId: id, isNew: isNew),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Scaffold(
      backgroundColor: c.chat,
      appBar: sidePanelAppBar(
        context,
        backgroundColor: c.chat,
        closeTooltip: 'Close lists',
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Lists'),
            Text(
              widget.room.getLocalizedDisplayname(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ],
        ),
      ),
      body: ListenableBuilder(
        listenable: _lists,
        builder: (context, _) {
          final lists = _lists.lists;
          final canEdit = canEditLists(widget.room);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (canEdit)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('New list'),
                      onPressed: _create,
                    ),
                  ),
                ),
              _Notices(_lists),
              Expanded(
                child: lists.isEmpty
                    ? _empty(c, canEdit)
                    : ListView.separated(
                        itemCount: lists.length,
                        separatorBuilder: (_, _) =>
                            Divider(color: c.selected, height: 1, indent: 56),
                        itemBuilder: (context, i) => _ListTile(
                          key: ValueKey(lists[i].id),
                          list: lists[i],
                          onTap: () => _open(lists[i].id),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _empty(DampColors c, bool canEdit) {
    if (_lists.loading) {
      return const Center(child: CircularProgressIndicator());
    }
    // The notice above says why it's empty.
    if (_lists.missingChanges) return const SizedBox.shrink();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: _lists.error != null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    "Couldn't load the lists.",
                    style: TextStyle(color: c.muted),
                  ),
                  TextButton(
                    onPressed: _lists.load,
                    child: const Text('Try again'),
                  ),
                ],
              )
            : Text(
                canEdit
                    ? 'No lists in this room yet.\n\nMake one for groceries, '
                          'packing or plans. Everyone here can add items and '
                          'check them off.'
                    : 'No lists in this room yet.',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted),
              ),
      ),
    );
  }
}

class _ListTile extends StatelessWidget {
  final SharedList list;
  final VoidCallback onTap;

  const _ListTile({required this.list, required this.onTap, super.key});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final total = list.items.length, done = list.checkedCount;
    final open = list.items.where((i) => !i.checked).map((i) => i.text);
    return HoverInk(
      borderRadius: BorderRadius.zero,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              total > 0 && done == total
                  ? Icons.check_circle_outline
                  : Icons.checklist,
              color: c.accent,
              size: 24,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          list.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatRoomTimestamp(context, list.changedAt),
                        style: TextStyle(color: c.muted, fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    total == 0
                        ? 'Empty'
                        : done == total
                        ? 'All $total done'
                        : '$done of $total done  ·  ${open.take(5).join(', ')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One list: its open items, the checked ones under them, and a field to
/// add more.
class ListPage extends StatefulWidget {
  final Room room;
  final String listId;

  /// Just made: ready to type its first item.
  final bool isNew;

  const ListPage({
    required this.room,
    required this.listId,
    this.isNew = false,
    super.key,
  });

  @override
  State<ListPage> createState() => _ListPageState();
}

class _ListPageState extends State<ListPage> {
  late final _lists = RoomLists.of(widget.room);
  final _add = TextEditingController();
  final _addFocus = FocusNode();
  final _scroll = ScrollController();

  /// The field's text before the latest change, to tell Enter from a paste.
  String _addBefore = '';

  /// The item whose text is being changed.
  String? _editing;

  String get _id => widget.listId;

  @override
  void initState() {
    super.initState();
    unawaited(_lists.load());
  }

  @override
  void dispose() {
    _add.dispose();
    _addFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onAddChanged(String text) {
    final before = _addBefore;
    _addBefore = text;
    if (!text.contains('\n')) return;
    // Enter on a keyboard puts in one line break, wherever the cursor is:
    // that adds the item. Several pasted lines become an item each.
    final enter =
        text.length == before.length + 1 &&
        text.replaceFirst('\n', '') == before;
    _submit(enter ? [before] : text.split('\n'));
  }

  void _submit(List<String> texts) {
    _add.clear();
    _addBefore = '';
    _lists.addItems(_id, texts);
    _addFocus.requestFocus();
    // Show the new item: it's at the end of the open ones.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (_lists.list(_id)?.checkedCount == 0) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  void _remove(List<SharedListItem> items) {
    if (items.isEmpty) return;
    _lists.removeItems(_id, items.map((i) => i.id));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        timedSnackBar(
          content: Text(
            items.length == 1
                ? 'Removed "${items.single.text}"'
                : 'Removed ${items.length} items',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _lists.restoreItems(_id, items),
          ),
        ),
      );
  }

  Future<void> _rename(SharedList list) async {
    final name = await askListName(
      context,
      title: 'Rename list',
      action: 'Rename',
      initial: list.name,
    );
    if (name != null && name != list.name) _lists.renameList(_id, name);
  }

  Future<void> _delete(SharedList list) async {
    final navigator = Navigator.of(context);
    final c = DampColors.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${list.name}"?'),
        content: const Text('It goes away for everyone in the room.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Delete', style: TextStyle(color: c.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (mounted) navigator.pop();
    _lists.removeList(_id);
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return ListenableBuilder(
      listenable: _lists,
      builder: (context, _) {
        final list = _lists.list(_id);
        final canEdit = list != null && canEditLists(widget.room);
        final open = [...?list?.items.where((i) => !i.checked)];
        final done = [...?list?.items.where((i) => i.checked)];
        return Scaffold(
          backgroundColor: c.chat,
          appBar: AppBar(
            backgroundColor: c.chat,
            title: Text(
              list?.name ?? 'List',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              if (canEdit)
                PopupMenuButton<VoidCallback>(
                  tooltip: 'List options',
                  icon: Icon(Icons.more_vert, color: c.muted),
                  onSelected: (action) => action(),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: () => _rename(list),
                      child: const Text('Rename'),
                    ),
                    if (done.isNotEmpty) ...[
                      PopupMenuItem(
                        value: () => _lists.setChecked(
                          _id,
                          done.map((i) => i.id),
                          false,
                        ),
                        child: const Text('Uncheck all'),
                      ),
                      PopupMenuItem(
                        value: () => _remove(done),
                        child: const Text('Remove checked items'),
                      ),
                    ],
                    PopupMenuItem(
                      value: () => _delete(list),
                      child: Text(
                        'Delete list',
                        style: TextStyle(color: c.danger),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Notices(_lists),
              Expanded(
                child: list == null
                    ? Center(
                        child: _lists.loading
                            ? const CircularProgressIndicator()
                            : Text(
                                'This list was deleted.',
                                style: TextStyle(color: c.muted),
                              ),
                      )
                    : list.items.isEmpty
                    ? Center(
                        child: Text(
                          'Nothing on this list yet.',
                          style: TextStyle(color: c.muted),
                        ),
                      )
                    : _items(c, open, done, canEdit),
              ),
              if (canEdit) _addField(c),
            ],
          ),
        );
      },
    );
  }

  Widget _items(
    DampColors c,
    List<SharedListItem> open,
    List<SharedListItem> done,
    bool canEdit,
  ) => ListView(
    controller: _scroll,
    padding: const EdgeInsets.only(bottom: 8),
    children: [
      for (final item in open) _row(item, canEdit),
      if (done.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'Checked (${done.length})',
            style: TextStyle(
              color: c.muted,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      for (final item in done) _row(item, canEdit),
    ],
  );

  Widget _row(SharedListItem item, bool canEdit) => _ItemRow(
    key: ValueKey(item.id),
    item: item,
    canEdit: canEdit,
    editing: canEdit && _editing == item.id,
    onToggle: () => _lists.setChecked(_id, [item.id], !item.checked),
    onEdit: () => setState(() => _editing = item.id),
    onEdited: (text) {
      setState(() => _editing = null);
      if (text != null && text.trim().isNotEmpty && text.trim() != item.text) {
        _lists.setItemText(_id, item.id, text);
      }
    },
    onRemove: () => _remove([item]),
  );

  Widget _addField(DampColors c) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: TextField(
        controller: _add,
        focusNode: _addFocus,
        autofocus: widget.isNew,
        minLines: 1,
        maxLines: 4,
        keyboardType: TextInputType.text,
        textInputAction: TextInputAction.done,
        textCapitalization: TextCapitalization.sentences,
        onChanged: _onAddChanged,
        // Phones' keyboards: adds the item and keeps the keyboard up.
        onEditingComplete: () => _submit([_add.text]),
        decoration: InputDecoration(
          hintText: 'Add an item',
          filled: true,
          fillColor: c.input,
          isDense: true,
          prefixIcon: Icon(Icons.add, color: c.muted),
          suffixIcon: ListenableBuilder(
            listenable: _add,
            builder: (context, _) => _add.text.trim().isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Add',
                    icon: Icon(Icons.arrow_upward, color: c.accent),
                    onPressed: () => _submit([_add.text]),
                  ),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    ),
  );
}

class _ItemRow extends StatelessWidget {
  final SharedListItem item;
  final bool canEdit;
  final bool editing;
  final VoidCallback onToggle;
  final VoidCallback onEdit;

  /// The new text, or null when editing was cancelled.
  final ValueChanged<String?> onEdited;
  final VoidCallback onRemove;

  const _ItemRow({
    required this.item,
    required this.canEdit,
    required this.editing,
    required this.onToggle,
    required this.onEdit,
    required this.onEdited,
    required this.onRemove,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return HoverInk(
      borderRadius: BorderRadius.zero,
      onTap: canEdit && !editing ? onToggle : null,
      child: Padding(
        padding: const EdgeInsets.only(left: 6, right: 4),
        child: Row(
          children: [
            Checkbox(
              value: item.checked,
              onChanged: canEdit ? (_) => onToggle() : null,
              semanticLabel: item.text,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: editing
                  ? _ItemEditor(text: item.text, onDone: onEdited)
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        item.text,
                        style: TextStyle(
                          color: item.checked ? c.muted : c.text,
                          fontSize: 15,
                          decoration: item.checked
                              ? TextDecoration.lineThrough
                              : null,
                          decorationColor: c.muted,
                        ),
                      ),
                    ),
            ),
            if (canEdit && !editing) ...[
              IconButton(
                tooltip: 'Edit',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.edit_outlined, size: 18, color: c.muted),
                onPressed: onEdit,
              ),
              IconButton(
                tooltip: 'Remove',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close, size: 18, color: c.muted),
                onPressed: onRemove,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// An item's text while it's being changed. Enter or leaving the field
/// saves it.
class _ItemEditor extends StatefulWidget {
  final String text;
  final ValueChanged<String?> onDone;

  const _ItemEditor({required this.text, required this.onDone});

  @override
  State<_ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<_ItemEditor> {
  late final _text = TextEditingController(text: widget.text);
  final _focus = FocusNode();
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _finish();
    });
  }

  void _finish() {
    if (_done) return;
    _done = true;
    widget.onDone(_text.text);
  }

  @override
  void dispose() {
    _done = true;
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _text,
    focusNode: _focus,
    autofocus: true,
    textInputAction: TextInputAction.done,
    onSubmitted: (_) => _finish(),
    decoration: const InputDecoration(
      isDense: true,
      contentPadding: EdgeInsets.symmetric(vertical: 8),
    ),
  );
}

/// What the user should know about the lists: changes that aren't saved
/// yet, or older ones this device can't read.
class _Notices extends StatelessWidget {
  final RoomLists lists;

  const _Notices(this.lists);

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final problem = lists.saveProblem;
    final texts = [
      ?problem,
      if (lists.error != null && lists.lists.isNotEmpty && problem == null)
        "Couldn't check for changes. Showing the lists as last seen here.",
      if (lists.missingChanges)
        "Some changes can't be read on this device yet. They show up once "
            'someone who can read them has dampchat open.',
    ];
    if (texts.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.input,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 18, color: c.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              texts.join('\n'),
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for a list's name. Null when cancelled.
Future<String?> askListName(
  BuildContext context, {
  required String title,
  required String action,
  String initial = '',
}) => showDialog<String>(
  context: context,
  builder: (_) => _NameDialog(title: title, action: action, initial: initial),
);

class _NameDialog extends StatefulWidget {
  final String title;
  final String action;
  final String initial;

  const _NameDialog({
    required this.title,
    required this.action,
    required this.initial,
  });

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _ok() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: ListsState.maxNameLength,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(hintText: 'Groceries', counterText: ''),
      onSubmitted: (_) => _ok(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      ListenableBuilder(
        listenable: _name,
        builder: (context, _) => FilledButton(
          onPressed: _name.text.trim().isEmpty ? null : _ok,
          child: Text(widget.action),
        ),
      ),
    ],
  );
}
