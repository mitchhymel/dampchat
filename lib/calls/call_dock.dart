import 'package:material_ui/material_ui.dart';

import '../home/layout_prefs.dart';
import '../widgets/hover_ink.dart';
import 'call_page.dart';
import 'room_call.dart';

/// The call docked in a panel right of the chat on wide windows, so the
/// room's messages stay in view. The call screen's "Move to side panel"
/// button docks it; "Full screen" here (or opening the call any other
/// way) brings the full call screen back.
class CallDock extends StatefulWidget {
  /// Whether the call should show docked (wide windows only; narrower ones
  /// fall back to the floating window).
  static final docked = ValueNotifier<bool>(false);

  /// True while a docked call is on screen, so the floating window hides.
  static final showing = ValueNotifier<bool>(false);

  /// Windows at least this wide can dock the call: the same width that
  /// puts side panels beside the chat (Settings › Appearance).
  static double get minWindowWidth => LayoutPrefs.panelsMinWidth.value;

  static const width = 380.0;

  final RoomCall session;

  /// Opens the call's room (the dock can show a call in another room).
  final VoidCallback onOpenRoom;

  const CallDock({required this.session, required this.onOpenRoom, super.key});

  @override
  State<CallDock> createState() => _CallDockState();
}

class _CallDockState extends State<CallDock> {
  /// Docks on screen (briefly two while one replaces another).
  static int _mounted = 0;

  static void _update() {
    // Not during the frame that builds the floating window.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      CallDock.showing.value = _mounted > 0;
    });
  }

  @override
  void initState() {
    super.initState();
    _mounted++;
    _update();
  }

  @override
  void dispose() {
    _mounted--;
    _update();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return ColoredBox(
      color: callBackground,
      child: Column(
        children: [
          ListenableBuilder(
            listenable: session,
            builder: (context, _) {
              final count = session.members.map((m) => m.userId).toSet().length;
              return SizedBox(
                height: 48,
                child: Row(
                  children: [
                    const SizedBox(width: 12),
                    const Icon(Icons.videocam, color: Colors.white70, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Tooltip(
                        message: 'Open this room',
                        child: InkWell(
                          mouseCursor: clickCursor,
                          onTap: widget.onOpenRoom,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                session.room.getLocalizedDisplayname(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                session.phase == CallPhase.connecting
                                    ? 'Connecting…'
                                    : session.reconnecting
                                    ? 'Reconnecting…'
                                    : '$count ${count == 1 ? 'person' : 'people'}',
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    RaisedHandsButton(session: session),
                    IconButton(
                      tooltip: 'Full screen',
                      color: Colors.white,
                      icon: const Icon(Icons.open_in_full, size: 20),
                      onPressed: () {
                        // CallPage undocks when it opens.
                        Navigator.of(
                          context,
                          rootNavigator: true,
                        ).push(CallPage.route(session));
                      },
                    ),
                  ],
                ),
              );
            },
          ),
          const Divider(height: 1, color: Colors.white12),
          Expanded(child: CallView(session: session, compact: true)),
        ],
      ),
    );
  }
}
