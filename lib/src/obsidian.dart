// "Obsidian liquid glass and glowing constellation": the look gil set for
// the photos screen and the bottom bar. A deep black, a soft lavender light,
// photos framed in uneven pebbles of glass, and one thin line of light that
// flows down the whole screen, linking the memories and the days.

import 'dart:math' as math;

import 'package:flutter/material.dart';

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
  static const line = 1.5;

  /// Distance of the flow line from the right edge of the screen.
  static const river = 20.0;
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
    this.onTap,
  });
  final Pebble pebble;
  final Widget? image, child;

  /// The soft purple halo outside: its strength and how far it spreads.
  final double glow, halo;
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
    return CustomPaint(
      painter: _PebbleBack(pebble, glow, halo),
      foregroundPainter: _PebbleRim(pebble),
      child: ClipPath(clipper: _PebbleClip(pebble), child: inside),
    );
  }
}

class _PebbleBack extends CustomPainter {
  _PebbleBack(this.pebble, this.glow, this.halo);
  final Pebble pebble;
  final double glow, halo;

  @override
  void paint(Canvas canvas, Size size) {
    if (glow <= 0) return;
    final path = pebble.path(size);
    // A soft halo, rgba(168, 144, 216) spread out around the glass.
    canvas.drawPath(
      path,
      Paint()
        ..color = Obsidian.glow.withValues(alpha: glow)
        ..maskFilter = MaskFilter.blur(BlurStyle.outer, halo),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = Obsidian.glow.withValues(alpha: glow * 0.6)
        ..maskFilter = MaskFilter.blur(BlurStyle.outer, halo / 3),
    );
  }

  @override
  bool shouldRepaint(_PebbleBack old) => old.pebble != pebble || old.glow != glow || old.halo != halo;
}

class _PebbleRim extends CustomPainter {
  _PebbleRim(this.pebble);
  final Pebble pebble;

  @override
  void paint(Canvas canvas, Size size) {
    final path = pebble.path(size);
    final r = Offset.zero & size;
    canvas.save();
    canvas.clipPath(path);
    // Frosted glass just inside the edge.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 12
        ..color = const Color(0xFFDCCDFF).withValues(alpha: 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    // Light catching the upper left of the glass.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment(0.3, 0.2),
          colors: [Color(0x73FFFFFF), Color(0x00FFFFFF)],
        ).createShader(r)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    // The crisp inner rim: 1.5px of rgba(220, 205, 255, 0.55).
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0x8CDCCDFF),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PebbleRim old) => old.pebble != pebble;
}

// ---------------------------------------------------------------- the flow line

/// Paints a piece of the flow line: thin lavender with a faint glow.
/// [fadeFrom] and [fadeTo] fade its ends out along [fadeAxis].
void paintFlow(
  Canvas canvas,
  Path p,
  Rect area, {
  double alpha = 0.65,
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
      ..strokeWidth = 4
      ..shader = LinearGradient(
        begin: begin,
        end: end,
        colors: [for (final c in colors) Obsidian.glow.withValues(alpha: c.a * 0.55)],
        stops: stops,
      ).createShader(area)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
  );
  canvas.drawPath(
    p,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = Obsidian.line
      ..strokeCap = StrokeCap.round
      ..shader = shader,
  );
}

/// A day's name on the flow line, in an album-note hand. The line runs
/// down the right side; at each day a branch leaves it in one smooth curve,
/// runs to the name, and from the other side of the name a tail goes on to
/// the left and fades. On the first day the line instead comes down from the
/// memories at [fromX] (a fraction of the width), runs under the name, and
/// curves down into the right side.
class FlowDayHeading extends StatelessWidget {
  const FlowDayHeading(this.text, {super.key, this.first = false, this.fromX});
  final String text;
  final bool first;
  final double? fromX;

  static const height = 62.0;
  static const style = TextStyle(
    fontFamily: 'Hand',
    fontFamilyFallback: ['Heebo'],
    fontSize: 27,
    fontWeight: FontWeight.w400,
    color: Obsidian.text,
    height: 1.0,
    letterSpacing: 0.4,
    shadows: [Shadow(color: Color(0x99A890D8), blurRadius: 14)],
  );

  /// The hand font draws its numbers like Hebrew letters (17 reads as דו),
  /// so numbers are set in Heebo.
  static const _digits = TextStyle(fontFamily: 'Heebo', fontSize: 23, fontWeight: FontWeight.w400, height: 1.0);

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
      child: CustomPaint(
        painter: _HeadingFlow(labelWidth: tp.width + 6, first: first, fromX: fromX),
        child: Padding(
          padding: const EdgeInsets.only(right: _HeadingFlow.labelRight, top: _HeadingFlow.labelTop),
          child: Align(
            alignment: Alignment.topRight,
            child: Transform(
              transform: Matrix4.skewX(-0.06),
              alignment: Alignment.center,
              child: Text.rich(span, textDirection: TextDirection.rtl),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeadingFlow extends CustomPainter {
  _HeadingFlow({required this.labelWidth, required this.first, this.fromX});
  final double labelWidth;
  final bool first;
  final double? fromX;

  static const labelRight = 44.0, labelTop = 10.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final xr = w - Obsidian.river;
    final y = labelTop + 31; // the name's foot
    final right = w - labelRight + 5;
    final left = w - labelRight - labelWidth - 3;
    final area = Offset.zero & size;
    if (first) {
      // From the memories, in under the name, out and down the right side.
      if (fromX != null) {
        final sx = fromX! * w;
        final into = Path()
          ..moveTo(sx, 0)
          ..cubicTo(sx + 24, 24, left - 70, y, left, y);
        paintFlow(canvas, into, area);
      }
      final down = Path()
        ..moveTo(right, y)
        ..cubicTo(xr - 2, y, xr, y + 8, xr, h);
      paintFlow(canvas, down, area);
      return;
    }
    // The right side goes straight on.
    paintFlow(
      canvas,
      Path()
        ..moveTo(xr, 0)
        ..cubicTo(xr, h * 0.33, xr, h * 0.66, xr, h),
      area,
    );
    // A branch leaves it smoothly and runs to the name.
    final branch = Path()
      ..moveTo(xr, 0)
      ..cubicTo(xr, y * 0.75, xr - 4, y, right, y);
    paintFlow(canvas, branch, area);
    // The tail from the other side of the name, fading to the left.
    final sx = math.max(w * 0.14, left - w * 0.5);
    final tail = Path()
      ..moveTo(left, y)
      ..cubicTo(left - 60, y + 2, sx + 50, y - 2, sx, y - 20);
    paintFlow(canvas, tail, area, fadeEnd: true, begin: Alignment.centerRight, end: Alignment.centerLeft);
  }

  @override
  bool shouldRepaint(_HeadingFlow old) => old.labelWidth != labelWidth || old.first != first || old.fromX != fromX;
}

/// The flow line down the right side of a group of photos.
class RiverSide extends CustomPainter {
  RiverSide({required this.last, this.seed = 0});
  final bool last;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width - Obsidian.river, h = size.height;
    final s = seed.isEven ? 1.0 : -1.0;
    final p = Path()
      ..moveTo(x, 0)
      ..cubicTo(x + 6 * s, h * 0.33, x - 6 * s, h * 0.66, x, h);
    paintFlow(canvas, p, Offset.zero & size, fadeEnd: last);
  }

  @override
  bool shouldRepaint(RiverSide old) => old.last != last || old.seed != seed;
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
      ..strokeWidth = 1.5 / k
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    switch (icon) {
      case LineIcon.photos:
        // A sun: a circle and eight short rays set between the upright and
        // the level, so they never line up into a cross.
        const c = Offset(12, 12);
        canvas.drawCircle(c, 4.2, p);
        for (var i = 0; i < 8; i++) {
          final a = math.pi / 8 + i * math.pi / 4;
          final d = Offset(math.cos(a), math.sin(a));
          canvas.drawLine(c + d * 7.2, c + d * 9.6, p);
        }
      case LineIcon.search:
        canvas.drawCircle(const Offset(10.5, 10.5), 6.2, p);
        canvas.drawLine(const Offset(15.2, 15.2), const Offset(20, 20), p);
      case LineIcon.people:
        canvas.drawCircle(const Offset(9, 8.2), 3.4, p);
        canvas.drawPath(
          Path()
            ..moveTo(3, 19.5)
            ..cubicTo(3, 15.2, 5.8, 13.4, 9, 13.4)
            ..cubicTo(12.2, 13.4, 15, 15.2, 15, 19.5),
          p,
        );
        canvas.drawCircle(const Offset(16.3, 9.2), 2.8, p);
        canvas.drawPath(
          Path()
            ..moveTo(17.2, 14)
            ..cubicTo(19.6, 14.3, 21.2, 16, 21.2, 18.8),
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
