import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'native.dart';

/// Grid pictures, cached in memory. Requests are served newest first and at
/// most a few at a time, so fast scrolling loads what is on screen now.
class ThumbCache {
  ThumbCache._(this.size, this._capacity, this._parallel);

  /// Grid squares: the phone's own stored thumbnails, 256 px.
  static final instance = ThumbCache._(256, 700, 6);

  /// Big tiles and bubbles: the phone's stored 512 px thumbnails, which load
  /// in a few milliseconds, never a decode of the original photo.
  static final large = ThumbCache._(512, 150, 3);

  final int size;
  final int _capacity;
  final int _parallel;

  // ignore: prefer_collection_literals
  final _cache = LinkedHashMap<int, Uint8List>();
  final _waiting = <ThumbRequest>[];
  final _inFlight = <int, Future<Uint8List?>>{};
  int _running = 0;

  Uint8List? peek(int id) {
    final v = _cache.remove(id);
    if (v != null) _cache[id] = v;
    return v;
  }

  ThumbRequest request(int id) {
    final r = ThumbRequest(id);
    final hit = peek(id);
    if (hit != null) {
      r.completer.complete(hit);
      return r;
    }
    _waiting.add(r);
    _pump();
    return r;
  }

  void _pump() {
    while (_running < _parallel && _waiting.isNotEmpty) {
      final r = _waiting.removeLast();
      if (r.cancelled) continue;
      _running++;
      final f = _inFlight[r.id] ??= Native.thumb(r.id, size).catchError((_) => null);
      f
          .then((bytes) {
            _inFlight.remove(r.id);
            if (bytes != null) {
              _cache[r.id] = bytes;
              while (_cache.length > _capacity) {
                _cache.remove(_cache.keys.first);
              }
            }
            if (!r.completer.isCompleted) r.completer.complete(bytes);
          })
          .whenComplete(() {
            _running--;
            _pump();
          });
    }
  }
}

class ThumbRequest {
  ThumbRequest(this.id);
  final int id;
  bool cancelled = false;
  final completer = Completer<Uint8List?>();
}

class PhotoThumb extends StatefulWidget {
  const PhotoThumb(this.id, {super.key, this.fit = BoxFit.cover, this.background = true});
  final int id;
  final BoxFit fit;
  final bool background;

  @override
  State<PhotoThumb> createState() => _ThumbState();
}

class _ThumbState extends State<PhotoThumb> {
  Uint8List? _bytes;
  ThumbRequest? _req;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PhotoThumb old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) {
      _req?.cancelled = true;
      _bytes = null;
      _load();
    }
  }

  void _load() {
    final hit = ThumbCache.instance.peek(widget.id);
    if (hit != null) {
      _bytes = hit;
      return;
    }
    final id = widget.id;
    final req = _req = ThumbCache.instance.request(id);
    req.completer.future.then((b) {
      if (mounted && widget.id == id && b != null) setState(() => _bytes = b);
    });
  }

  @override
  void dispose() {
    _req?.cancelled = true;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = _bytes;
    final Widget bg = widget.background
        ? ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest)
        : const SizedBox.shrink();
    if (b == null) return bg;
    return Image.memory(
      b,
      fit: widget.fit,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      frameBuilder: (context, child, frame, sync) {
        if (sync) return child;
        return AnimatedOpacity(
          opacity: frame == null ? 0 : 1,
          duration: const Duration(milliseconds: 160),
          child: child,
        );
      },
      errorBuilder: (_, _, _) => bg,
    );
  }
}
