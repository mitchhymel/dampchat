// Stress test for the GIF picker grid (debug harness, not shipped).
//
// Run on Windows:
//   flutter run -d windows --release -t tool/gif_stress/main.dart \
//     --dart-define=KLIPY_API_KEY=<key>
//
// Loads KLIPY trending/search pages into the same grid the picker uses and
// scrolls it up and down fast, printing memory as it goes.
import 'dart:async';
import 'dart:io';

import 'package:dampchat/media/gif_picker.dart';
import 'package:dampchat/media/gif_player.dart';
import 'package:dampchat/media/gif_search.dart';
import 'package:dampchat/theme/dampchat_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

/// --dart-define=GIF_STRESS_STILL=true shows still frames instead.
const _still = bool.fromEnvironment('GIF_STRESS_STILL');

/// --dart-define=GIF_STRESS_OLD_GRID=true uses a plain GridView (no pause
/// while scrolling, default cache extent) for comparison.
const _oldGrid = bool.fromEnvironment('GIF_STRESS_OLD_GRID');

/// --dart-define=GIF_STRESS_PREVIEW=gif loads the .gif rendition of each
/// preview instead of the animated .webp; =player plays the .gif with
/// dampchat's own GifPlayer (as message GIFs are) instead of Image.
const _preview = String.fromEnvironment('GIF_STRESS_PREVIEW');

PickerGif _variant(PickerGif g) {
  if (_preview.isEmpty) return g;
  final gifFile = g.previewGif ?? g.preview;
  return PickerGif(
    slug: g.slug,
    title: g.title,
    preview: gifFile,
    still: g.still,
    gif: g.gif,
  );
}

final _bytes = <String, Future<Uint8List>>{};

class _PlayerCell extends StatelessWidget {
  final PickerGif gif;
  const _PlayerCell(this.gif);

  @override
  Widget build(BuildContext context) {
    final url = gif.preview.url.toString();
    return FutureBuilder<Uint8List>(
      future: _bytes[url] ??= http.readBytes(Uri.parse(url)),
      builder: (context, snap) =>
          snap.hasData ? GifPlayer(bytes: snap.data!) : const SizedBox.expand(),
    );
  }
}

/// --dart-define=GIF_STRESS_HOVER=N: cells animate only when "hovered", and
/// every Nth cell counts as hovered (N=0: none, as the picker on Windows
/// with the mouse outside it). Unset: every cell animates (the old picker).
/// --dart-define=GIF_STRESS_OLD_CELL=150: square cell size of the old grid
/// (GIF_STRESS_OLD_GRID=true), 150 as the picker had.
const _cell = int.fromEnvironment('GIF_STRESS_OLD_CELL', defaultValue: 150);

/// --dart-define=GIF_STRESS_COLUMN=260: widest column of the new grid (the
/// picker's default); 160 gives 3 columns in the 480 px harness.
const _column = int.fromEnvironment('GIF_STRESS_COLUMN', defaultValue: 260);

const _hoverEvery = int.fromEnvironment('GIF_STRESS_HOVER', defaultValue: -1);

Widget _cellFor(PickerGif g, int i) => _preview == 'player'
    ? _PlayerCell(g)
    : GifGridCell(
        gif: g,
        animate: !_still,
        onTap: () {},
        hoverOnly: _hoverEvery >= 0,
        hovered: _hoverEvery > 0 && i % _hoverEvery == 0,
      );

void main() => runApp(const _App());

class _App extends StatelessWidget {
  const _App();

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: ThemeData.dark().copyWith(extensions: const [DampColors.dark]),
    home: const Scaffold(body: _Stress()),
  );
}

class _Stress extends StatefulWidget {
  const _Stress();

  @override
  State<_Stress> createState() => _StressState();
}

class _StressState extends State<_Stress> {
  final _api = KlipyClient();
  final _scroll = ScrollController();
  final _gifs = <PickerGif>[];
  final _queries = ['', 'cat', 'dance', 'happy', 'wow', 'lol', 'dog', 'yes'];
  int _round = 0;
  String _status = '';

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  void _log(String s) {
    final rss = (ProcessInfo.currentRss / (1 << 20)).round();
    final cache = PaintingBinding.instance.imageCache;
    final line =
        '[gif_stress] $s rss=${rss}MB cache=${cache.currentSize}/'
        '${(cache.currentSizeBytes / (1 << 20)).round()}MB live=${cache.liveImageCount}';
    debugPrint(line);
    stderr.writeln(line);
    if (mounted) setState(() => _status = line);
  }

  Future<void> _run() async {
    await Future<void>.delayed(const Duration(seconds: 1));
    while (mounted) {
      final q = _queries[_round % _queries.length];
      _round++;
      setState(_gifs.clear);
      if (_scroll.hasClients) _scroll.jumpTo(0);
      for (var page = 1; page <= 6 && mounted; page++) {
        try {
          final p = q.isEmpty
              ? await _api.trending(page: page)
              : await _api.search(q, page: page);
          setState(() => _gifs.addAll(p.gifs.map(_variant)));
        } catch (e) {
          _log('load failed: $e');
          await Future<void>.delayed(const Duration(seconds: 5));
          continue;
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (!_scroll.hasClients) continue;
        await _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 1500),
          curve: Curves.linear,
        );
        await Future<void>.delayed(const Duration(seconds: 2));
        await _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 700),
          curve: Curves.linear,
        );
        await _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 700),
          curve: Curves.linear,
        );
        await Future<void>.delayed(const Duration(seconds: 2));
        _log('round=$_round q="$q" page=$page gifs=${_gifs.length}');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(_status, style: const TextStyle(fontSize: 11)),
      Expanded(
        child: Center(
          child: SizedBox(
            // The picker popover's size.
            width: 480,
            height: 520,
            child: _oldGrid
                ? GridView.builder(
                    controller: _scroll,
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: _cell.toDouble(),
                      mainAxisSpacing: 4,
                      crossAxisSpacing: 4,
                    ),
                    itemCount: _gifs.length,
                    itemBuilder: (context, i) => _cellFor(_gifs[i], i),
                  )
                : GifGrid(
                    controller: _scroll,
                    maxColumnWidth: _column.toDouble(),
                    aspects: [for (final g in _gifs) g.preview.aspect],
                    itemBuilder: (context, i) => _cellFor(_gifs[i], i),
                  ),
          ),
        ),
      ),
    ],
  );
}
