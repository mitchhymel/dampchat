import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../diagnostics/app_log.dart';
import '../diagnostics/crash_report.dart';
import '../theme/dampchat_theme.dart';
import 'setting_anchor.dart';

/// Settings › Diagnostics: the last crash and the on-device log, so a user
/// with a problem can copy or save them and send them along by hand.
/// Nothing is ever sent automatically.
class DiagnosticsSettings extends StatelessWidget {
  const DiagnosticsSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final log = AppLog.instance;
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: const Text('Diagnostics'),
      ),
      body: ListenableBuilder(
        listenable: log,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                'If something goes wrong, this is what to send with your '
                'bug report. It stays on this device: dampchat never sends '
                'it anywhere. Messages, names, and user, room and server '
                'addresses are left out, and you can read everything before '
                'you share it.',
                style: TextStyle(color: c.muted),
              ),
            ),
            SettingAnchor(
              id: 'diagnostics.last-crash',
              child: _LastCrashCard(report: log.lastCrash),
            ),
            const SizedBox(height: 8),
            SettingAnchor(id: 'diagnostics.log', child: const _LogTile()),
            SettingAnchor(id: 'diagnostics.share', child: const _ShareTiles()),
            const Divider(),
            SettingAnchor(
              id: 'diagnostics.keep-log',
              child: SwitchListTile(
                value: log.enabled,
                onChanged: log.setEnabled,
                title: const Text('Keep a diagnostic log'),
                subtitle: Text(
                  !kIsWeb
                      ? 'Saves app events and errors to a file on this '
                            'device (up to about 1 MB). Turning it off '
                            'deletes the file; the last crash is still kept.'
                      : 'On the web the log only lasts until the tab is '
                            'closed.',
                ),
              ),
            ),
            SettingAnchor(
              id: 'diagnostics.verbose',
              child: SwitchListTile(
                value: log.verbose,
                onChanged: log.setVerbose,
                title: const Text('Detailed logging'),
                subtitle: const Text(
                  'Also log routine sync and encryption steps. Turn on while '
                  'reproducing a problem, then off again: the log fills up '
                  'faster.',
                ),
              ),
            ),
            if (log.folder != null)
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: const Text('Log folder'),
                subtitle: SelectableText(log.folder!),
              ),
          ],
        ),
      ),
    );
  }
}

class _LastCrashCard extends StatefulWidget {
  final CrashReport? report;

  const _LastCrashCard({required this.report});

  @override
  State<_LastCrashCard> createState() => _LastCrashCardState();
}

class _LastCrashCardState extends State<_LastCrashCard> {
  bool _showStack = false;

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final r = widget.report;
    if (r == null) {
      return ListTile(
        leading: Icon(Icons.check_circle_outline, color: c.success),
        title: const Text('Last crash'),
        subtitle: const Text('No crashes or uncaught errors recorded'),
      );
    }
    final mono = TextStyle(
      fontFamily: 'JetBrains Mono',
      fontSize: 12,
      color: c.text,
    );
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      color: c.card,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.error_outline, color: c.danger),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Last crash: ${r.kindLabel}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${_ago(r.time)} · ${_exact(r.time)}'
                        '${r.version.isEmpty ? '' : ' · ${r.version}'}',
                        style: TextStyle(color: c.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(r.summary, style: mono),
            if (r.context.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(r.context, style: TextStyle(color: c.muted)),
              ),
            if (_showStack && r.stack.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 8, right: 8),
                padding: const EdgeInsets.all(8),
                constraints: const BoxConstraints(maxHeight: 320),
                decoration: BoxDecoration(
                  color: c.input,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(r.stack, style: mono),
                ),
              ),
            Wrap(
              spacing: 4,
              children: [
                if (r.stack.isNotEmpty)
                  TextButton.icon(
                    icon: Icon(
                      _showStack ? Icons.expand_less : Icons.expand_more,
                    ),
                    label: Text(
                      _showStack ? 'Hide call stack' : 'Show call stack',
                    ),
                    onPressed: () => setState(() => _showStack = !_showStack),
                  ),
                TextButton.icon(
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy'),
                  onPressed: () => _copy(context, r.toText(), 'Crash copied'),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Dismiss'),
                  onPressed: AppLog.instance.clearLastCrash,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LogTile extends StatelessWidget {
  const _LogTile();

  @override
  Widget build(BuildContext context) {
    final log = AppLog.instance;
    return FutureBuilder<int>(
      // Re-read when the log changes (the parent rebuilds on every line).
      future: log.savedSize(),
      builder: (context, snapshot) {
        final size = snapshot.data ?? 0;
        final lines = log.recentLines.length;
        final detail = log.enabled && log.persistent
            ? '${_size(size)} saved · $lines lines since dampchat started'
            : '$lines lines since dampchat started';
        return ListTile(
          leading: const Icon(Icons.receipt_long_outlined),
          title: const Text('View log'),
          subtitle: Text(detail),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const LogViewerPage())),
        );
      },
    );
  }
}

class _ShareTiles extends StatelessWidget {
  const _ShareTiles();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.copy_all_outlined),
          title: const Text('Copy diagnostic report'),
          subtitle: const Text(
            'Version, platform, last crash and the log, ready to paste into '
            'a bug report or message',
          ),
          onTap: () async {
            final text = await AppLog.instance.buildReport();
            if (context.mounted) _copy(context, text, 'Report copied');
          },
        ),
        ListTile(
          leading: const Icon(Icons.save_alt),
          title: const Text('Save diagnostic report'),
          subtitle: const Text('Save it as a text file you can attach'),
          onTap: () => saveDiagnosticReport(context),
        ),
        ListTile(
          leading: const Icon(Icons.delete_sweep_outlined),
          title: const Text('Clear log'),
          onTap: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Clear the diagnostic log?'),
                content: const Text(
                  'This deletes the saved log. The last crash stays until you '
                  'dismiss it.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Clear'),
                  ),
                ],
              ),
            );
            if (ok == true) await AppLog.instance.clearLog();
          },
        ),
      ],
    );
  }
}

/// Saves the full report as a text file: a save dialog on desktop and
/// mobile, a download on web.
Future<void> saveDiagnosticReport(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final text = await AppLog.instance.buildReport();
    final now = DateTime.now();
    final name =
        'dampchat-diagnostics-${now.year}${_two(now.month)}${_two(now.day)}'
        '-${_two(now.hour)}${_two(now.minute)}.txt';
    final saved = await FilePicker.saveFile(
      fileName: name,
      bytes: Uint8List.fromList(utf8.encode(text)),
      mimeType: 'text/plain',
    );
    if (saved != null || kIsWeb) {
      messenger.showSnackBar(SnackBar(content: Text('Saved $name')));
    }
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text("Couldn't save the report: $e")),
    );
  }
}

/// The whole log, newest at the bottom, with a filter for errors.
class LogViewerPage extends StatefulWidget {
  const LogViewerPage({super.key});

  @override
  State<LogViewerPage> createState() => _LogViewerPageState();
}

enum _Filter { all, warnings, errors }

class _LogViewerPageState extends State<LogViewerPage> {
  late Future<List<String>> _entries = _load();
  _Filter _filter = _Filter.all;

  /// Splits the text into entries: a stamped first line plus its indented
  /// stack lines.
  Future<List<String>> _load() async {
    final text = await AppLog.instance.readAll();
    final entries = <String>[];
    for (final line in const LineSplitter().convert(text)) {
      if (line.isEmpty) continue;
      if (line.startsWith('    ') && entries.isNotEmpty) {
        entries[entries.length - 1] += '\n$line';
      } else {
        entries.add(line);
      }
    }
    return entries;
  }

  static String _level(String entry) =>
      entry.length > 24 ? entry.substring(24, 25) : '';

  bool _matches(String entry) => switch (_filter) {
    _Filter.all => true,
    _Filter.warnings => const {'W', 'E'}.contains(_level(entry)),
    _Filter.errors => _level(entry) == 'E',
  };

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: const Text('Diagnostic log'),
        actions: [
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => _entries = _load()),
          ),
          IconButton(
            tooltip: 'Copy report',
            icon: const Icon(Icons.copy_all_outlined),
            onPressed: () async {
              final text = await AppLog.instance.buildReport();
              if (context.mounted) _copy(context, text, 'Report copied');
            },
          ),
          IconButton(
            tooltip: 'Save report',
            icon: const Icon(Icons.save_alt),
            onPressed: () => saveDiagnosticReport(context),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: SegmentedButton<_Filter>(
              segments: const [
                ButtonSegment(value: _Filter.all, label: Text('All')),
                ButtonSegment(value: _Filter.warnings, label: Text('Warnings')),
                ButtonSegment(value: _Filter.errors, label: Text('Errors')),
              ],
              selected: {_filter},
              onSelectionChanged: (s) => setState(() => _filter = s.first),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<String>>(
              future: _entries,
              builder: (context, snapshot) {
                final all = snapshot.data;
                if (all == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                final shown = all.where(_matches).toList();
                if (shown.isEmpty) {
                  return Center(
                    child: Text(
                      'Nothing here',
                      style: TextStyle(color: c.muted),
                    ),
                  );
                }
                return SelectionArea(
                  child: ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final entry = shown[shown.length - 1 - i];
                      final level = _level(entry);
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          entry,
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 12,
                            color: switch (level) {
                              'E' => c.danger,
                              'W' => c.highlight,
                              _ => c.text,
                            },
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

void _copy(BuildContext context, String text, String done) {
  Clipboard.setData(ClipboardData(text: text));
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
}

String _two(int n) => n.toString().padLeft(2, '0');

String _exact(DateTime t) =>
    '${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}';

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'Just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

String _size(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}
