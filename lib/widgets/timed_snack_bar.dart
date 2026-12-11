import 'package:material_ui/material_ui.dart';

/// How long a [timedSnackBar] stays up by default.
const timedSnackBarDuration = Duration(seconds: 5);

/// The ScaffoldMessenger only starts a snackbar's timer once it has finished
/// sliding in, so the countdown bar runs this much longer to empty out at
/// the moment the snackbar starts to leave.
const _entranceTime = Duration(milliseconds: 250);

/// A snackbar that always goes away on its own after [duration], with a thin
/// bar under its text that shrinks to show how long it has left.
///
/// Material keeps a snackbar that has an [action] (such as Undo) on screen
/// until it is tapped or replaced, so this sets `persist: false` to make it
/// time out like any other.
SnackBar timedSnackBar({
  required Widget content,
  SnackBarAction? action,
  Duration duration = timedSnackBarDuration,
}) {
  return SnackBar(
    duration: duration,
    persist: false,
    action: action,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        content,
        const SizedBox(height: 10),
        _CountdownBar(duration: duration + _entranceTime),
      ],
    ),
  );
}

class _CountdownBar extends StatefulWidget {
  const _CountdownBar({required this.duration});

  final Duration duration;

  @override
  State<_CountdownBar> createState() => _CountdownBarState();
}

class _CountdownBarState extends State<_CountdownBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  )..reverse();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: ColoredBox(
        color: color.withValues(alpha: 0.2),
        child: SizedBox(
          height: 3,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: _controller.value,
              child: ColoredBox(color: color),
            ),
          ),
        ),
      ),
    );
  }
}
