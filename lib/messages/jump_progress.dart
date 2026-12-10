import 'package:material_ui/material_ui.dart';

import '../theme/dampchat_theme.dart';

/// A small pill shown over the chat while it fetches an older message to
/// jump to (a pin, search result, reply or inbox item that isn't loaded
/// yet), so a slow jump doesn't look like the tap did nothing.
///
/// It fades in only after [delay], so jumps to messages already on hand
/// don't flash it. [onCancel] stops the jump and leaves the chat as it is.
class JumpProgressPill extends StatefulWidget {
  final bool visible;
  final VoidCallback onCancel;
  final Duration delay;

  const JumpProgressPill({
    required this.visible,
    required this.onCancel,
    this.delay = const Duration(milliseconds: 250),
    super.key,
  });

  @override
  State<JumpProgressPill> createState() => _JumpProgressPillState();
}

class _JumpProgressPillState extends State<JumpProgressPill> {
  bool _shown = false;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    if (widget.visible) _schedule();
  }

  @override
  void didUpdateWidget(JumpProgressPill old) {
    super.didUpdateWidget(old);
    if (widget.visible && !old.visible) _schedule();
    if (!widget.visible && old.visible) {
      _gen++;
      _shown = false;
    }
  }

  void _schedule() {
    final gen = ++_gen;
    Future<void>.delayed(widget.delay, () {
      if (mounted && gen == _gen && widget.visible) {
        setState(() => _shown = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final shown = _shown && widget.visible;
    return IgnorePointer(
      ignoring: !shown,
      child: AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: const Duration(milliseconds: 150),
        // No spinner ticking while hidden.
        child: TickerMode(
          enabled: shown,
          child: Semantics(
            liveRegion: true,
            label: 'Loading the message',
            child: Material(
              color: c.accent,
              elevation: 3,
              shape: const StadiumBorder(),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.onAccent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Loading message…',
                      style: TextStyle(
                        color: c.onAccent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 2),
                    IconButton(
                      tooltip: 'Cancel',
                      iconSize: 18,
                      visualDensity: VisualDensity.compact,
                      color: c.onAccent,
                      onPressed: widget.onCancel,
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
