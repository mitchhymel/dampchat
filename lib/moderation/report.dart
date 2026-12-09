import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';

/// What is being reported to the homeserver's admins (spec "Reporting
/// content" module): one message, a whole room, or a user.
sealed class ReportTarget {
  const ReportTarget();
}

class ReportMessage extends ReportTarget {
  final Event event;
  const ReportMessage(this.event);
}

class ReportRoom extends ReportTarget {
  final Room room;
  const ReportRoom(this.room);
}

class ReportUser extends ReportTarget {
  final Client client;
  final String userId;
  final String? displayName;
  const ReportUser(this.client, this.userId, {this.displayName});
}

/// Quick reasons offered as chips; the text field can say more.
const reportReasons = [
  'Spam',
  'Harassment or abuse',
  'Illegal content',
  'Explicit content',
  'Impersonation',
];

/// The reason sent to the server: the picked category, then the user's
/// own words. Rooms and users require a reason, so it's never empty there.
String reportReasonText(String? category, String details) {
  final d = details.trim();
  if (category == null) return d;
  if (d.isEmpty) return category;
  return '$category: $d';
}

/// Asks why, then sends the report. [onReported] can follow up (say, offer
/// to ignore the sender). Shows a snackbar either way.
Future<void> showReportDialog(BuildContext context, ReportTarget target) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await showDialog<_ReportResult>(
    context: context,
    builder: (_) => _ReportDialog(target: target),
  );
  if (result == null) return;
  try {
    switch (target) {
      case ReportMessage(:final event):
        await event.room.client.reportEvent(
          event.room.id,
          event.eventId,
          reason: result.reason.isEmpty ? null : result.reason,
        );
        if (result.ignore) {
          await event.room.client.ignoreUser(event.senderId, leaveRooms: false);
        }
      case ReportRoom(:final room):
        await room.client.reportRoom(room.id, result.reason);
        if (result.leave) await room.leave();
      case ReportUser(:final client, :final userId):
        await client.reportUser(userId, result.reason);
        if (result.ignore) {
          await client.ignoreUser(userId, leaveRooms: false);
        }
    }
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Reported. Your homeserver\'s admins will review it.'),
      ),
    );
  } on MatrixException catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          e.error == MatrixError.M_UNRECOGNIZED
              ? "Your homeserver doesn't accept this kind of report yet."
              : 'Could not send the report: ${e.errorMessage}',
        ),
      ),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Could not send the report: $e')),
    );
  }
}

class _ReportResult {
  final String reason;
  final bool ignore;
  final bool leave;
  const _ReportResult(this.reason, {this.ignore = false, this.leave = false});
}

class _ReportDialog extends StatefulWidget {
  final ReportTarget target;
  const _ReportDialog({required this.target});

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  final _details = TextEditingController();
  String? _category;
  bool _ignore = false;
  bool _leave = false;

  @override
  void initState() {
    super.initState();
    _details.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  /// Messages may be reported without a reason; rooms and users need one.
  bool get _reasonRequired => widget.target is! ReportMessage;

  String get _reason => reportReasonText(_category, _details.text);

  bool get _canSend => !_reasonRequired || _reason.isNotEmpty;

  void _send() {
    if (!_canSend) return;
    Navigator.pop(
      context,
      _ReportResult(_reason, ignore: _ignore, leave: _leave),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final (title, body, ignoreLabel) = switch (widget.target) {
      ReportMessage(:final event) => (
        'Report message',
        'Sends this message to the admins of your homeserver '
            '(${event.room.client.userID?.domain ?? 'your server'}). '
            'The sender is not told.',
        'Also ignore ${event.senderFromMemoryOrFallback.calcDisplayname()}',
      ),
      ReportRoom(:final room) => (
        'Report ${room.isSpace ? 'space' : 'room'}',
        'Tells your homeserver\'s admins about '
            '${room.getLocalizedDisplayname()}. Nobody in it is told.',
        null,
      ),
      ReportUser(:final userId, :final displayName) => (
        'Report ${displayName ?? userId}',
        'Tells your homeserver\'s admins about $userId. They are not told.',
        'Also ignore them',
      ),
    };
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(body),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final r in reportReasons)
                    ChoiceChip(
                      label: Text(r),
                      selected: _category == r,
                      onSelected: (on) =>
                          setState(() => _category = on ? r : null),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _details,
                autofocus: true,
                maxLines: 3,
                minLines: 1,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText: _reasonRequired
                      ? 'What\'s wrong?'
                      : 'What\'s wrong? (optional)',
                ),
              ),
              if (ignoreLabel != null)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _ignore,
                  onChanged: (v) => setState(() => _ignore = v ?? false),
                  title: Text(ignoreLabel),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              if (widget.target case ReportRoom(:final room)
                  when room.membership == Membership.join)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _leave,
                  onChanged: (v) => setState(() => _leave = v ?? false),
                  title: Text('Also leave ${room.isSpace ? 'space' : 'room'}'),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.danger),
          onPressed: _canSend ? _send : null,
          child: const Text('Report'),
        ),
      ],
    );
  }
}
