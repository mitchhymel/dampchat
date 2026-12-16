import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:url_launcher/url_launcher.dart';

import '../diagnostics/media_activity.dart';
import '../desktop/background_pause.dart';
import '../formatting/send_formatted.dart';
import '../settings/gif_provider_prefs.dart';
import '../settings/media_settings.dart';
import '../theme/dampchat_theme.dart';
import 'gif_search.dart';
import '../widgets/hover_ink.dart';
import '../messages/guarded_content.dart';

/// What the user picked, the search that found it, and the service it came
/// from (for the provider's share/sent trigger).
class PickedGif {
  final PickerGif gif;
  final String? query;
  final GifProvider? provider;

  const PickedGif(this.gif, this.query, [this.provider]);
}

/// Opens the GIF picker: trending GIFs, and a search box for the provider
/// chosen in Settings › Media (KLIPY or GIPHY). A dialog on wide windows, a
/// sheet from the bottom on phones, like the emoji picker.
///
/// [provider] overrides the chosen one (tests).
Future<PickedGif?> showGifPicker(
  BuildContext context, {
  required Client client,
  GifProvider? provider,
}) async {
  await GifProviderPrefs.instance.ensureLoaded();
  if (!context.mounted) return null;
  final c = DampColors.of(context);
  final wide = MediaQuery.sizeOf(context).width >= 600;
  final api = provider;
  if (wide) {
    return showDialog<PickedGif>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: c.sidebar,
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 480,
          height: 520,
          child: GifPicker(
            client: client,
            provider: api,
            onPicked: (gif) => Navigator.pop(context, gif),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<PickedGif>(
    context: context,
    backgroundColor: c.sidebar,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => Padding(
      // Keep the search field above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: GifPicker(
          client: client,
          provider: api,
          onPicked: (gif) => Navigator.pop(context, gif),
        ),
      ),
    ),
  );
}

class GifPicker extends StatefulWidget {
  final Client client;

  /// Fixed provider (tests); null follows Settings › Media.
  final GifProvider? provider;
  final ValueChanged<PickedGif> onPicked;

  const GifPicker({
    required this.client,
    required this.onPicked,
    this.provider,
    super.key,
  });

  @override
  State<GifPicker> createState() => _GifPickerState();
}

class _GifPickerState extends State<GifPicker> {
  final _prefs = GifProviderPrefs.instance;
  late GifProvider _api = widget.provider ?? _prefs.current();
  final _search = TextEditingController();
  final _keyField = TextEditingController();
  bool _savingKey = false;
  final _scroll = ScrollController();
  Timer? _debounce;

  /// The query the shown results are for ('' is trending).
  String _query = '';
  final _gifs = <PickerGif>[];
  int _page = 0;
  bool _hasNext = true;
  bool _loading = false;
  String? _error;

  /// Bumped per new query, so a slow older request can't land late.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeLoadMore);
    if (widget.provider == null) {
      _prefs.provider.addListener(_providerChanged);
      _prefs.giphyKey.addListener(_providerChanged);
    }
    if (_api.configured) _load();
  }

  /// The provider or key changed (here or in Settings): start over with it.
  void _providerChanged() {
    final next = _prefs.current();
    String? key(GifProvider p) => p is GiphyClient ? p.apiKey : null;
    if (next.id == _api.id && key(next) == key(_api)) return;
    setState(() => _api = next);
    _gifs.clear();
    _restart(_search.text.trim(), force: true);
  }

  @override
  void dispose() {
    _prefs.provider.removeListener(_providerChanged);
    _prefs.giphyKey.removeListener(_providerChanged);
    _debounce?.cancel();
    _keyField.dispose();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    // Waits for a pause in typing: test keys allow 100 calls an hour.
    _debounce = Timer(const Duration(milliseconds: 450), () {
      _restart(text.trim());
    });
    setState(() {});
  }

  void _restart(String query, {bool force = false}) {
    if (!force && query == _query && _gifs.isNotEmpty) return;
    _generation++;
    setState(() {
      _query = query;
      _gifs.clear();
      _page = 0;
      _hasNext = true;
      _loading = false;
      _error = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (_api.configured) _load();
  }

  Future<void> _load() async {
    if (_loading || !_hasNext || !_api.configured) return;
    final gen = _generation;
    setState(() => _loading = true);
    try {
      final next = _page + 1;
      final page = _query.isEmpty
          ? await _api.trending(page: next)
          : await _api.search(_query, page: next);
      if (!mounted || gen != _generation) return;
      setState(() {
        _gifs.addAll(page.gifs);
        _page = next;
        _hasNext = page.hasNext && page.gifs.isNotEmpty;
        _loading = false;
      });
    } catch (e) {
      Logs().w('GIF search failed', e);
      if (!mounted || gen != _generation) return;
      setState(() {
        _error = e is GifSearchException ? e.message : "Couldn't load GIFs.";
        _loading = false;
      });
    }
  }

  void _maybeLoadMore() {
    if (!_scroll.hasClients || _error != null) return;
    final pos = _scroll.position;
    if (pos.pixels > pos.maxScrollExtent - 600) _load();
  }

  void _pick(PickerGif gif) =>
      widget.onPicked(PickedGif(gif, _query.isEmpty ? null : _query, _api));

  Future<void> _saveKey() async {
    final key = _keyField.text.trim();
    if (key.isEmpty) return;
    setState(() => _savingKey = true);
    try {
      await _prefs.setGiphyKey(key);
      _keyField.clear();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't save the key: ${e.runtimeType}")),
        );
      }
    } finally {
      if (mounted) setState(() => _savingKey = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            controller: _search,
            enabled: _api.configured,
            autofocus: MediaQuery.sizeOf(context).width >= 600,
            onChanged: _onChanged,
            onSubmitted: (text) {
              _debounce?.cancel();
              _restart(text.trim());
            },
            textInputAction: TextInputAction.search,
            style: TextStyle(color: c.text),
            decoration: InputDecoration(
              // KLIPY requires this placeholder.
              hintText: _api.searchHint,
              hintStyle: TextStyle(color: c.muted),
              prefixIcon: Icon(Icons.search, color: c.muted),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: Icon(Icons.close, color: c.muted),
                      onPressed: () {
                        _search.clear();
                        _debounce?.cancel();
                        _restart('');
                      },
                    ),
              filled: true,
              fillColor: c.input,
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        if (_api.configured)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: Text(
              _query.isEmpty ? 'Trending' : 'Results for "$_query"',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: c.muted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        Expanded(child: _body(c)),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 16, 4),
          child: Row(
            children: [
              if (widget.provider == null) _providerMenu(c),
              const Spacer(),
              // Both KLIPY's and GIPHY's terms require this line.
              Text(
                _api.attribution,
                style: TextStyle(color: c.muted, fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Switches the provider for this device, same as Settings › Media.
  Widget _providerMenu(DampColors c) => PopupMenuButton<GifProviderId>(
    tooltip: 'GIF provider',
    initialValue: _api.id,
    onSelected: _prefs.setProvider,
    itemBuilder: (context) => [
      for (final id in GifProviderId.values)
        CheckedPopupMenuItem(
          value: id,
          checked: id == _api.id,
          child: Text(id.label),
        ),
    ],
    child: ClickCursor(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _api.id.label,
              style: TextStyle(
                color: c.muted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            Icon(Icons.arrow_drop_down, size: 16, color: c.muted),
          ],
        ),
      ),
    ),
  );

  Widget _body(DampColors c) {
    if (!_api.configured) {
      return switch (_api.id) {
        GifProviderId.giphy => _giphyKeyPrompt(c),
        GifProviderId.klipy => _Message(
          c,
          'This build has no KLIPY API key (build with '
          '--dart-define=KLIPY_API_KEY=<your key>). You can use GIPHY with '
          'your own key instead.',
          action: widget.provider == null
              ? TextButton(
                  onPressed: () => _prefs.setProvider(GifProviderId.giphy),
                  child: const Text('Use GIPHY'),
                )
              : null,
        ),
      };
    }
    if (_gifs.isEmpty) {
      if (_error != null) {
        return _Message(c, _error!, onRetry: () => _restart(_query));
      }
      if (_loading) {
        return Center(
          child: CircularProgressIndicator(strokeWidth: 2, color: c.muted),
        );
      }
      return _Message(c, 'No GIFs found');
    }
    return ListenableBuilder(
      // Settings › Media › Play all GIFs in the picker (Windows).
      listenable: _prefs.playAllInPicker,
      builder: (context, _) => _grid(c),
    );
  }

  Widget _grid(DampColors c) {
    return ValueListenableBuilder<MediaPrefs>(
      valueListenable: MediaPrefs.listenable(widget.client),
      builder: (context, prefs, _) => GifGrid(
        controller: _scroll,
        aspects: [for (final g in _gifs) g.preview.aspect],
        itemBuilder: (context, i) {
          final gif = _gifs[i];
          return GifGridCell(
            gif: gif,
            animate: prefs.autoplayGifs,
            onTap: () => _pick(gif),
          );
        },
        footer: !_hasNext
            ? null
            : _error != null
            ? Center(
                child: IconButton(
                  tooltip: 'Retry',
                  icon: Icon(Icons.refresh, color: c.muted),
                  onPressed: () {
                    setState(() => _error = null);
                    _load();
                  },
                ),
              )
            : Center(
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: c.muted,
                  ),
                ),
              ),
      ),
    );
  }
}

extension on _GifPickerState {
  /// GIPHY is chosen but there's no key: explain, link to GIPHY's dashboard
  /// and take the key right here.
  Widget _giphyKeyPrompt(DampColors c) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'GIPHY needs your own API key',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.text,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Create a free app on the GIPHY developer dashboard, choose '
              'API, and paste its key here. It stays on this device. Free '
              '(beta) keys allow 100 searches an hour.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Get a key from GIPHY'),
              onPressed: () => launchUrl(
                GiphyClient.dashboard,
                mode: LaunchMode.externalApplication,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _keyField,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              onSubmitted: (_) => _saveKey(),
              style: TextStyle(color: c.text),
              decoration: InputDecoration(
                hintText: 'GIPHY API key',
                hintStyle: TextStyle(color: c.muted),
                filled: true,
                fillColor: c.input,
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _savingKey ? null : _saveKey,
              child: const Text('Save key'),
            ),
            if (KlipyClient().configured) ...[
              const SizedBox(height: 4),
              TextButton(
                onPressed: () => _prefs.setProvider(GifProviderId.klipy),
                child: const Text('Use KLIPY instead'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// The picker's grid of GIFs: columns of GIFs at their own shapes (like
/// Discord's picker), so only about five or six are on screen at a time.
///
/// Many animated GIFs on screen while the grid scrolls and loads new ones
/// crashed the NVIDIA Direct3D driver on Windows (with Impeller and Skia
/// alike; still frames with the same churn were fine). So the grid shows few
/// cells, builds only the ones in view, decodes each at the size it is
/// shown, and pauses animation while scrolling and for a moment after.
class GifGrid extends StatefulWidget {
  final ScrollController controller;

  /// Width / height of each GIF, in order.
  final List<double> aspects;
  final IndexedWidgetBuilder itemBuilder;

  /// Shown under the last GIF (loading more, retry).
  final Widget? footer;

  /// Widest a column gets; the grid has at least two.
  final double maxColumnWidth;

  const GifGrid({
    required this.controller,
    required this.aspects,
    required this.itemBuilder,
    this.footer,
    this.maxColumnWidth = 260,
    super.key,
  });

  /// How long animation stays paused after scrolling stops.
  static const settle = Duration(milliseconds: 300);

  static const gap = 6.0;
  static const padding = EdgeInsets.fromLTRB(8, 0, 8, 8);
  static const footerHeight = 48.0;

  @override
  State<GifGrid> createState() => _GifGridState();
}

/// Where each cell of a [GifGrid] goes: every GIF joins the shortest of
/// [columns] columns, at its own aspect (kept between 1:2 and 2:1 so no
/// cell is a sliver). Returns the cells and the height of the tallest
/// column.
@visibleForTesting
({List<Rect> cells, double height}) gifMasonry(
  List<double> aspects,
  double width, {
  required int columns,
  double gap = GifGrid.gap,
}) {
  final colWidth = (width - gap * (columns - 1)) / columns;
  final heights = List<double>.filled(columns, 0);
  final cells = <Rect>[];
  for (final aspect in aspects) {
    var col = 0;
    for (var c = 1; c < columns; c++) {
      if (heights[c] < heights[col] - 0.5) col = c;
    }
    final a = aspect.isFinite && aspect > 0 ? aspect.clamp(0.5, 2.0) : 1.0;
    final h = colWidth / a;
    final top = heights[col] == 0 ? 0.0 : heights[col] + gap;
    cells.add(Rect.fromLTWH(col * (colWidth + gap), top, colWidth, h));
    heights[col] = top + h;
  }
  return (cells: cells, height: heights.fold(0.0, math.max));
}

class _GifGridState extends State<GifGrid> {
  bool _scrolling = false;
  Timer? _settle;

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (n is ScrollStartNotification ||
        (n is ScrollUpdateNotification && (n.scrollDelta ?? 0) != 0)) {
      _settle?.cancel();
      _settle = null;
      if (!_scrolling) setState(() => _scrolling = true);
    } else if (n is ScrollEndNotification && _scrolling) {
      _settle?.cancel();
      _settle = Timer(GifGrid.settle, () {
        if (mounted) setState(() => _scrolling = false);
      });
    }
    return false;
  }

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const pad = GifGrid.padding;
      final width = box.maxWidth - pad.horizontal;
      final columns = math.max(2, (width / widget.maxColumnWidth).ceil());
      final layout = gifMasonry(widget.aspects, width, columns: columns);
      final footer = widget.footer;
      final height =
          layout.height + (footer != null ? GifGrid.footerHeight : 0);
      return NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: SingleChildScrollView(
          controller: widget.controller,
          padding: pad,
          child: SizedBox(
            height: height,
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                // Only the cells in view are built, so only they animate.
                final ctl = widget.controller;
                final top = ctl.hasClients ? ctl.offset - pad.top : 0.0;
                final bottom = top + box.maxHeight;
                return Stack(
                  children: [
                    for (final (i, r) in layout.cells.indexed)
                      if (r.bottom > top && r.top < bottom)
                        Positioned.fromRect(
                          key: ValueKey(i),
                          rect: r,
                          // Per cell, not around the scroll view: that would
                          // also stop the scroll animation itself.
                          child: TickerMode(
                            // Image keeps its current frame while paused.
                            enabled: !_scrolling,
                            // And while the window is in the background.
                            child: PauseInBackground(
                              child: widget.itemBuilder(context, i),
                            ),
                          ),
                        ),
                    if (footer != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: layout.height,
                        height: GifGrid.footerHeight,
                        child: footer,
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    },
  );
}

/// Decode width for [file] shown with BoxFit.cover in a [cell] of device
/// pixels: the smallest width that still covers it, or null when the file
/// is already that small (or its size is unknown).
@visibleForTesting
int? gifDecodeWidth(GifFile file, Size cell) {
  if (file.width <= 0 || file.height <= 0 || cell.isEmpty) return null;
  final scale = math.max(cell.width / file.width, cell.height / file.height);
  if (scale >= 1) return null;
  return math.max(1, (file.width * scale).ceil());
}

/// Whether picker cells animate only while pointed at (or focused): on
/// Windows, unless the user turned on Settings › Media › Play all GIFs in
/// the picker (see [gifPickerRiskyPlatform]).
bool get gifPickerAnimatesOnHoverOnly =>
    gifPickerRiskyPlatform && !GifProviderPrefs.instance.playAllInPicker.value;

/// One GIF in the picker grid.
class GifGridCell extends StatefulWidget {
  final PickerGif gif;

  /// Autoplay is on (Settings › Media).
  final bool animate;
  final VoidCallback onTap;

  /// Only animate while hovered or focused; defaults to
  /// [gifPickerAnimatesOnHoverOnly].
  final bool? hoverOnly;

  /// Treat the cell as hovered (stress tests).
  final bool hovered;

  const GifGridCell({
    required this.gif,
    required this.animate,
    required this.onTap,
    this.hoverOnly,
    this.hovered = false,
    super.key,
  });

  @override
  State<GifGridCell> createState() => _GifGridCellState();
}

class _GifGridCellState extends State<GifGridCell> {
  bool _hover = false;
  bool _focus = false;
  final _shown = MediaActivityToken(ActiveMediaKind.pickerGif)..active = true;
  final _playing = MediaActivityToken(ActiveMediaKind.pickerGifPlaying);

  @override
  void dispose() {
    _shown.dispose();
    _playing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final gif = widget.gif;
    final hoverOnly = widget.hoverOnly ?? gifPickerAnimatesOnHoverOnly;
    final play =
        widget.animate && (!hoverOnly || _hover || _focus || widget.hovered);
    // Off-screen (TickerMode off) cells hold still, so don't count them.
    _playing.active = play && TickerMode.valuesOf(context).enabled;
    final file = play ? gif.preview : (gif.still ?? gif.preview);
    Widget image = LayoutBuilder(
      builder: (context, box) => Image.network(
        file.url.toString(),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        // Every frame of an animated GIF is a GPU texture: keep them no
        // bigger than the cell.
        cacheWidth: box.biggest.isFinite
            ? gifDecodeWidth(
                file,
                box.biggest * MediaQuery.devicePixelRatioOf(context),
              )
            : null,
        errorBuilder: (_, _, _) =>
            Icon(Icons.broken_image_outlined, color: c.muted),
      ),
    );
    // No still frame to show: hold the preview on its current frame.
    if (!play) image = TickerMode(enabled: false, child: image);
    return Tooltip(
      message: gif.title,
      waitDuration: const Duration(milliseconds: 600),
      child: Material(
        color: c.input,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: clickCursor,
          onTap: widget.onTap,
          onHover: hoverOnly ? (h) => setState(() => _hover = h) : null,
          onFocusChange: hoverOnly ? (f) => setState(() => _focus = f) : null,
          child: Semantics(
            label: gif.title.isEmpty ? 'GIF' : gif.title,
            button: true,
            child: image,
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final DampColors c;
  final String text;
  final VoidCallback? onRetry;
  final Widget? action;

  const _Message(this.c, this.text, {this.onRetry, this.action});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: c.muted),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ?action,
        ],
      ),
    ),
  );
}

/// Sends a picked GIF as its KLIPY or GIPHY link (neither provider's rules
/// allow re-hosting its media, so it isn't uploaded). dampchat shows a message
/// that is only a GIF link as the GIF itself.
Future<void> sendGifLink(
  BuildContext context,
  Room room,
  PickedGif picked, {
  MessageTarget target = MessageTarget.none,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final relatesTo = target.relatesTo;
  try {
    await room.sendEvent(
      GuardedContent({
        'msgtype': MessageTypes.Text,
        'body': picked.gif.gif.url.toString(),
        if (target.replyTo case final reply?
            when reply.senderId != room.client.userID)
          'm.mentions': {
            'user_ids': [reply.senderId],
          },
        'm.relates_to': ?relatesTo,
      }),
    );
    unawaited(
      (picked.provider ?? KlipyClient()).registerShare(
        picked.gif,
        query: picked.query,
      ),
    );
  } catch (e, s) {
    Logs().w('Sending GIF failed', e, s);
    messenger.showSnackBar(
      SnackBar(content: Text("Couldn't send the GIF: $e")),
    );
  }
}
