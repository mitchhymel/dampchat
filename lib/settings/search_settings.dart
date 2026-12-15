import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../matrix/client_setup.dart';
import '../media/media_info.dart';
import '../search/index/history_index.dart';
import '../search/index/history_store.dart';
import '../theme/dampchat_theme.dart';
import 'setting_anchor.dart';

/// Settings › Search: the on-device copy of message history that search
/// reads ([HistoryIndex]), how far it has got, and how much space it and the
/// app's message cache take.
class SearchSettings extends StatefulWidget {
  final Client client;

  /// The index to show; [HistoryIndex.instance] when null.
  final HistoryIndex? index;

  const SearchSettings({required this.client, this.index, super.key});

  @override
  State<SearchSettings> createState() => _SearchSettingsState();
}

class _SearchSettingsState extends State<SearchSettings> {
  HistoryIndex? get _index => widget.index ?? HistoryIndex.instance;

  IndexStats? _stats;
  int? _indexBytes;
  int? _cacheBytes;
  Timer? _refresh;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    _index?.addListener(_changed);
    unawaited(_measure());
    // Numbers move while history is being saved.
    _refresh = Timer.periodic(const Duration(seconds: 3), (_) => _measure());
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _index?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _measure() async {
    final index = _index;
    if (index == null) return;
    final store = index.store;
    IndexStats? stats;
    try {
      stats = store == null ? null : await store.stats();
    } catch (_) {
      // Closed while deleting.
    }
    int? indexBytes, cacheBytes;
    try {
      indexBytes = await index.sizeOnDisk();
      if (!kIsWeb)
        cacheBytes = await databaseFilesSize(await sdkDatabasePath());
    } catch (e) {
      Logs().w('Could not measure storage', e);
    }
    if (!mounted) return;
    setState(() {
      _stats = stats;
      _indexBytes = indexBytes;
      _cacheBytes = cacheBytes;
    });
  }

  Future<void> _setEnabled(bool on) async {
    final index = _index;
    if (index == null) return;
    if (!on) {
      final ok = await _confirm(
        title: 'Stop saving message history?',
        body:
            'The history saved on this device is deleted. Search goes back '
            'to asking your server, and searching encrypted rooms a page at '
            'a time.',
        action: 'Turn off and delete',
      );
      if (!ok) return;
    }
    setState(() => _deleting = !on);
    await index.setEnabled(on);
    await _measure();
    if (mounted) setState(() => _deleting = false);
  }

  Future<void> _deleteAndRestart() async {
    final index = _index;
    if (index == null) return;
    final ok = await _confirm(
      title: 'Delete saved history?',
      body:
          'Everything saved for search on this device is deleted, then '
          'saved again from the server from scratch. Messages this device '
          'has no keys for stay unsearchable.',
      action: 'Delete and start over',
    );
    if (!ok) return;
    setState(() => _deleting = true);
    await index.deleteAll();
    await _measure();
    if (mounted) setState(() => _deleting = false);
  }

  Future<bool> _confirm({
    required String title,
    required String body,
    required String action,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final index = _index;
    final muted = TextStyle(color: c.muted, fontSize: 13);
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(backgroundColor: c.sidebar, title: const Text('Search')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          if (index == null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Saving message history for search isn\'t available in the '
                'web version. Search asks your server, and searches '
                'encrypted rooms a page at a time.',
                style: muted,
              ),
            )
          else ...[
            SettingAnchor(
              id: 'search.save-history',
              child: SwitchListTile(
                value: index.enabled,
                onChanged: _deleting ? null : _setEnabled,
                title: const Text('Save message history on this device'),
                subtitle: const Text(
                  'Downloads and decrypts every message in every room you '
                  'are in, so search covers all of it, encrypted rooms '
                  'too. The first run can take a while and use a lot of '
                  'data. Only this device keeps the copy.',
                ),
              ),
            ),
            if (index.enabled) ...[
              _Progress(index: index, stats: _stats),
              SettingAnchor(
                id: 'search.pause',
                child: SwitchListTile(
                  value: index.paused,
                  onChanged: index.complete ? null : (v) => index.setPaused(v),
                  title: const Text('Pause downloading older messages'),
                  subtitle: const Text(
                    'New messages are still saved. Downloading starts again '
                    'when you turn this off or restart the app.',
                  ),
                ),
              ),
            ],
            const _Heading('Storage on this device'),
            SettingAnchor(
              id: 'search.storage',
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.manage_search, color: c.muted),
                    title: const Text('Saved message history (for search)'),
                    subtitle: Text(
                      _stats == null
                          ? 'Nothing saved'
                          : '${_count(_stats!.messages)} messages'
                                '${_stats!.undecrypted > 0 ? ', ${_count(_stats!.undecrypted)} can\'t be decrypted' : ''}',
                    ),
                    trailing: Text(
                      _indexBytes == null ? '…' : formatBytes(_indexBytes!),
                      style: TextStyle(
                        color: c.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  ListTile(
                    leading: Icon(Icons.storage, color: c.muted),
                    title: const Text('Message cache'),
                    subtitle: const Text(
                      'Recent messages, keys and room state the app keeps '
                      'to start fast and work offline.',
                    ),
                    trailing: Text(
                      _cacheBytes == null ? '…' : formatBytes(_cacheBytes!),
                      style: TextStyle(
                        color: c.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (index.enabled)
              SettingAnchor(
                id: 'search.delete-history',
                child: ListTile(
                  leading: Icon(Icons.delete_outline, color: c.danger),
                  title: Text(
                    'Delete saved history and start over',
                    style: TextStyle(color: c.danger),
                  ),
                  subtitle: const Text(
                    'Frees the space, then downloads it again.',
                  ),
                  enabled: !_deleting,
                  onTap: _deleteAndRestart,
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Text(
                'Messages sent before this device had their keys can only be '
                'searched if your key backup has them (Settings › '
                'Encryption). They are tried again when new keys arrive.',
                style: muted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _count(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// "Saving history: 12 of 40 rooms done" with a bar.
class _Progress extends StatelessWidget {
  final HistoryIndex index;
  final IndexStats? stats;

  const _Progress({required this.index, required this.stats});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final total = index.roomsTotal;
    final done = index.roomsDone;
    final current = index.currentRoomId == null
        ? null
        : index.client.getRoomById(index.currentRoomId!);
    final oldest = stats?.oldest;
    final String headline;
    final String? detail;
    if (index.store == null) {
      headline = 'Starting…';
      detail = null;
    } else if (index.complete) {
      headline = 'All $total rooms are saved';
      detail = oldest == null
          ? null
          : 'Back to ${MaterialLocalizations.of(context).formatMediumDate(oldest)}. '
                'New messages are added as they arrive.';
    } else {
      headline = index.paused
          ? 'Paused: $done of $total rooms saved'
          : 'Saving history: $done of $total rooms done';
      final parts = [
        if (current != null && index.running && !index.paused)
          'Now reading ${current.getLocalizedDisplayname()}',
        if (oldest != null)
          'oldest so far ${MaterialLocalizations.of(context).formatMediumDate(oldest)}',
        if (index.lastError != null)
          'stopped by an error, trying again in a minute',
      ];
      detail = parts.isEmpty ? null : '${parts.join(', ')}.';
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            headline,
            style: TextStyle(color: c.text, fontWeight: FontWeight.w600),
          ),
          if (detail != null) ...[
            const SizedBox(height: 2),
            Text(detail, style: TextStyle(color: c.muted, fontSize: 13)),
          ],
          if (!index.complete && total > 0) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: done / total,
              backgroundColor: c.input,
              color: c.accent,
            ),
          ],
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;

  const _Heading(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        text,
        style: TextStyle(
          color: DampColors.of(context).accent,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
