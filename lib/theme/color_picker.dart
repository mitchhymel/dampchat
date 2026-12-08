import 'package:material_ui/material_ui.dart';

import 'dampchat_theme.dart';
import '../widgets/hover_ink.dart';

const _swatches = [
  Color(0xFF000000),
  Color(0xFF1E2327),
  Color(0xFF3A4249),
  Color(0xFF78909C),
  Color(0xFFBFC8CF),
  Color(0xFFFFFFFF),
  Color(0xFFE53935),
  Color(0xFFE0607E),
  Color(0xFFD81B60),
  Color(0xFFC77DBA),
  Color(0xFF8E6CEF),
  Color(0xFF5E35B1),
  Color(0xFF3A86FF),
  Color(0xFF1E88E5),
  Color(0xFF5BA4C9),
  Color(0xFF00ACC1),
  Color(0xFF2EC4B6),
  Color(0xFF00897B),
  Color(0xFF4CAF7A),
  Color(0xFF7CB342),
  Color(0xFFC0CA33),
  Color(0xFFFDD835),
  Color(0xFFFFB300),
  Color(0xFFF29E4C),
  Color(0xFFF4511E),
  Color(0xFF8D6E63),
];

/// Asks for a colour: hue, saturation and lightness sliders, a hex field
/// and a row of swatches. When [contrastWith] is given, shows how well
/// the colour reads against it. Null if cancelled.
Future<Color?> pickColor(
  BuildContext context, {
  required Color initial,
  String title = 'Pick a color',
  Color? contrastWith,
  String? contrastLabel,
  bool isBackground = false,
}) => showDialog<Color>(
  context: context,
  builder: (_) => _ColorPickerDialog(
    initial: initial,
    title: title,
    contrastWith: contrastWith,
    contrastLabel: contrastLabel,
    isBackground: isBackground,
  ),
);

class _ColorPickerDialog extends StatefulWidget {
  final Color initial;
  final String title;
  final Color? contrastWith;
  final String? contrastLabel;

  /// The colour is a background for [contrastWith] (sample text is drawn
  /// on it), rather than text drawn on [contrastWith].
  final bool isBackground;

  const _ColorPickerDialog({
    required this.initial,
    required this.title,
    this.contrastWith,
    this.contrastLabel,
    this.isBackground = false,
  });

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late HSLColor _hsl = HSLColor.fromColor(widget.initial.withValues(alpha: 1));
  late final _hex = TextEditingController(text: colorToHex(_color));

  Color get _color => _hsl.toColor();

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _set(HSLColor hsl, {bool fromHex = false}) {
    setState(() => _hsl = hsl);
    if (!fromHex) _hex.text = colorToHex(_color);
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final against = widget.contrastWith;
    final ratio = against == null ? null : contrastRatio(_color, against);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: _color,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: c.muted.withValues(alpha: 0.5)),
                    ),
                    alignment: Alignment.center,
                    child: against == null
                        ? null
                        : widget.isBackground
                        ? Text(
                            'Aa',
                            style: TextStyle(
                              color: against,
                              fontWeight: FontWeight.w700,
                            ),
                          )
                        : Container(
                            padding: const EdgeInsets.all(4),
                            color: against,
                            child: Text(
                              'Aa',
                              style: TextStyle(
                                color: _color,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextField(
                      controller: _hex,
                      decoration: const InputDecoration(
                        labelText: 'Hex',
                        hintText: '#2EC4B6',
                      ),
                      onChanged: (v) {
                        final parsed = parseHexColor(v);
                        if (parsed != null) {
                          _set(
                            HSLColor.fromColor(parsed.withValues(alpha: 1)),
                            fromHex: true,
                          );
                        }
                      },
                    ),
                  ),
                ],
              ),
              if (ratio != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '${widget.contrastLabel ?? 'Contrast'}: '
                    '${ratio.toStringAsFixed(1)}:1'
                    '${ratio < 3
                        ? ' (hard to read)'
                        : ratio < 4.5
                        ? ' (OK for big text)'
                        : ''}',
                    style: TextStyle(
                      color: ratio < 3 ? c.danger : c.muted,
                      fontSize: 12,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              _GradientSlider(
                label: 'Hue',
                value: _hsl.hue / 360,
                colors: [
                  for (var h = 0; h <= 360; h += 60)
                    HSLColor.fromAHSL(1, h.toDouble(), 0.8, 0.5).toColor(),
                ],
                onChanged: (v) => _set(_hsl.withHue(v * 360)),
              ),
              _GradientSlider(
                label: 'Saturation',
                value: _hsl.saturation,
                colors: [
                  _hsl.withSaturation(0).toColor(),
                  _hsl.withSaturation(1).toColor(),
                ],
                onChanged: (v) => _set(_hsl.withSaturation(v)),
              ),
              _GradientSlider(
                label: 'Lightness',
                value: _hsl.lightness,
                colors: [
                  _hsl.withLightness(0).toColor(),
                  _hsl.withLightness(0.5).toColor(),
                  _hsl.withLightness(1).toColor(),
                ],
                onChanged: (v) => _set(_hsl.withLightness(v)),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in _swatches)
                    InkWell(
                      mouseCursor: clickCursor,
                      onTap: () => _set(HSLColor.fromColor(s)),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: s,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: c.muted.withValues(alpha: 0.5),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _color),
          child: const Text('Use color'),
        ),
      ],
    );
  }
}

/// A slider drawn over a gradient strip of what it changes.
class _GradientSlider extends StatelessWidget {
  final String label;
  final double value;
  final List<Color> colors;
  final ValueChanged<double> onChanged;

  const _GradientSlider({
    required this.label,
    required this.value,
    required this.colors,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: c.muted, fontSize: 12)),
          SizedBox(
            height: 32,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  left: 12,
                  right: 12,
                  top: 11,
                  bottom: 11,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: colors),
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 0,
                    activeTrackColor: Colors.transparent,
                    inactiveTrackColor: Colors.transparent,
                    thumbColor: Colors.white,
                    overlayShape: SliderComponentShape.noOverlay,
                  ),
                  child: Slider(
                    value: value.clamp(0.0, 1.0),
                    onChanged: onChanged,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
