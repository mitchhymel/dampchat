import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../formatting/send_formatted.dart';
import '../settings/media_settings.dart';
import '../theme/dampchat_theme.dart';
import 'gif_search.dart';

/// What the user picked, and the search that found it (for KLIPY's share
/// trigger).
class PickedGif {
  final KlipyGif gif;
  final String? query;

  const PickedGif(this.gif, this.query);
}

/// Opens the GIF picker: trending GIFs, and a KLIPY search box. A dialog on
/// wide windows, a sheet from the bottom on phones, like the emoji picker.
Future<PickedGif?> showGifPicker(
  BuildContext context, {
  required Client client,
  KlipyClient? klipy,
}) {
  final c = DampColors.of(context);
  final wide = MediaQuery.sizeOf(context).width >= 600;
  final api = klipy ?? KlipyClient();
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
            klipy: api,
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
          klipy: api,
          onPicked: (gif) => Navigator.pop(context, gif),
        ),
      ),
    ),
  );
}

class GifPicker extends StatefulWidget {
  final Client client;
  final KlipyClient klipy;
  final ValueChanged<PickedGif> onPicked;

  const GifPicker({
    required this.client,
    required this.klipy,
    required this.onPicked,
    super.key,
  });

  @override
  State<GifPicker> createState() => _GifPickerState();
}

class _GifPickerState extends State<GifPicker> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;

  /// The query the shown results are for ('' is trending).
  String _query = '';
  final _gifs = <KlipyGif>[];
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
    if (widget.klipy.configured) _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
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

  void _restart(String query) {
    if (query == _query && _gifs.isNotEmpty) return;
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
    _load();
  }

  Future<void> _load() async {
    if (_loading || !_hasNext) return;
    final gen = _generation;
    setState(() => _loading = true);
    try {
      final next = _page + 1;
      final page = _query.isEmpty
          ? await widget.klipy.trending(page: next)
          : await widget.klipy.search(_query, page: next);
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

  void _pick(KlipyGif gif) =>
      widget.onPicked(PickedGif(gif, _query.isEmpty ? null : _query));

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
            enabled: widget.klipy.configured,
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
              hintText: 'Search KLIPY',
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
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Text(
            'Powered by KLIPY',
            textAlign: TextAlign.end,
            style: TextStyle(color: c.muted, fontSize: 11),
          ),
        ),
      ],
    );
  }

  Widget _body(DampColors c) {
    if (!widget.klipy.configured) {
      return _Message(
        c,
        'GIF search needs a KLIPY API key. Build with '
        '--dart-define=KLIPY_API_KEY=<your key>.',
      );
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
    return ValueListenableBuilder<MediaPrefs>(
      valueListenable: MediaPrefs.listenable(widget.client),
      builder: (context, prefs, _) => GridView.builder(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 150,
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
        ),
        itemCount: _gifs.length + (_hasNext ? 1 : 0),
        itemBuilder: (context, i) {
          if (i == _gifs.length) {
            if (_error != null) {
              return Center(
                child: IconButton(
                  tooltip: 'Retry',
                  icon: Icon(Icons.refresh, color: c.muted),
                  onPressed: () {
                    setState(() => _error = null);
                    _load();
                  },
                ),
              );
            }
            return Center(
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: c.muted,
                ),
              ),
            );
          }
          final gif = _gifs[i];
          return _GifCell(
            gif: gif,
            animate: prefs.autoplayGifs,
            onTap: () => _pick(gif),
          );
        },
      ),
    );
  }
}

class _GifCell extends StatelessWidget {
  final KlipyGif gif;
  final bool animate;
  final VoidCallback onTap;

  const _GifCell({
    required this.gif,
    required this.animate,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = DampColors.of(context);
    final file = animate ? gif.preview : (gif.still ?? gif.preview);
    return Tooltip(
      message: gif.title,
      waitDuration: const Duration(milliseconds: 600),
      child: Material(
        color: c.input,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Semantics(
            label: gif.title.isEmpty ? 'GIF' : gif.title,
            button: true,
            child: Image.network(
              file.url.toString(),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) =>
                  Icon(Icons.broken_image_outlined, color: c.muted),
            ),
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

  const _Message(this.c, this.text, {this.onRetry});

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
        ],
      ),
    ),
  );
}

/// Sends a picked GIF as its KLIPY link (KLIPY's rules don't allow
/// re-hosting its media, so it isn't uploaded). dampchat shows a message
/// that is only a GIF link as the GIF itself.
Future<void> sendGifLink(
  BuildContext context,
  Room room,
  PickedGif picked, {
  MessageTarget target = MessageTarget.none,
  KlipyClient? klipy,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final relatesTo = target.relatesTo;
  try {
    await room.sendEvent({
      'msgtype': MessageTypes.Text,
      'body': picked.gif.gif.url.toString(),
      if (target.replyTo case final reply?
          when reply.senderId != room.client.userID)
        'm.mentions': {
          'user_ids': [reply.senderId],
        },
      'm.relates_to': ?relatesTo,
    });
    unawaited(
      (klipy ?? KlipyClient()).registerShare(picked.gif, query: picked.query),
    );
  } catch (e, s) {
    Logs().w('Sending GIF failed', e, s);
    messenger.showSnackBar(
      SnackBar(content: Text("Couldn't send the GIF: $e")),
    );
  }
}
