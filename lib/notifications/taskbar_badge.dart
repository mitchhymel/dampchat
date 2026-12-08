import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

import '../calls/room_call.dart';
import 'notification_prefs.dart';

/// What the taskbar icon should show, worked out from the room list.
@immutable
class TaskbarBadgeState {
  /// Mentions, unread direct messages and invites: shown as a number.
  final int count;

  /// Every message that would notify (rooms set to "All messages" too),
  /// plus rooms marked unread and invites. Linux docks show this number.
  final int total;

  /// Whether to show a dot for unread messages that aren't in [count].
  final bool dot;

  /// The room of the call we're in, if any (and the call icon is on).
  final String? callRoom;

  const TaskbarBadgeState({
    this.count = 0,
    this.total = 0,
    this.dot = false,
    this.callRoom,
  });

  bool get isEmpty => count == 0 && !dot && callRoom == null;

  /// Read out by screen readers on the taskbar button.
  String get description {
    final parts = <String>[
      if (callRoom != null) 'In a call in $callRoom',
      if (count > 0)
        '$count unread ${count == 1 ? 'mention or message' : 'mentions or messages'}'
      else if (dot)
        'Unread messages',
    ];
    return parts.join(', ');
  }

  @override
  bool operator ==(Object other) =>
      other is TaskbarBadgeState &&
      other.count == count &&
      other.total == total &&
      other.dot == dot &&
      other.callRoom == callRoom;

  @override
  int get hashCode => Object.hash(count, total, dot, callRoom);
}

/// Works out the badge from the joined rooms. Follows the room list: a
/// room counts when its unread badge shows there, so muted rooms (and
/// rooms set to mentions only, for ordinary messages) don't. Mentions,
/// direct messages and invites get a number, like the red badges in the
/// room list; other unread rooms only a dot.
TaskbarBadgeState computeTaskbarBadge(
  Client client,
  TaskbarBadgeMode mode, {
  String? callRoom,
}) {
  var count = 0, total = 0;
  var dot = false;
  if (mode != TaskbarBadgeMode.off && client.isLogged()) {
    for (final room in client.rooms) {
      if (room.isSpace) continue;
      if (room.membership == Membership.invite) {
        count++;
        total++;
        continue;
      }
      if (room.membership != Membership.join) continue;
      if (room.pushRuleState == PushRuleState.dontNotify) continue;
      final notifications = room.notificationCount;
      final unread = notifications > 0
          ? notifications
          : (room.markedUnread ? 1 : 0);
      if (unread == 0) continue;
      total += unread;
      if (room.isDirectChat) {
        count += unread;
      } else if (room.highlightCount > 0) {
        count += room.highlightCount;
        if (notifications > room.highlightCount) dot = true;
      } else {
        dot = true;
      }
    }
    if (mode == TaskbarBadgeMode.mentions) {
      dot = false;
      total = count;
    }
  }
  return TaskbarBadgeState(
    count: count,
    total: total,
    dot: dot && count == 0,
    callRoom: callRoom,
  );
}

/// Keeps the app's taskbar (Windows) or dock (Linux) icon showing unread
/// messages and whether we're in a call.
///
/// - Windows: an overlay icon on the taskbar button (red count, red dot,
///   green call icon), drawn here and set natively through
///   ITaskbarList3::SetOverlayIcon (windows/runner/taskbar_badge.cpp).
/// - Linux: the count on docks that speak the Unity LauncherEntry D-Bus
///   API (Ubuntu Dock, Dash to Dock, KDE Plasma, Plank). Needs the
///   desktop entry installed. No dot or call icon: the API has neither.
class TaskbarBadge {
  final Client client;
  final NotificationPrefs prefs;

  TaskbarBadge({required this.client, required this.prefs});

  static const _channel = MethodChannel('dampchat/app');

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  /// Whether the call icon setting means anything here.
  static bool get supportsCallIcon =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  final _subs = <StreamSubscription>[];
  TaskbarBadgeState? _shown;
  Timer? _pending;
  bool _sending = false;
  bool _dirty = false;

  void start() {
    if (!isSupported) return;
    _subs
      ..add(client.onSync.stream.listen((_) => _schedule()))
      ..add(client.onLoginStateChanged.stream.listen((_) => _schedule()));
    RoomCall.active.addListener(_schedule);
    prefs.addListener(_schedule);
    _schedule();
  }

  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    RoomCall.active.removeListener(_schedule);
    prefs.removeListener(_schedule);
    _pending?.cancel();
  }

  // Syncs come in bursts; one update per burst is plenty.
  void _schedule() {
    _pending?.cancel();
    _pending = Timer(const Duration(milliseconds: 250), _update);
  }

  Future<void> _update() async {
    if (_sending) {
      _dirty = true;
      return;
    }
    final call = RoomCall.active.value;
    final state = computeTaskbarBadge(
      client,
      prefs.taskbarBadge,
      callRoom: call != null && prefs.taskbarCall && supportsCallIcon
          ? call.room.getLocalizedDisplayname()
          : null,
    );
    if (state == _shown) return;
    _sending = true;
    try {
      if (defaultTargetPlatform == TargetPlatform.windows) {
        await _setWindows(state);
      } else {
        await _channel.invokeMethod<void>('setLauncherBadge', {
          'count': state.total,
          'urgent': false,
        });
      }
      _shown = state;
    } catch (e, s) {
      Logs().w('Could not update the taskbar badge', e, s);
    } finally {
      _sending = false;
    }
    if (_dirty) {
      _dirty = false;
      _schedule();
    }
  }

  Future<void> _setWindows(TaskbarBadgeState state) async {
    if (state.isEmpty) {
      await _channel.invokeMethod<void>('setTaskbarBadge');
      return;
    }
    // Overlay icons are small-icon sized: 16 px at 100% scaling.
    final views = ui.PlatformDispatcher.instance.views;
    final ratio = views.isEmpty ? 1.0 : views.first.devicePixelRatio;
    final size = math.max(16, (16 * ratio).round());
    final image = await drawTaskbarBadge(state, size);
    final bytes = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    image.dispose();
    if (bytes == null) return;
    await _channel.invokeMethod<void>('setTaskbarBadge', {
      'rgba': bytes.buffer.asUint8List(
        bytes.offsetInBytes,
        bytes.lengthInBytes,
      ),
      'width': size,
      'height': size,
      'description': state.description,
    });
  }
}

const _badgeRed = Color(0xFFE5383B);
const _callGreen = Color(0xFF23A55A);

/// The overlay picture: a red count or dot, or a green call icon (with a
/// red dot when there's also something unread).
Future<ui.Image> drawTaskbarBadge(TaskbarBadgeState state, int size) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final s = size.toDouble();
  final center = Offset(s / 2, s / 2);
  // A thin dark edge keeps the badge readable on light and dark taskbars.
  final edge = Paint()..color = const Color(0x66000000);

  if (state.callRoom != null) {
    canvas.drawCircle(center, s / 2, edge);
    canvas.drawCircle(center, s / 2 - s / 16, Paint()..color = _callGreen);
    _drawGlyph(canvas, Icons.call, center, s * 0.62, Colors.white);
    if (state.count > 0 || state.dot) {
      final dotCenter = Offset(s * 0.8, s * 0.2);
      canvas.drawCircle(dotCenter, s * 0.22, edge);
      canvas.drawCircle(dotCenter, s * 0.17, Paint()..color = _badgeRed);
    }
  } else if (state.count > 0) {
    canvas.drawCircle(center, s / 2, edge);
    canvas.drawCircle(center, s / 2 - s / 16, Paint()..color = _badgeRed);
    final text = state.count > 9 ? '9+' : '${state.count}';
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: Colors.white,
          // Only drawn on Windows, whose UI font this is.
          fontFamily: 'Segoe UI',
          fontWeight: FontWeight.w800,
          fontSize: s * (text.length > 1 ? 0.56 : 0.72),
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
    painter.dispose();
  } else if (state.dot) {
    canvas.drawCircle(center, s * 0.36, edge);
    canvas.drawCircle(center, s * 0.36 - s / 16, Paint()..color = _badgeRed);
  }
  final picture = recorder.endRecording();
  return picture.toImage(size, size).whenComplete(picture.dispose);
}

void _drawGlyph(
  Canvas canvas,
  IconData icon,
  Offset center,
  double size,
  Color color,
) {
  final painter = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontSize: size,
        color: color,
        height: 1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
  painter.dispose();
}
