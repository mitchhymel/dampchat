import 'package:material_ui/material_ui.dart';

/// Only used on web.
class MusicEmbed extends StatelessWidget {
  final Uri uri;
  final double height;

  const MusicEmbed({required this.uri, required this.height, super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
