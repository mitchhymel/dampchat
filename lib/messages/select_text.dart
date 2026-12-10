import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../emotes/big_emoji.dart';
import '../formatting/formatted_body.dart';
import '../media/media_info.dart';
import '../theme/dampchat_theme.dart';
import 'message_row.dart';
import 'message_source.dart';
import 'message_text.dart';

/// Whether "Select text" makes sense for [event] (the event as shown, i.e.
/// after edits): a text message, or a file with a caption, that isn't just
/// a few big emoji.
bool canSelectText(Event event) {
  if (event.redacted || event.type != EventTypes.Message) return false;
  if (bigEmojiParts(event) != null) return false;
  return copyableText(event) != null || event.mediaCaption != null;
}

/// Opens [event]'s text on its own page where parts of it can be selected
/// with the platform's handles and copied. Phones and tablets use this:
/// there a long press on a message opens its actions instead of starting a
/// selection.
Future<void> showSelectText(
  BuildContext context,
  Event event,
  MessageListScope scope,
) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => SelectTextPage(event: event, scope: scope),
  ),
);

class SelectTextPage extends StatefulWidget {
  final Event event;
  final MessageListScope scope;

  const SelectTextPage({required this.event, required this.scope, super.key});

  @override
  State<SelectTextPage> createState() => _SelectTextPageState();
}

class _SelectTextPageState extends State<SelectTextPage> {
  final _area = GlobalKey<SelectionAreaState>();
  final _focus = FocusNode();

  Animation<double>? _routeAnimation;
  bool _selected = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Start with everything selected so the handles show straight away and
    // the user only has to drag them in to the part they want. Wait for the
    // page to finish sliding in, or the toolbar lands where the text was
    // mid-animation.
    final animation = ModalRoute.of(context)?.animation;
    if (animation == _routeAnimation) return;
    _routeAnimation?.removeStatusListener(_routeStatus);
    _routeAnimation = animation;
    if (animation == null || animation.isCompleted) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _selectAll());
    } else {
      animation.addStatusListener(_routeStatus);
    }
  }

  void _routeStatus(AnimationStatus status) {
    if (status.isCompleted) _selectAll();
  }

  void _selectAll() {
    if (!mounted || _selected) return;
    _selected = true;
    _focus.requestFocus();
    final region = _area.currentState?.selectableRegion;
    if (region == null) return;
    // The handles and toolbar need the selection's position, which the text
    // reports on the next frame, so select, then select again to show them.
    region.selectAll();
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) region.selectAll(SelectionChangedCause.toolbar);
      })
      ..scheduleFrame();
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_routeStatus);
    _focus.dispose();
    super.dispose();
  }

  Future<void> _copyAll() async {
    final display = widget.event.getDisplayEvent(widget.scope.timeline);
    final text = copyableText(display) ?? display.mediaCaption;
    if (text == null) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    // Android shows its own "Copied" toast.
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Copied')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final event = widget.event;
    final display = event.getDisplayEvent(widget.scope.timeline);
    final Widget body;
    if (copyableText(display) != null || isHtmlCaption(display)) {
      body = FormattedBody(event: display, selectable: false);
    } else {
      body = Text(
        display.mediaCaption ?? '',
        style: TextStyle(color: c.text, fontSize: 15, height: 1.35),
      );
    }
    return Scaffold(
      backgroundColor: c.chat,
      appBar: AppBar(
        backgroundColor: c.sidebar,
        title: const Text('Select text'),
        actions: [
          IconButton(
            tooltip: 'Copy all',
            icon: const Icon(Icons.copy_all_outlined),
            onPressed: _copyAll,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(top: 12, bottom: 24),
          children: [
            MessageInfoHeader(
              event: event,
              scope: widget.scope,
              onOpenSender: () => widget.scope.showSender(context, event),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: SelectionArea(key: _area, focusNode: _focus, child: body),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
              child: Text(
                'Drag the handles to change what is selected, or long-press '
                'a word to start from there.',
                style: TextStyle(color: c.muted, fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
