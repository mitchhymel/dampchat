import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';

import '../theme/dampchat_theme.dart';
import '../widgets/hover_ink.dart';

/// Nudges the user to verify this session (or set up a backup) while it
/// can't read the account's encrypted history. Rechecks after each sync so
/// it disappears once verification or recovery finishes.
class EncryptionBanner extends StatefulWidget {
  final Client client;
  final VoidCallback onTap;

  const EncryptionBanner({
    required this.client,
    required this.onTap,
    super.key,
  });

  @override
  State<EncryptionBanner> createState() => _EncryptionBannerState();
}

class _EncryptionBannerState extends State<EncryptionBanner> {
  StreamSubscription? _syncSub;
  ({bool initialized, bool connected})? _state;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _syncSub = widget.client.onSync.stream.listen((_) => _check());
    _check();
  }

  @override
  void dispose() {
    _syncSub?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_checking || (_state?.connected ?? false)) return;
    _checking = true;
    try {
      final s = await widget.client.getCryptoIdentityState();
      if (mounted) {
        setState(
          () => _state = (initialized: s.initialized, connected: s.connected),
        );
      }
    } catch (e, s) {
      Logs().w('[EncryptionBanner] state check failed', e, s);
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (state == null || state.connected) return const SizedBox.shrink();
    final c = DampColors.of(context);
    return Material(
      color: c.accent,
      child: InkWell(
        mouseCursor: clickCursor,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.key, size: 18, color: c.onAccent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  state.initialized
                      ? 'Verify this session to read older messages'
                      : 'Set up secure backup for your messages',
                  style: TextStyle(
                    color: c.onAccent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(Icons.chevron_right, color: c.onAccent),
            ],
          ),
        ),
      ),
    );
  }
}
