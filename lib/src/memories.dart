// Memories on top of the photos: a colourful card for each year back, with
// a photo cut into the number of years, and a card for each named person
// "over the years". A tap plays it as a story.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'format.dart';
import 'glass.dart';
import 'model.dart';
import 'obsidian.dart';
import 'people.dart';
import 'story.dart';
import 'thumbs.dart';

String yearsAgo(int y) => switch (y) {
  1 => 'לפני שנה',
  2 => 'לפני שנתיים',
  _ => 'לפני $y שנים',
};

class MemoriesStrip extends StatelessWidget {
  const MemoriesStrip({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: model, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final m = model;
    final now = DateTime.now();
    final byYear = <int, List<int>>{};
    for (final id in m.memories) {
      final d = m.dateOf(id);
      if (d == null) continue;
      final ago = now.year - d.year;
      if (ago <= 0) continue;
      byYear.putIfAbsent(ago, () => []).add(id);
    }
    final years = byYear.keys.toList()..sort();
    // People with photos from at least two years.
    final growing = <(PersonInfo, List<int>)>[];
    for (final p in m.people.people) {
      if (p.photos.length < 4) continue;
      final dated = [
        for (final id in p.photos)
          if (m.dateOf(id) != null) id,
      ]..sort((a, b) => m.dateOf(a)!.compareTo(m.dateOf(b)!));
      if (dated.isEmpty) continue;
      if (m.dateOf(dated.last)!.year - m.dateOf(dated.first)!.year < 1) continue;
      growing.add((p, dated));
    }
    growing.sort((a, b) => b.$1.count.compareTo(a.$1.count));
    final items = <_Memory>[];
    for (final (p, ids) in growing.take(2)) {
      items.add(
        _Memory(
          cover: p.cover.photo,
          focus: p.cover.focus,
          title: p.name,
          pill: '${count(p.count)} רגעים · לאורך השנים',
          onTap: () => openStory(
            context,
            byYears(ids),
            title: '${p.name} לאורך השנים',
            subtitle: '${m.dateOf(ids.first)!.year}–${m.dateOf(ids.last)!.year}',
          ),
        ),
      );
    }
    for (final y in years) {
      final ids = byYear[y]!..sort((a, b) => m.dateOf(a)!.compareTo(m.dateOf(b)!));
      final d = m.dateOf(ids.first)!;
      items.add(
        _Memory(
          cover: ids[ids.length ~/ 2],
          title: '${yearsAgo(y)} · ${count(ids.length)} תמונות',
          onTap: () => openStory(
            context,
            spread(ids, 30),
            title: yearsAgo(y),
            subtitle: '${d.day} ב${hebrewMonths[d.month - 1]} ${d.year}',
          ),
        ),
      );
    }
    if (items.isEmpty) return const SizedBox.shrink();
    // Two, placed and shaped as in gil's design (measured on a phone 360
    // wide): the person big on the right, the year smaller on the left.
    if (items.length > 2) items.removeRange(2, items.length);
    final k = MediaQuery.sizeOf(context).width / 360;
    return SizedBox(
      height: height * k,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Positioned(left: -60, right: -60, top: -90, bottom: -90, child: Ambience(radius: 0.5)),
          if (items.length > 1)
            Positioned(
              left: 19.4 * k,
              top: 54.1 * k,
              width: 143.2 * k,
              height: 146.8 * k,
              child: _MemoryBlob(item: items[1], pebble: Pebble.tracedSecondary, big: false),
            ),
          Positioned(
            left: 144.7 * k,
            top: 5.2 * k,
            width: 196.1 * k,
            height: 194.5 * k,
            child: _MemoryBlob(item: items[0], pebble: Pebble.tracedHero, big: true),
          ),
        ],
      ),
    );
  }

  /// The strip's height on a phone 360 wide.
  static const height = 207.0;
}

class _Memory {
  const _Memory({required this.cover, required this.title, required this.onTap, this.focus, this.pill});
  final int cover;
  final Offset? focus;
  final String title;
  final String? pill;
  final VoidCallback onTap;
}

/// A memory as a pebble of glass with the photo inside.
class _MemoryBlob extends StatelessWidget {
  const _MemoryBlob({required this.item, required this.pebble, required this.big});
  final _Memory item;
  final Pebble pebble;
  final bool big;

  @override
  Widget build(BuildContext context) => PebbleGlass(
    pebble: pebble,
    glow: big ? 0.41 : 0.28,
    halo: big ? 18 : 13,
    clear: !big,
    onTap: item.onTap,
    image: BigPhoto(item.cover, focus: item.focus, max: 640),
    child: Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 0, 14, big ? 30 : 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Heebo',
                fontSize: big ? 21 : 9,
                fontWeight: big ? FontWeight.w600 : FontWeight.w400,
                color: Obsidian.text,
                height: 1.15,
                shadows: const [Shadow(color: Color(0xCC07070A), blurRadius: 12)],
              ),
            ),
            if (item.pill != null) ...[
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: const Color(0xD9E4DAF3),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [BoxShadow(color: Color(0x55A890D8), blurRadius: 10)],
                ),
                child: Text(
                  item.pill!,
                  style: const TextStyle(
                    fontFamily: 'Heebo',
                    fontSize: 8.5,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF231A33),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class FaceAvatarSquare extends StatelessWidget {
  const FaceAvatarSquare({super.key, required this.face});
  final FaceRef face;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: FaceCache.instance.get(face),
    initialData: FaceCache.instance.peek(face),
    builder: (context, snap) {
      final b = snap.data;
      if (b == null) return const ColoredBox(color: Color(0x22000000));
      return Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true);
    },
  );
}

/// A soft eight-petal shape.
class FlowerClip extends CustomClipper<Path> {
  const FlowerClip();

  @override
  Path getClip(Size s) {
    final p = Path();
    final c = Offset(s.width / 2, s.height / 2);
    final r = math.min(s.width, s.height) / 2;
    for (var i = 0; i <= 360; i += 3) {
      final a = i * math.pi / 180;
      final rr = r * (0.84 + 0.16 * math.cos(8 * a));
      final pt = c + Offset(math.cos(a) * rr, math.sin(a) * rr);
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> old) => false;
}

/// [text] filled with a photo instead of a colour.
class PhotoInText extends StatefulWidget {
  const PhotoInText({super.key, required this.id, required this.text, required this.style});
  final int id;
  final String text;
  final TextStyle style;

  @override
  State<PhotoInText> createState() => _PhotoInTextState();
}

class _PhotoInTextState extends State<PhotoInText> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PhotoInText old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _load();
  }

  Future<void> _load() async {
    final id = widget.id;
    final bytes = ThumbCache.instance.peek(id) ?? await ThumbCache.instance.request(id).completer.future;
    if (bytes == null || !mounted || widget.id != id) return;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (!mounted || widget.id != id) return;
      setState(() => _image = frame.image);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final img = _image;
    final text = Text(widget.text, style: widget.style.copyWith(color: const Color(0x33000000)));
    if (img == null) return text;
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (r) {
        final s = math.max(r.width / img.width, r.height / img.height);
        final dx = (r.width - img.width * s) / 2, dy = (r.height - img.height * s) / 2;
        final mx = Matrix4.identity()
          ..translateByDouble(dx, dy, 0, 1)
          ..scaleByDouble(s, s, 1, 1);
        return ImageShader(img, TileMode.clamp, TileMode.clamp, mx.storage);
      },
      child: Text(widget.text, style: widget.style.copyWith(color: Colors.white)),
    );
  }
}

/// A few photos from each year of [dated] (oldest first), at most 30.
List<int> byYears(List<int> dated) {
  final byYear = <int, List<int>>{};
  for (final id in dated) {
    final d = model.dateOf(id);
    if (d != null) byYear.putIfAbsent(d.year, () => []).add(id);
  }
  if (byYear.isEmpty) return spread(dated, 30);
  final per = math.max(2, (30 / byYear.length).floor());
  return [for (final y in (byYear.keys.toList()..sort())) ...spread(byYear[y]!, per)].take(30).toList();
}
