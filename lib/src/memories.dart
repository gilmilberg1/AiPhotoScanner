// Memories on top of the photos: small pebbles for this day and this week in
// earlier years. A tap plays it as a story.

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
    // Photos from this day and from this week in earlier years, by years back.
    final day = <int, List<int>>{}, week = <int, List<int>>{};
    for (final id in m.memories) {
      final d = m.dateOf(id);
      if (d == null) continue;
      final ago = now.year - d.year;
      if (ago <= 0) continue;
      week.putIfAbsent(ago, () => []).add(id);
      if (d.month == now.month && d.day == now.day) day.putIfAbsent(ago, () => []).add(id);
    }
    int byDate(int a, int b) => m.dateOf(a)!.compareTo(m.dateOf(b)!);
    final items = <_Memory>[];
    for (final y in day.keys.toList()..sort()) {
      final ids = day[y]!..sort(byDate);
      final d = m.dateOf(ids.first)!;
      items.add(
        _Memory(
          cover: ids[ids.length ~/ 2],
          when: 'היום',
          title: yearsAgo(y),
          today: true,
          onTap: () => openStory(
            context,
            spread(ids, 30),
            title: 'היום ${yearsAgo(y)}',
            subtitle: '${d.day} ב${hebrewMonths[d.month - 1]} ${d.year}',
          ),
        ),
      );
    }
    for (final y in week.keys.toList()..sort()) {
      final ids = week[y]!..sort(byDate);
      // A week that adds nothing to its own day gets no bubble of its own.
      if (ids.length <= (day[y]?.length ?? 0)) continue;
      final a = m.dateOf(ids.first)!, b = m.dateOf(ids.last)!;
      items.add(
        _Memory(
          cover: ids[ids.length ~/ 2],
          when: 'השבוע',
          title: yearsAgo(y),
          today: false,
          onTap: () => openStory(
            context,
            spread(ids, 30),
            title: 'השבוע ${yearsAgo(y)}',
            subtitle: a.day == b.day
                ? '${a.day} ב${hebrewMonths[a.month - 1]} ${a.year}'
                : '${a.day}–${b.day} ב${hebrewMonths[b.month - 1]} ${b.year}',
          ),
        ),
      );
    }
    if (items.isEmpty) return const SizedBox.shrink();
    // Small pebbles in one row from the right, a few on screen at once, each
    // a little higher or lower than the one beside it.
    final k = MediaQuery.sizeOf(context).width / 360;
    final w = bubble * k, gap = 12 * k, drop = 8 * k;
    return SizedBox(
      height: height * k,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Positioned(left: -60, right: -60, top: -60, bottom: -60, child: Ambience(radius: 0.5)),
          ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: EdgeInsetsDirectional.fromSTEB(18 * k, 6 * k, 18 * k, 0),
            itemCount: items.length,
            separatorBuilder: (_, _) => SizedBox(width: gap),
            itemBuilder: (context, i) => Padding(
              padding: EdgeInsets.only(top: i.isOdd ? drop : 0, bottom: i.isOdd ? 0 : drop),
              child: SizedBox(
                width: w,
                child: _MemoryBlob(item: items[i], pebble: i.isEven ? Pebble.tracedHero : Pebble.tracedSecondary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A bubble's width, and the strip's height, on a phone 360 wide.
  static const bubble = 70.0, height = 120.0;
}

class _Memory {
  const _Memory({
    required this.cover,
    required this.when,
    required this.title,
    required this.today,
    required this.onTap,
  });
  final int cover;
  final String when, title;

  /// From this very day (a lavender glow) rather than from this week (clear glass).
  final bool today;
  final VoidCallback onTap;
}

/// A memory as a small pebble of glass with the photo inside.
class _MemoryBlob extends StatelessWidget {
  const _MemoryBlob({required this.item, required this.pebble});
  final _Memory item;
  final Pebble pebble;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      AspectRatio(
        aspectRatio: 0.95,
        child: PebbleGlass(
          pebble: pebble,
          glow: item.today ? 0.36 : 0.22,
          halo: item.today ? 12 : 9,
          clear: !item.today,
          onTap: item.onTap,
          image: BigPhoto(item.cover, max: 320),
          child: const SizedBox.expand(),
        ),
      ),
      const SizedBox(height: 5),
      GestureDetector(
        onTap: item.onTap,
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: item.title,
                style: const TextStyle(fontWeight: FontWeight.w600, color: Obsidian.text),
              ),
              TextSpan(
                text: '\n${item.when}',
                style: const TextStyle(fontSize: 9.5, color: Obsidian.lavender),
              ),
            ],
          ),
          textAlign: TextAlign.center,
          maxLines: 2,
          style: const TextStyle(fontFamily: 'Heebo', fontSize: 11, height: 1.25),
        ),
      ),
    ],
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
