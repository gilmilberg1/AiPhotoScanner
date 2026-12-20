// Memories on top of the photos: a colourful card for each year back, with
// a photo cut into the number of years, and a card for each named person
// "over the years". A tap plays it as a story.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'format.dart';
import 'model.dart';
import 'people.dart';
import 'story.dart';
import 'thumbs.dart';
import 'ui.dart';

/// Soft card colours with dark text, as in Google's memories.
const _cardColors = [
  Color(0xFFFFE08A),
  Color(0xFFB9E6C9),
  Color(0xFFFFD8E4),
  Color(0xFFC8DCFF),
  Color(0xFFFFD3B0),
  Color(0xFFE4D7FF),
];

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
    final cards = <Widget>[];
    for (var k = 0; k < years.length; k++) {
      final y = years[k];
      final ids = byYear[y]!..sort((a, b) => m.dateOf(a)!.compareTo(m.dateOf(b)!));
      final d = m.dateOf(ids.first)!;
      cards.add(
        _YearCard(
          years: y,
          cover: ids[ids.length ~/ 2],
          color: _cardColors[k % _cardColors.length],
          n: ids.length,
          onTap: () => openStory(
            context,
            spread(ids, 30),
            title: yearsAgo(y),
            subtitle: '${d.day} ב${hebrewMonths[d.month - 1]} ${d.year}',
          ),
        ),
      );
      // A person card after the first year card, then the rest of the years.
      if (k == 0) {
        for (final (p, ids) in growing.take(2)) {
          cards.add(
            _PersonCard(
              person: p,
              onTap: () => openStory(
                context,
                byYears(ids),
                title: '${p.name} לאורך השנים',
                subtitle: '${m.dateOf(ids.first)!.year}–${m.dateOf(ids.last)!.year}',
              ),
            ),
          );
        }
      }
    }
    if (years.isEmpty) {
      for (final (p, ids) in growing.take(2)) {
        cards.add(
          _PersonCard(
            person: p,
            onTap: () => openStory(context, byYears(ids), title: '${p.name} לאורך השנים'),
          ),
        );
      }
    }
    if (cards.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.s),
      child: SizedBox(
        height: 232,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.s),
          itemCount: cards.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, i) => cards[i],
        ),
      ),
    );
  }
}

class _CardShell extends StatelessWidget {
  const _CardShell({required this.color, required this.onTap, required this.child});
  final Color color;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 156,
    child: Material(
      color: color,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: child),
    ),
  );
}

class _YearCard extends StatelessWidget {
  const _YearCard({
    required this.years,
    required this.cover,
    required this.color,
    required this.n,
    required this.onTap,
  });
  final int years, cover, n;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final digits = '$years';
    return _CardShell(
      color: color,
      onTap: onTap,
      child: Stack(
        children: [
          Positioned.fill(
            bottom: 44,
            child: Center(
              child: PhotoInText(
                id: cover,
                text: digits,
                style: TextStyle(
                  fontFamily: 'Heebo',
                  fontSize: digits.length > 1 ? 118 : 172,
                  fontWeight: FontWeight.w700,
                  height: 1,
                  letterSpacing: -6,
                ),
              ),
            ),
          ),
          PositionedDirectional(
            start: 16,
            end: 12,
            bottom: 14,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  yearsAgo(years),
                  style: const TextStyle(color: Color(0xDD000000), fontSize: 15, fontWeight: FontWeight.w700),
                ),
                Text('${count(n)} תמונות', style: const TextStyle(color: Color(0x99000000), fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({required this.person, required this.onTap});
  final PersonInfo person;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _CardShell(
    color: const Color(0xFFFFD8E4),
    onTap: onTap,
    child: Stack(
      children: [
        Positioned(
          top: 16,
          left: 14,
          right: 14,
          height: 132,
          child: ClipPath(
            clipper: const FlowerClip(),
            child: FaceAvatarSquare(face: person.cover),
          ),
        ),
        PositionedDirectional(
          start: 16,
          end: 12,
          bottom: 14,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                person.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xDD000000), fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const Text('לאורך השנים', style: TextStyle(color: Color(0x99000000), fontSize: 12)),
            ],
          ),
        ),
      ],
    ),
  );
}

/// A face, filling its box (not round).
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
