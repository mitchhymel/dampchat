import 'dart:async';
import 'dart:io' show File;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:path/path.dart' as p;

import '../theme/dampchat_theme.dart';
import 'attachment_sender.dart';

/// Whether drops come through the iOS runner's own channel (desktop_drop
/// has no iOS side).
bool get _iosDrop => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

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
  void initState() {
    super.initState();
    if (_iosDrop) _IosDrop.instance.add(this);
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    if (_iosDrop) _IosDrop.instance.remove(this);
    super.dispose();
  }

  /// Whether this target takes drops now: it has somewhere to send them
  /// and nothing covers it.
  bool get _enabled =>
      widget.onFiles != null && (ModalRoute.of(context)?.isCurrent ?? true);

  /// Whether [global] (logical pixels) is over this target.
  bool _contains(Offset global) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    return (box.localToGlobal(Offset.zero) & box.size).contains(global);
  }

  void _onDrop(DropDoneDetails details) {
    _send([
      for (final f in details.files)
        if (f is! DropItemDirectory)
          AttachmentSource(f.name, f.readAsBytes, length: f.length),
    ]);
  }

  void _send(List<AttachmentSource> files) {
    _setHovering(false);
    final onFiles = widget.onFiles;
    if (onFiles == null) return;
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
    final enabled = _enabled;
    if (_iosDrop) {
      // Whether any target is on is checked after this frame, once routes
      // have settled.
      _IosDrop.instance.scheduleUpdate();
      return Stack(
        children: [
          widget.child,
          if (_hovering && enabled)
            Positioned.fill(
              child: IgnorePointer(child: _DropOverlay(label: widget.label)),
            ),
        ],
      );
    }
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

/// iOS: the runner's UIDropInteraction on the Flutter view (dampchat/drop)
/// reports where a drag is and the files dropped, copied to a temporary
/// folder. This hands them to the [FileDropTarget] under the finger.
class _IosDrop {
  _IosDrop._() {
    _channel.setMethodCallHandler(_handle);
  }

  static final instance = _IosDrop._();

  static const _channel = MethodChannel('dampchat/drop');

  final _targets = <_FileDropTargetState>{};
  bool? _sentEnabled;
  bool _updateScheduled = false;

  void add(_FileDropTargetState t) {
    _targets.add(t);
    scheduleUpdate();
  }

  void remove(_FileDropTargetState t) {
    _targets.remove(t);
    scheduleUpdate();
  }

  /// Tells the runner whether to accept drags: only while a target is on,
  /// so elsewhere iOS shows that the app won't take them.
  void scheduleUpdate() {
    if (_updateScheduled) return;
    _updateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _updateScheduled = false;
      final enabled = _targets.any((t) => t.mounted && t._enabled);
      if (enabled == _sentEnabled) return;
      _sentEnabled = enabled;
      _channel.invokeMethod('setEnabled', enabled).catchError((Object e) {
        Logs().v('Drop setEnabled failed', e);
      });
    });
  }

  /// The target that takes a drop at [at]: the one under it, else the
  /// only one on (dropping on a header or the composer of a room).
  _FileDropTargetState? _targetAt(Offset at) {
    final on = [
      for (final t in _targets)
        if (t.mounted && t._enabled) t,
    ];
    for (final t in on.reversed) {
      if (t._contains(at)) return t;
    }
    return on.length == 1 ? on.single : null;
  }

  Future<void> _handle(MethodCall call) async {
    final args = call.arguments;
    Offset? at;
    if (args is Map) {
      final x = args['x'], y = args['y'];
      if (x is num && y is num) at = Offset(x.toDouble(), y.toDouble());
    }
    switch (call.method) {
      case 'over':
        final target = at == null ? null : _targetAt(at);
        for (final t in _targets) {
          if (t.mounted) t._setHovering(t == target);
        }
      case 'exit':
        for (final t in _targets) {
          if (t.mounted) t._setHovering(false);
        }
      case 'drop':
        final paths = args is Map ? args['paths'] : null;
        final target = at == null ? null : _targetAt(at);
        for (final t in _targets) {
          if (t.mounted && t != target) t._setHovering(false);
        }
        if (target == null || paths is! List) return;
        target._send([
          for (final path in paths.whereType<String>())
            AttachmentSource(
              p.basename(path),
              () => File(path).readAsBytes(),
              length: () => File(path).length(),
            ),
        ]);
    }
  }
}
