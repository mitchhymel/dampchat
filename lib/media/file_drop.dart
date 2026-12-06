import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/dampchat_theme.dart';
import 'attachment_sender.dart';

/// Lets files dragged in from the desktop (Explorer, Finder, a browser's
/// page) be dropped on [child] to send them, showing [label] over it
/// while a drag hovers. Folders are skipped. Turned off while another
/// page or dialog covers this one, so only what's visible takes the drop.
class FileDropTarget extends StatefulWidget {
  /// Sends the dropped files. Null turns dropping off (e.g. while editing).
  final Future<void> Function(List<AttachmentSource> files)? onFiles;

  /// What dropping does, e.g. "Send to #general".
  final String label;

  final Widget child;

  const FileDropTarget({
    required this.onFiles,
    required this.label,
    required this.child,
    super.key,
  });

  @override
  State<FileDropTarget> createState() => _FileDropTargetState();
}

class _FileDropTargetState extends State<FileDropTarget> {
  bool _hovering = false;

  /// Hides the overlay if drag updates stop without a drop or exit event
  /// (the web plugin fails on dragged links and text, for one).
  Timer? _watchdog;

  void _setHovering(bool v) {
    _watchdog?.cancel();
    if (v) {
      _watchdog = Timer(
        const Duration(milliseconds: 1500),
        () => _setHovering(false),
      );
    }
    if (v != _hovering && mounted) setState(() => _hovering = v);
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    super.dispose();
  }

  void _onDrop(DropDoneDetails details) {
    _setHovering(false);
    final onFiles = widget.onFiles;
    if (onFiles == null) return;
    final files = [
      for (final f in details.files)
        if (f is! DropItemDirectory)
          AttachmentSource(f.name, f.readAsBytes, length: f.length),
    ];
    if (files.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text("Folders can't be sent, only files.")),
      );
      return;
    }
    onFiles(files);
  }

  @override
  Widget build(BuildContext context) {
    final enabled =
        widget.onFiles != null && (ModalRoute.of(context)?.isCurrent ?? true);
    return DropTarget(
      enable: enabled,
      onDragEntered: (_) => _setHovering(true),
      onDragUpdated: (_) => _setHovering(true),
      onDragExited: (_) => _setHovering(false),
      onDragDone: _onDrop,
      child: Stack(
        children: [
          widget.child,
          if (_hovering && enabled)
            Positioned.fill(
              child: IgnorePointer(child: _DropOverlay(label: widget.label)),
            ),
        ],
      ),
    );
  }
}

class _DropOverlay extends StatelessWidget {
  final String label;

  const _DropOverlay({required this.label});

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Container(
      margin: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.chat.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.accent, width: 2),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.upload_file, size: 48, color: c.accent),
          const SizedBox(height: 12),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.text,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Drop files to upload them',
            style: TextStyle(color: c.muted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
