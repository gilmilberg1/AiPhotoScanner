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
  static const line = 1.25;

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

/// The radii of an uneven pebble, as CSS writes them: horizontal radii of
/// the four corners (top left, top right, bottom right, bottom left) as
/// fractions of the width, then the vertical ones as fractions of the height.
class Pebble {
  const Pebble(this.h, this.v);
  final List<double> h, v;

  /// border-radius: 58% 42% 63% 37% / 44% 55% 45% 56%
  static const a = Pebble([0.55, 0.45, 0.58, 0.42], [0.46, 0.53, 0.48, 0.54]);

  /// The same idea turned the other way, for a neighbour.
  static const b = Pebble([0.47, 0.53, 0.42, 0.58], [0.52, 0.47, 0.55, 0.45]);

  static const c = Pebble([0.52, 0.48, 0.56, 0.44], [0.5, 0.42, 0.58, 0.5]);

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
    this.warm = false,
    this.onTap,
  });
  final Pebble pebble;
  final Widget? image, child;
  final double glow;

  /// A warmer light behind, for a second memory as in the design.
  final bool warm;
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
      painter: _PebbleBack(pebble, glow, warm),
      foregroundPainter: _PebbleRim(pebble),
      child: ClipPath(clipper: _PebbleClip(pebble), child: inside),
    );
  }
}

class _PebbleBack extends CustomPainter {
  _PebbleBack(this.pebble, this.glow, this.warm);
  final Pebble pebble;
  final double glow;
  final bool warm;

  @override
  void paint(Canvas canvas, Size size) {
    if (glow <= 0) return;
    final path = pebble.path(size);
    final c = warm ? const Color(0xFFE3C9B4) : Obsidian.glow;
    canvas.drawPath(
      path,
      Paint()
        ..color = c.withValues(alpha: glow)
        ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 22),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = c.withValues(alpha: glow * 0.7)
        ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 8),
    );
  }

  @override
  bool shouldRepaint(_PebbleBack old) => old.pebble != pebble || old.glow != glow || old.warm != warm;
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
    // The inner glow of the glass, all round the edge.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..color = Obsidian.lavender.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    // The highlight: light catching the upper left of the glass.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment(0.3, 0.2),
          colors: [Color(0x80FFFFFF), Color(0x00FFFFFF)],
        ).createShader(r)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    canvas.restore();
    // The razor-thin rim.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Obsidian.rim,
    );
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
  double alpha = 0.4,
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
        colors: [for (final c in colors) Obsidian.glow.withValues(alpha: c.a * 0.45)],
        stops: stops,
      ).createShader(area)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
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

/// A day's name on the flow line. The line comes down the right side, swings
/// in to touch the name and out again, and a tail runs from the name to the
/// left and fades. On the first day the tail comes down from the memories
/// instead, at [fromX] (a fraction of the width).
class FlowDayHeading extends StatelessWidget {
  const FlowDayHeading(this.text, {super.key, this.first = false, this.fromX});
  final String text;
  final bool first;
  final double? fromX;

  static const height = 58.0;
  static const style = TextStyle(
    fontFamily: 'Heebo',
    fontSize: 23,
    fontWeight: FontWeight.w400,
    color: Obsidian.lavender,
    height: 1.1,
    letterSpacing: 0.3,
    shadows: [Shadow(color: Color(0x99A890D8), blurRadius: 14)],
  );

  @override
  Widget build(BuildContext context) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.rtl,
    )..layout();
    return SizedBox(
      height: height,
      child: CustomPaint(
        painter: _HeadingFlow(labelWidth: tp.width + 8, first: first, fromX: fromX),
        child: Padding(
          padding: const EdgeInsets.only(right: _HeadingFlow.labelRight, top: _HeadingFlow.labelTop),
          child: Align(
            alignment: Alignment.topRight,
            child: Transform(
              transform: Matrix4.skewX(-0.2),
              alignment: Alignment.center,
              child: Text(text, style: style, textDirection: TextDirection.rtl),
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

  static const labelRight = 42.0, labelTop = 12.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final xr = w - Obsidian.river;
    final y = labelTop + 19; // under the name
    final right = w - labelRight + 6;
    final left = w - labelRight - labelWidth - 4;
    final area = Offset.zero & size;
    // Down the right side, in to the name, and out again.
    final side = Path();
    if (first) {
      side.moveTo(right, y);
    } else {
      side
        ..moveTo(xr, 0)
        ..cubicTo(xr, y * 0.55, right + (xr - right) * 0.5, y, right, y);
    }
    side.cubicTo(right + (xr - right) * 0.75, y, xr + 2, y + 6, xr, h);
    paintFlow(canvas, side, area);
    // The tail on the left.
    final tail = Path();
    if (first && fromX != null) {
      final sx = fromX! * w;
      tail
        ..moveTo(sx, 0)
        ..cubicTo(sx + 16, 12, left - 50, y, left, y);
      paintFlow(canvas, tail, area);
    } else {
      final sx = math.max(w * 0.14, left - w * 0.5);
      tail
        ..moveTo(left, y)
        ..cubicTo(left - 60, y + 6, sx + 50, y - 4, sx, y - 24);
      paintFlow(canvas, tail, area, fadeEnd: true, begin: Alignment.centerRight, end: Alignment.centerLeft);
    }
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
