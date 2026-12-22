// "Obsidian liquid glass and glowing constellation": the look gil set for
// the photos screen and the bottom bar. A deep black, a soft lavender light,
// photos framed in uneven pebbles of glass, and one thin line of light that
// flows down the whole screen, linking the memories and the days.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'baked.dart';

import 'pebble_shapes.dart';

class Obsidian {
  static const black = Color(0xFF07070A);
  static const ambience = Color(0xFF1A132B);
  static const lavender = Color(0xFFC5B4E3);
  static const glow = Color(0xFFA890D8);
  static const text = Color(0xFFF4F1EC);
  static const muted = Color(0xFF9A98A8);
  static const glass = Color(0xA6181620); // rgba(24, 22, 32, 0.65)

  /// The rim of every piece of glass: 1px, lavender at 35%.
  static const rim = Color(0x59C5B4E3);

  /// The flow line's width.
  static const line = 1.9;

  /// Distance of the flow line from the right edge of the screen.
  static const river = 16.0;
}

/// A soft dark backlight in the muted purple of the design, for behind the
/// title and the memories.
class Ambience extends StatelessWidget {
  const Ambience({super.key, this.alignment = Alignment.center, this.radius = 0.9, this.strength = 0.85});
  final Alignment alignment;
  final double radius, strength;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: alignment,
          radius: radius,
          colors: [
            Obsidian.ambience.withValues(alpha: strength),
            Obsidian.ambience.withValues(alpha: 0),
          ],
        ),
      ),
      child: const SizedBox.expand(),
    ),
  );
}

// ---------------------------------------------------------------- pebbles

/// An uneven pebble shape, drawn to fit any box.
abstract class Pebble {
  const Pebble();
  Path path(Size s);

  /// The big memory's outline, traced from gil's design.
  static const tracedHero = SvgPebble(heroOutline);

  /// The small memory's outline, traced from gil's design.
  static const tracedSecondary = SvgPebble(secondaryOutline);

  /// gil's shape for the big memory ("blobHero").
  static const hero = SvgPebble([
    0.52, 0.03, //
    0.78, 0.02, 0.96, 0.18, 0.97, 0.46,
    0.98, 0.74, 0.82, 0.96, 0.54, 0.97,
    0.26, 0.98, 0.04, 0.82, 0.03, 0.52,
    0.02, 0.22, 0.25, 0.04, 0.52, 0.03,
  ]);

  /// gil's shape for the small memory ("blobSecondary").
  static const secondary = SvgPebble([
    0.46, 0.04, //
    0.74, 0.03, 0.95, 0.24, 0.96, 0.51,
    0.97, 0.78, 0.76, 0.96, 0.49, 0.97,
    0.21, 0.98, 0.03, 0.76, 0.04, 0.48,
    0.05, 0.20, 0.19, 0.05, 0.46, 0.04,
  ]);

  /// border-radius: 62% 38% 46% 54% / 58% 44% 56% 42%
  static const a = CssPebble([0.62, 0.38, 0.46, 0.54], [0.58, 0.44, 0.56, 0.42]);

  /// border-radius: 45% 55% 60% 40% / 52% 48% 55% 45%
  static const b = CssPebble([0.45, 0.55, 0.6, 0.4], [0.52, 0.48, 0.55, 0.45]);
}

/// A closed path of cubic curves in units of the box (0 to 1), as in an SVG
/// clipPath with objectBoundingBox units: a start point, then six numbers
/// for each curve.
class SvgPebble extends Pebble {
  const SvgPebble(this.d);
  final List<double> d;

  @override
  Path path(Size s) {
    final w = s.width, h = s.height;
    final p = Path()..moveTo(d[0] * w, d[1] * h);
    for (var i = 2; i + 5 < d.length; i += 6) {
      p.cubicTo(d[i] * w, d[i + 1] * h, d[i + 2] * w, d[i + 3] * h, d[i + 4] * w, d[i + 5] * h);
    }
    return p..close();
  }
}

/// The radii of an uneven pebble, as CSS writes them: horizontal radii of
/// the four corners (top left, top right, bottom right, bottom left) as
/// fractions of the width, then the vertical ones as fractions of the height.
class CssPebble extends Pebble {
  const CssPebble(this.h, this.v);
  final List<double> h, v;

  @override
  Path path(Size s) {
    final w = s.width, hh = s.height;
    // As CSS does, scale the radii down if two on one side add up past 100%.
    double f = 1;
    f = math.min(f, 1 / math.max(1, h[0] + h[1]));
    f = math.min(f, 1 / math.max(1, h[3] + h[2]));
    f = math.min(f, 1 / math.max(1, v[0] + v[3]));
    f = math.min(f, 1 / math.max(1, v[1] + v[2]));
    final tl = Radius.elliptical(h[0] * w * f, v[0] * hh * f);
    final tr = Radius.elliptical(h[1] * w * f, v[1] * hh * f);
    final br = Radius.elliptical(h[2] * w * f, v[2] * hh * f);
    final bl = Radius.elliptical(h[3] * w * f, v[3] * hh * f);
    return Path()
      ..addRRect(RRect.fromLTRBAndCorners(0, 0, w, hh, topLeft: tl, topRight: tr, bottomRight: br, bottomLeft: bl));
  }
}

class _PebbleClip extends CustomClipper<Path> {
  const _PebbleClip(this.pebble);
  final Pebble pebble;

  @override
  Path getClip(Size size) => pebble.path(size);

  @override
  bool shouldReclip(_PebbleClip old) => old.pebble != pebble;
}

/// A photo (or anything) in a pebble of glass: a soft lavender light behind
/// it, a 1px rim, and a gentle highlight on the inside of the glass.
class PebbleGlass extends StatelessWidget {
  const PebbleGlass({
    super.key,
    required this.pebble,
    this.image,
    this.child,
    this.glow = 0.35,
    this.halo = 14,
    this.clear = false,
    this.onTap,
  });
  final Pebble pebble;
  final Widget? image, child;

  /// The soft purple halo outside: its strength and how far it spreads.
  final double glow, halo;

  /// Clear glass with a white rim, in place of lavender.
  final bool clear;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Widget inside = Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Obsidian.glass),
        ?image,
        // Glass over the photo: darker at the foot so text reads, and a
        // soft light at the top as if the glass were curved.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x1AF4F1EC), Color(0x00000000), Color(0x0007070A), Color(0xB307070A)],
              stops: [0, 0.3, 0.55, 1],
            ),
          ),
        ),
        ?child,
      ],
    );
    if (onTap != null) {
      inside = Material(
        type: MaterialType.transparency,
        child: InkWell(onTap: onTap, splashColor: const Color(0x22C5B4E3), child: inside),
      );
    }
    return BakedPaint(
      margin: 48,
      painter: _PebbleBack(pebble, glow, halo, clear),
      foregroundPainter: _PebbleRim(pebble, clear),
      child: ClipPath(clipper: _PebbleClip(pebble), child: inside),
    );
  }
}

class _PebbleBack extends CustomPainter {
  _PebbleBack(this.pebble, this.glow, this.halo, this.clear);
  final Pebble pebble;
  final double glow, halo;
  final bool clear;

  @override
  void paint(Canvas canvas, Size size) {
    if (glow <= 0) return;
    final path = pebble.path(size);
    // A soft halo around the glass: lavender, or for clear glass a warm reflection.
    final c = clear ? const Color(0xFFFFCE9F) : Obsidian.glow;
    canvas.drawPath(
      path,
      Paint()
        ..color = c.withValues(alpha: glow)
        ..maskFilter = MaskFilter.blur(BlurStyle.outer, halo),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = c.withValues(alpha: glow * 0.7)
        ..maskFilter = MaskFilter.blur(BlurStyle.outer, halo / 4),
    );
  }

  @override
  bool shouldRepaint(_PebbleBack old) =>
      old.pebble != pebble || old.glow != glow || old.halo != halo || old.clear != clear;
}

/// The glass itself, over the photo: like a soap bubble, a milky band just
/// inside the edge, a faint play of colour along it, a bright crisp rim and
/// a thin highlight arc on the upper left.
class _PebbleRim extends CustomPainter {
  _PebbleRim(this.pebble, this.clear);
  final Pebble pebble;
  final bool clear;

  @override
  void paint(Canvas canvas, Size size) {
    final path = pebble.path(size);
    final r = Offset.zero & size;
    final rim = clear ? const Color(0xFFFFFFFF) : const Color(0xFFDCCDFF);
    canvas.save();
    canvas.clipPath(path);
    // Two opposing reflections follow the actual outline, including its flat sides.
    // Keep the centre clear and the bevel proportional at different phone widths.
    final depth = size.shortestSide * .047;
    final light = clear ? const Color(0xFFFFE6C7) : const Color(0xFFC4B3FF);
    final stroke = Paint()..style = PaintingStyle.stroke;
    canvas.drawPath(
      path,
      stroke
        ..strokeWidth = depth * 2
        ..shader = SweepGradient(
          colors: [
            light.withValues(alpha: .25),
            rim.withValues(alpha: .53),
            light.withValues(alpha: .23),
            light.withValues(alpha: .62),
            rim.withValues(alpha: .25),
            light.withValues(alpha: .25),
          ],
          stops: const [0, .19, .36, .51, .76, 1],
        ).createShader(r)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, depth * .45),
    );

    // An inset boundary separates the luminous edge from the photo.
    canvas.save();
    canvas.translate(r.center.dx, r.center.dy);
    canvas.scale(.915);
    canvas.translate(-r.center.dx, -r.center.dy);
    canvas.drawPath(
      path,
      stroke
        ..strokeWidth = depth * .48
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x99FFFFFF), Color(0x33302249), Color(0x00FFFFFF), Color(0xAAEFE5FF)],
          stops: [0, .24, .59, 1],
        ).createShader(r)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6),
    );
    canvas.restore();

    canvas.drawPath(
      path,
      stroke
        ..strokeWidth = 3.2
        ..shader = SweepGradient(
          colors: [
            rim.withValues(alpha: .18),
            rim.withValues(alpha: .7),
            rim.withValues(alpha: .22),
            Colors.white.withValues(alpha: .82),
            rim.withValues(alpha: .25),
            rim.withValues(alpha: .18),
          ],
          stops: const [0, .24, .49, .68, .84, 1],
        ).createShader(r)
        ..maskFilter = null,
    );
    // A short window reflection on the upper-left shoulder.
    canvas.translate(size.width * .205, size.height * .214);
    canvas.rotate(-.73);
    canvas.scale(3.1, 1);
    final glint = Rect.fromCircle(center: Offset.zero, radius: depth * .91);
    canvas.drawOval(
      glint,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xCCFFFFFF), Color(0x66FFFFFF), Color(0x00FFFFFF)],
          stops: [0, .36, 1],
        ).createShader(glint),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PebbleRim old) => old.pebble != pebble || old.clear != clear;
}

// ---------------------------------------------------------------- the flow line

/// Paints a piece of the flow line: thin lavender with a faint glow.
/// [fadeFrom] and [fadeTo] fade its ends out along [fadeAxis].
void paintFlow(
  Canvas canvas,
  Path p,
  Rect area, {
  double alpha = 0.82,
  bool fadeStart = false,
  bool fadeEnd = false,
  Alignment begin = Alignment.topCenter,
  Alignment end = Alignment.bottomCenter,
}) {
  final colors = [
    Obsidian.lavender.withValues(alpha: fadeStart ? 0 : alpha),
    Obsidian.lavender.withValues(alpha: alpha),
    Obsidian.lavender.withValues(alpha: alpha),
    Obsidian.lavender.withValues(alpha: fadeEnd ? 0 : alpha),
  ];
  const stops = [0.0, 0.35, 0.65, 1.0];
  final shader = LinearGradient(begin: begin, end: end, colors: colors, stops: stops).createShader(area);
  canvas.drawPath(
    p,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..shader = LinearGradient(
        begin: begin,
        end: end,
        colors: [for (final c in colors) Obsidian.glow.withValues(alpha: c.a * 0.26)],
        stops: stops,
      ).createShader(area)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
  );
  canvas.drawPath(
    p,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = Obsidian.line
      // Flat ends: where two pieces of the line meet, round ends would overlap
      // and leave a brighter dot.
      ..strokeCap = StrokeCap.butt
      ..shader = shader,
  );
}

/// A day's name on the flow line, in an album-note hand. Sizes are those of
/// gil's design on a phone 360 wide, scaled to the screen.
///
/// On the first day the line comes down from between the two memories, runs
/// in to the name, and from the other side of the name hooks out and down the
/// right side. On later days the line comes down the right side and curves in
/// to the name, and from the other side of the name a tail sweeps left and
/// fades.
class FlowDayHeading extends StatelessWidget {
  const FlowDayHeading(this.text, {super.key, this.first = false, this.fromMemories = false});
  final String text;
  final bool first, fromMemories;

  static const height = 46.0;

  /// The name's right edge from the screen's right, and its middle from the top.
  static const nameRight = 42.5, nameMid = 33.4;

  static const style = TextStyle(
    fontFamily: 'Hand',
    fontFamilyFallback: ['Heebo'],
    fontSize: 20,
    fontWeight: FontWeight.w400,
    color: Color(0xFFC6BEE4),
    height: 1.0,
    letterSpacing: 0.4,
    shadows: [Shadow(color: Color(0x33A890D8), blurRadius: 10)],
  );

  /// The hand font draws its numbers like Hebrew letters (17 reads as דו),
  /// so numbers are set in Heebo.
  static const _digits = TextStyle(fontFamily: 'Heebo', fontSize: 17, fontWeight: FontWeight.w400, height: 1.0);

  TextSpan _span() => TextSpan(
    style: style,
    children: [
      for (final m in RegExp(r'[0-9]+|[^0-9]+').allMatches(text))
        TextSpan(text: m[0], style: RegExp(r'^[0-9]').hasMatch(m[0]!) ? _digits : null),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final span = _span();
    final tp = TextPainter(text: span, textDirection: TextDirection.rtl)..layout();
    return SizedBox(
      height: height,
      child: BakedPaint(
        margin: 24,
        painter: _HeadingFlow(nameWidth: tp.width, first: first, fromMemories: fromMemories),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              right: nameRight,
              top: nameMid - tp.height / 2 - 1,
              child: Transform(
                transform: Matrix4.skewX(-0.14),
                alignment: Alignment.center,
                child: Text.rich(span, textDirection: TextDirection.rtl),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeadingFlow extends CustomPainter {
  _HeadingFlow({required this.nameWidth, required this.first, required this.fromMemories});
  final double nameWidth;
  final bool first, fromMemories;

  /// A smooth curve through [pts] (Catmull-Rom).
  static Path through(List<Offset> pts) {
    final p = Path()..moveTo(pts[0].dx, pts[0].dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i == 0 ? 0 : i - 1], p1 = pts[i], p2 = pts[i + 1], p3 = pts[i + 2 < pts.length ? i + 2 : i + 1];
      final c1 = p1 + (p2 - p0) / 6, c2 = p2 - (p3 - p1) / 6;
      p.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final k = w / 360;
    final y = FlowDayHeading.nameMid;
    final right = w - FlowDayHeading.nameRight + 9;
    final left = w - FlowDayHeading.nameRight - nameWidth - 8;
    final xr = w - Obsidian.river;
    final area = Rect.fromLTRB(0, -20, w, h + 20);
    if (first) {
      if (fromMemories) {
        // Down from between the memories, in to the name (traced from the design).
        paintFlow(
          canvas,
          through([
            Offset(161.9 * k, -4),
            Offset(181.4 * k, 13.9),
            Offset(209.3 * k, 27.9),
            Offset(math.max(230.2 * k, left - 40), 31.3),
            Offset(left, y - 0.7),
          ]),
          Rect.fromLTRB(0, -4, w, y),
          fadeStart: true,
        );
      }
      // From the other side of the name, a hook out and down the right side.
      paintFlow(
        canvas,
        Path()
          ..moveTo(right, y + 2.5)
          ..cubicTo(right + (xr - right) * 0.65, y + 6, xr, y + 18, xr, h + RiverSide.hookDepth),
        area,
      );
      return;
    }
    // The line never breaks: it comes down the right side, leans in softly to
    // touch the day's name, and carries on down to the day's photos.
    paintFlow(
      canvas,
      through([
        Offset(xr - 4, -0.6),
        Offset(xr - 6, y - 16),
        Offset(right + 7, y + 1),
        Offset(xr - 5, y + 17),
        Offset(xr, h + RiverSide.hookDepth),
      ]),
      area,
    );
    // The tail: from the name, rising a little, then sweeping down to the left and fading.
    final tail = through([
      for (final (dx, dy) in const [
        (0.0, 3.5),
        (-31.0, -2.5),
        (-63.0, -12.0),
        (-94.0, -16.0),
        (-115.0, -12.5),
        (-136.0, 1.5),
      ])
        Offset(left + dx * k, y + dy),
    ]);
    paintFlow(canvas, tail, tail.getBounds(), fadeEnd: true, begin: Alignment.centerRight, end: Alignment.centerLeft);
  }

  @override
  bool shouldRepaint(_HeadingFlow old) =>
      old.nameWidth != nameWidth || old.first != first || old.fromMemories != fromMemories;
}

/// The flow line down the right side of a group of photos. Where the line
/// ended at a day's name above, it comes in softly ([fadeIn]).
class RiverSide extends CustomPainter {
  RiverSide({required this.last, this.fadeIn = false, this.afterHook = false, this.seed = 0, this.count = 1});

  /// [last]: the day ends here, so the line fades out. [seed] is the block's
  /// place in its day and [count] the day's number of blocks: the whole day
  /// is one soft bow down the right side, and each block draws its part of it,
  /// so the parts meet exactly.
  final bool last, fadeIn, afterHook;
  final int seed, count;

  /// How far the day's hook reaches down into its first group.
  static const hookDepth = 22.0;

  /// How far the bow leans in from the right side at the middle of the day.
  static const bow = 6.0;

  /// Distance from the right side at [t] (0 at the day's name, 1 at its end).
  /// Flat at both ends, so the bow leaves the name and meets the next one
  /// without a corner.
  static double inset(double t) {
    final s = math.sin(math.pi * t);
    return bow * s * s + 4 * t * t * (3 - 2 * t);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final xr = size.width - Obsidian.river, h = size.height;
    final n = math.max(count, seed + 1);
    final y0 = afterHook ? hookDepth : 0.0;
    final pts = [
      for (var i = 0; i <= 6; i++) Offset(xr - inset((seed + i / 6) / n), i == 0 ? y0 : y0 + (h - y0) * i / 6),
    ];
    // Smooth through the points, with the ends' directions taken from the bow
    // itself so the next block carries on without a kink.
    final p = Path()..moveTo(pts[0].dx, pts[0].dy);
    Offset tangent(int i) {
      final t = (seed + i / 6) / n, dt = 0.001;
      final dx = -(inset(t + dt) - inset(t - dt)) / (2 * dt) / n;
      final dy = h - y0;
      return Offset(dx, dy) / 6;
    }

    for (var i = 0; i < 6; i++) {
      final c1 = pts[i] + tangent(i) / 3, c2 = pts[i + 1] - tangent(i + 1) / 3;
      p.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, pts[i + 1].dx, pts[i + 1].dy);
    }
    paintFlow(canvas, p, Offset.zero & size, fadeStart: fadeIn, fadeEnd: last);
  }

  @override
  bool shouldRepaint(RiverSide old) =>
      old.last != last || old.seed != seed || old.count != count || old.fadeIn != fadeIn || old.afterHook != afterHook;
}

// ---------------------------------------------------------------- icons

/// The bar's line icons, drawn with a 1.5px stroke.
enum LineIcon { photos, search, people, clean }

class LineIconView extends StatelessWidget {
  const LineIconView(this.icon, {super.key, required this.color, this.size = 24});
  final LineIcon icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _LineIconPainter(icon, color)),
  );
}

class _LineIconPainter extends CustomPainter {
  _LineIconPainter(this.icon, this.color);
  final LineIcon icon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    canvas.scale(k);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2 / k
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    switch (icon) {
      case LineIcon.photos:
        // A sun: a circle and eight short rays set between the upright and
        // the level, so they never line up into a cross.
        const c = Offset(12, 12);
        canvas.drawCircle(c, 4.8, Paint()..color = color);
        for (var i = 0; i < 8; i++) {
          final a = math.pi / 8 + i * math.pi / 4;
          final d = Offset(math.cos(a), math.sin(a));
          canvas.drawLine(c + d * 7.2, c + d * 9.6, p);
        }
      case LineIcon.search:
        canvas.drawCircle(const Offset(10.5, 10.5), 7.0, p);
        canvas.drawLine(const Offset(15.2, 15.2), const Offset(20, 20), p);
      case LineIcon.people:
        canvas.drawCircle(const Offset(9, 8.2), 3.4, p);
        canvas.drawPath(
          Path()
            ..moveTo(2, 19.5)
            ..cubicTo(3, 15.2, 5.8, 13.4, 9, 13.4)
            ..cubicTo(12.2, 13.4, 15, 15.2, 15, 19.5)
            ..close(),
          p,
        );
        canvas.drawCircle(const Offset(17.8, 8.2), 3.1, p);
        canvas.drawPath(
          Path()
            ..moveTo(17.2, 14)
            ..cubicTo(20, 14, 22, 16, 22, 19.5)
            ..lineTo(17.2, 19.5),
          p,
        );
      case LineIcon.clean:
        // A wand with a small five-pointed star and two dots of light.
        canvas.drawLine(const Offset(4, 20), const Offset(13.5, 10.5), p);
        final star = Path();
        const sc = Offset(17, 7);
        for (var i = 0; i < 10; i++) {
          final r = i.isEven ? 4.2 : 1.8;
          final a = -math.pi / 2 + i * math.pi / 5;
          final pt = sc + Offset(math.cos(a), math.sin(a)) * r;
          if (i == 0) {
            star.moveTo(pt.dx, pt.dy);
          } else {
            star.lineTo(pt.dx, pt.dy);
          }
        }
        canvas.drawPath(star..close(), p);
        final dot = Paint()..color = color;
        canvas.drawCircle(const Offset(20.5, 13.5), 0.95, dot);
        canvas.drawCircle(const Offset(10.5, 4.5), 0.95, dot);
    }
  }

  @override
  bool shouldRepaint(_LineIconPainter old) => old.icon != icon || old.color != color;
}
