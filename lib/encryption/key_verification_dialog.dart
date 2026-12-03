import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';

/// Walks through an emoji (SAS) verification with another session, either
/// one we started or an incoming request. QR codes are not offered, so the
/// other side always lands on emoji comparison.
class KeyVerificationDialog extends StatefulWidget {
  final KeyVerification request;

  const KeyVerificationDialog({required this.request, super.key});

  static Future<void> show(BuildContext context, KeyVerification request) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => KeyVerificationDialog(request: request),
    );
  }

  @override
  State<KeyVerificationDialog> createState() => _KeyVerificationDialogState();
}

class _KeyVerificationDialogState extends State<KeyVerificationDialog> {
  final _recoveryKey = TextEditingController();
  bool _busy = false;
  String? _error;

  KeyVerification get request => widget.request;

  @override
  void initState() {
    super.initState();
    request.onUpdate = () {
      if (mounted) setState(() {});
    };
  }

  @override
  void dispose() {
    request.onUpdate = null;
    _recoveryKey.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _decline() async {
    await request.rejectVerification();
    if (mounted) Navigator.of(context).pop();
  }

  void _close() {
    if (!request.isDone) request.cancel();
    Navigator.of(context).pop();
  }

  String get _otherSide {
    final client = request.client;
    if (request.userId == client.userID) {
      final device =
          client.userDeviceKeys[client.userID]?.deviceKeys[request.deviceId];
      return device?.deviceDisplayName ??
          request.deviceId ??
          'your other session';
    }
    return request.userId;
  }

  @override
  Widget build(BuildContext context) {
    final (title, body, actions) = switch (request.state) {
      KeyVerificationState.askSSSS => (
        'Unlock this session',
        _askSsss(),
        [
          TextButton(
            onPressed: _busy
                ? null
                : () => _run(() => request.openSSSS(skip: true)),
            child: const Text('Skip'),
          ),
          FilledButton(
            onPressed: _busy
                ? null
                : () => _run(
                    () => request.openSSSS(
                      keyOrPassphrase: _recoveryKey.text.trim(),
                    ),
                  ),
            child: const Text('Unlock'),
          ),
        ],
      ),
      KeyVerificationState.askAccept => (
        'Verification request',
        Text('$_otherSide wants to verify this session.'),
        [
          TextButton(
            onPressed: _busy ? null : _decline,
            child: const Text('Decline'),
          ),
          FilledButton(
            onPressed: _busy ? null : () => _run(request.acceptVerification),
            child: const Text('Accept'),
          ),
        ],
      ),
      KeyVerificationState.askChoice => (
        'Compare emoji',
        const Text(
          'Both sessions are ready. Start an emoji comparison to finish '
          'verifying.',
        ),
        [
          TextButton(onPressed: _close, child: const Text('Cancel')),
          FilledButton(
            onPressed:
                _busy || !request.possibleMethods.contains(EventTypes.Sas)
                ? null
                : () =>
                      _run(() => request.continueVerification(EventTypes.Sas)),
            child: const Text('Start'),
          ),
        ],
      ),
      KeyVerificationState.askSas => (
        'Do these match?',
        _sas(context),
        [
          TextButton(
            onPressed: _busy ? null : () => _run(request.rejectSas),
            child: const Text("They don't match"),
          ),
          FilledButton(
            onPressed: _busy ? null : () => _run(request.acceptSas),
            child: const Text('They match'),
          ),
        ],
      ),
      KeyVerificationState.done => (
        'Verified',
        Row(
          children: [
            Icon(Icons.verified, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                request.userId == request.client.userID
                    ? 'This session is verified. Older messages will unlock '
                          'as your keys arrive.'
                    : '$_otherSide is verified.',
              ),
            ),
          ],
        ),
        [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
      KeyVerificationState.error => (
        'Verification stopped',
        Text(
          request.canceledCode == 'm.mismatched_sas'
              ? "The emoji didn't match, so nothing was verified."
              : 'The verification was canceled'
                    '${request.canceledReason != null ? ' (${request.canceledReason})' : ''}.',
        ),
        [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
      // waitingAccept, waitingSas, and the QR states we never advertise.
      _ => (
        'Verifying',
        Row(
          children: [
            const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                request.state == KeyVerificationState.waitingSas
                    ? 'Waiting for $_otherSide to confirm…'
                    : 'Waiting for $_otherSide to accept. Open your other '
                          'session (for example Element) and accept the '
                          'request there.',
              ),
            ),
          ],
        ),
        [TextButton(onPressed: _close, child: const Text('Cancel'))],
      ),
    };

    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            body,
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: actions,
    );
  }

  Widget _askSsss() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Enter your recovery key or passphrase so this session can sign the '
          'one you verify, or skip to verify without it.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _recoveryKey,
          obscureText: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Recovery key or passphrase',
          ),
        ),
      ],
    );
  }

  Widget _sas(BuildContext context) {
    final theme = Theme.of(context);
    final useEmoji = request.sasTypes.contains('emoji');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          useEmoji
              ? 'Check that $_otherSide shows the same emoji in the same order.'
              : 'Check that $_otherSide shows the same numbers.',
        ),
        const SizedBox(height: 16),
        if (useEmoji)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final emoji in request.sasEmojis)
                SizedBox(
                  width: 72,
                  child: Column(
                    children: [
                      Text(emoji.emoji, style: const TextStyle(fontSize: 36)),
                      Text(
                        emoji.name,
                        style: theme.textTheme.labelSmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
            ],
          )
        else
          Text(
            request.sasNumbers.join('  '),
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium,
          ),
      ],
    );
  }
}
