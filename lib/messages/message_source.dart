import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../widgets/mxc_avatar.dart';
import 'message_editing.dart';
import 'message_row.dart';
import '../widgets/hover_ink.dart';

/// The exact moment of [time] in local time, e.g. "Tuesday, December 8,
/// 2026 at 16:43:12 CET" (or "4:43:12 PM" where the device uses a 12-hour
/// clock).
String exactTime(BuildContext context, DateTime time) {
  final local = MaterialLocalizations.of(context);
  final t = time.toLocal();
  final h24 = MediaQuery.alwaysUse24HourFormatOf(context);
  String two(int n) => n.toString().padLeft(2, '0');
  final clock = h24
      ? '${two(t.hour)}:${two(t.minute)}:${two(t.second)}'
      : '${t.hour % 12 == 0 ? 12 : t.hour % 12}:${two(t.minute)}:'
            '${two(t.second)} ${t.hour < 12 ? 'AM' : 'PM'}';
  return '${local.formatFullDate(t)} at $clock ${t.timeZoneName}';
}

/// The top of the message menu: who sent the message (name and Matrix ID)
/// and exactly when. Tapping it opens the sender's profile.
class MessageInfoHeader extends StatelessWidget {
  final Event event;
  final MessageListScope scope;
  final VoidCallback onOpenSender;

  const MessageInfoHeader({
    required this.event,
    required this.scope,
    required this.onOpenSender,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final sender = event.senderFromMemoryOrFallback;
    final name = sender.calcDisplayname();
    final edit = latestEdit(event, scope.timeline);
    final small = TextStyle(color: c.muted, fontSize: 12.5);
    return InkWell(
      mouseCursor: clickCursor,
      onTap: onOpenSender,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MxcAvatar(
              client: event.room.client,
              mxc: sender.avatarUrl,
              name: name,
              size: 40,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    event.senderId,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sent ${exactTime(context, event.originServerTs)}',
                    style: small,
                  ),
                  if (edit != null)
                    Text(
                      'Edited ${exactTime(context, edit.originServerTs)}',
                      style: small,
                    ),
                ],
              ),
            ),
            if (isEncrypted(event))
              Tooltip(
                message: 'End-to-end encrypted',
                child: Icon(Icons.lock_outline, size: 18, color: c.muted),
              ),
          ],
        ),
      ),
    );
  }
}

/// Whether [event] was sent encrypted (decrypted or not).
bool isEncrypted(Event event) =>
    event.type == EventTypes.Encrypted ||
    event.originalSource?.type == EventTypes.Encrypted;

/// [event] as JSON the way the homeserver sent it, minus the SDK's own
/// bookkeeping (send status and the stored encrypted original).
Map<String, Object?> eventSourceJson(Event event) =>
    Map<String, Object?>.from(event.toJson())
      ..remove('original_source')
      ..remove('status');

/// The payloads "View source" shows: the decrypted event first and the
/// encrypted original second, or the one event as it is when it wasn't
/// encrypted or couldn't be decrypted.
List<({String label, String json})> sourcePayloads(Event event) {
  const encoder = JsonEncoder.withIndent('  ');
  final original = event.originalSource;
  if (original != null && event.type != EventTypes.Encrypted) {
    return [
      (label: 'Decrypted', json: encoder.convert(eventSourceJson(event))),
      (label: 'Encrypted', json: encoder.convert(original.toJson())),
    ];
  }
  return [
    (
      label: event.type == EventTypes.Encrypted ? 'Encrypted' : 'Event',
      json: encoder.convert(eventSourceJson(event)),
    ),
  ];
}

/// Shows the event JSON behind a message: a dialog on wide windows, a full
/// screen page on phones.
Future<void> showMessageSource(BuildContext context, Event event) {
  final wide = MediaQuery.sizeOf(context).width >= 600;
  return showDialog<void>(
    context: context,
    builder: (context) => wide
        ? Dialog(
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760, maxHeight: 720),
              child: MessageSourceView(event: event),
            ),
          )
        : Dialog.fullscreen(
            child: SafeArea(child: MessageSourceView(event: event)),
          ),
  );
}

class MessageSourceView extends StatelessWidget {
  final Event event;

  const MessageSourceView({required this.event, super.key});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final payloads = sourcePayloads(event);
    final failed = event.type == EventTypes.Encrypted;
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'View source',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                SelectableText(
                  event.eventId,
                  style: TextStyle(color: c.muted, fontSize: 12.5),
                ),
                if (failed)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      "This message couldn't be decrypted, so only the "
                      'encrypted event is shown.',
                      style: TextStyle(color: c.muted, fontSize: 12.5),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close),
            color: c.muted,
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
    if (payloads.length == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(child: _JsonPane(json: payloads.single.json)),
        ],
      );
    }
    return DefaultTabController(
      length: payloads.length,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          TabBar(
            labelColor: c.text,
            unselectedLabelColor: c.muted,
            indicatorColor: c.accent,
            tabs: [
              for (final p in payloads)
                Tab(
                  icon: Icon(
                    p.label == 'Encrypted'
                        ? Icons.lock_outline
                        : Icons.lock_open_outlined,
                    size: 18,
                  ),
                  iconMargin: EdgeInsets.zero,
                  text: p.label,
                ),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [for (final p in payloads) _JsonPane(json: p.json)],
            ),
          ),
        ],
      ),
    );
  }
}

/// Selectable, scrollable JSON with a Copy button over its corner.
class _JsonPane extends StatefulWidget {
  final String json;

  const _JsonPane({required this.json});

  @override
  State<_JsonPane> createState() => _JsonPaneState();
}

class _JsonPaneState extends State<_JsonPane> {
  bool _copied = false;

  String get json => widget.json;

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: BoxDecoration(
        color: c.input,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SelectableText(
                  json,
                  style: TextStyle(
                    color: c.text,
                    fontFamily: 'monospace',
                    fontFamilyFallback: const [
                      'Consolas',
                      'Menlo',
                      'Courier New',
                    ],
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 6,
            right: 6,
            child: Material(
              color: c.sidebar,
              borderRadius: BorderRadius.circular(6),
              child: TextButton.icon(
                onPressed: () => _copy(context),
                icon: Icon(_copied ? Icons.check : Icons.copy, size: 16),
                label: Text(_copied ? 'Copied' : 'Copy'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
