// The app's look: a dark night with a soft purple glow, frosted glass shapes
// with soft organic edges and a light rim, and thin glowing lines between
// them. Nothing here uses a real blur of what is behind, so it stays smooth
// on simple phones: the glass is painted.

import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'baked.dart';

import 'native.dart';
import 'thumbs.dart';

class Aurora {
  static const night = Color(0xFF09080E);
  static const lilac = Color(0xFFCDBDFF);
  static const violet = Color(0xFF8E6BFF);
  static const deep = Color(0xFF3B2A7A);
  static const text = Color(0xFFF4F1FF);
  static const muted = Color(0xFFA7A1BD);
  static const sheet = Color(0xFF15121F);

  /// The soft style used for day names.
  static const hand = TextStyle(
    fontFamily: 'Heebo',
    fontWeight: FontWeight.w400,
    color: lilac,
    fontSize: 22,
    height: 1.2,
    letterSpacing: 0.3,
    shadows: [Shadow(color: Color(0xAA8E6BFF), blurRadius: 14)],
  );
}

// ---------------------------------------------------------------- shapes

/// A soft organic outline inside [s]: a rounded "squircle" whose edge wobbles
/// a little. The same [seed] always gives the same shape.
Path blobPath(Size s, {int seed = 0, double wobble = 0.05, double squircle = 2.6}) {
  final rnd = math.Random(seed * 7919 + 17);
  final w = s.width, h = s.height;
  final m = math.min(w, h) / 2;
  final j = wobble * m;
  final a = w / 2 - j, b = h / 2 - j;
  final cx = w / 2, cy = h / 2;
  // Few points, so the outline is a soft pebble with gentle bulges.
  final aspect = math.max(w / h, h / w);
  final n = aspect > 1.8 ? 12 : (aspect > 1.25 ? 8 : 6);
  final phase = rnd.nextDouble() * math.pi * 2 / n;
  final e = 2 / squircle;
  final pts = <Offset>[];
  for (var i = 0; i < n; i++) {
    final t = phase + 2 * math.pi * i / n;
    final c = math.cos(t), sn = math.sin(t);
    final x = a * c.sign * math.pow(c.abs(), e);
    final y = b * sn.sign * math.pow(sn.abs(), e);
    final d = math.sqrt(x * x + y * y);
    final k = (rnd.nextDouble() * 2 - 1) * j;
    pts.add(Offset(cx + x + (d == 0 ? 0 : x / d * k), cy + y + (d == 0 ? 0 : y / d * k)));
  }
  final p = Path()..moveTo(pts[0].dx, pts[0].dy);
  for (var i = 0; i < n; i++) {
    final p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n];
    final c1 = p1 + (p2 - p0) / 6, c2 = p2 - (p3 - p1) / 6;
    p.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
  }
  return p..close();
}

class BlobShape {
  const BlobShape({this.seed = 0, this.wobble = 0.05, this.squircle = 2.6});
  final int seed;
  final double wobble, squircle;

  /// A round blob, for faces and people.
  const BlobShape.round(this.seed) : wobble = 0.07, squircle = 2.15;

  /// A long soft capsule, for rows and cards.
  const BlobShape.capsule(this.seed) : wobble = 0.035, squircle = 3.2;

  Path path(Size s) => blobPath(s, seed: seed, wobble: wobble, squircle: squircle);
}

/// Separate outlines in the coordinate system of each reference card.
/// The same path clips the content and paints the rim and halo.
class FeatureShape extends BlobShape {
  const FeatureShape.identify() : _storage = false;
  const FeatureShape.storage() : _storage = true;
  final bool _storage;

  @override
  Path path(Size s) {
    final outline = _storage
        ? (Path()
            ..moveTo(0, 103)
            ..cubicTo(0, 43, 46, 0, 111, 0)
            ..cubicTo(164, 0, 189, 22, 248, 22)
            ..cubicTo(285, 22, 310, 12, 340, 12)
            ..cubicTo(399, 12, 432, 49, 432, 103)
            ..cubicTo(432, 157, 393, 192, 338, 192)
            ..cubicTo(307, 192, 284, 183, 240, 183)
            ..cubicTo(190, 183, 153, 204, 108, 204)
            ..cubicTo(45, 204, 0, 164, 0, 103))
        : (Path()
            ..moveTo(0, 81)
            ..cubicTo(0, 29, 37, 0, 99, 0)
            ..cubicTo(156, 0, 192, 17, 257, 17)
            ..cubicTo(292, 17, 325, 10, 357, 10)
            ..cubicTo(406, 10, 432, 37, 432, 77)
            ..cubicTo(432, 119, 403, 144, 357, 144)
            ..cubicTo(324, 144, 306, 139, 267, 139)
            ..cubicTo(214, 139, 168, 160, 96, 160)
            ..cubicTo(34, 160, 0, 129, 0, 81));
    outline.close();
    return outline.transform(
      (Matrix4.identity()
            ..setEntry(0, 0, s.width / 432)
            ..setEntry(1, 1, s.height / (_storage ? 204 : 160)))
          .storage,
    );
  }
}

/// A pinched glass capsule. Both sides keep their curvature on wide cards.
class GlassCapsule extends BlobShape {
  const GlassCapsule({this.mirror = false, this.waist = .11});
  final bool mirror;
  final double waist;

  @override
  Path path(Size s) {
    final w = s.width, h = s.height;
    final d = h * waist;
    final cap = math.min(w * .32, h * .55);
    final p = Path()
      ..moveTo(0, h * .52)
      ..cubicTo(0, h * .22, cap * .38, 0, cap, 0)
      ..cubicTo(w * .39, 0, w * .46, d, w * .6, d)
      ..cubicTo(w * .73, d, w * .75, d * .5, w - cap * .84, d * .5)
      ..cubicTo(w - cap * .24, d * .5, w, h * .26, w, h * .51)
      ..cubicTo(w, h * .8, w - cap * .32, h - d * .55, w - cap * .9, h - d * .55)
      ..cubicTo(w * .74, h - d * .55, w * .68, h - d, w * .57, h - d)
      ..cubicTo(w * .44, h - d, w * .36, h, cap, h)
      ..cubicTo(cap * .34, h, 0, h * .84, 0, h * .52)
      ..close();
    return mirror
        ? p.transform(
            (Matrix4.identity()
                  ..setEntry(0, 0, -1)
                  ..setEntry(0, 3, w))
                .storage,
          )
        : p;
  }
}

class _BlobClipper extends CustomClipper<Path> {
  const _BlobClipper(this.shape);
  final BlobShape shape;

  @override
  Path getClip(Size size) => shape.path(size);

  @override
  bool shouldReclip(_BlobClipper old) => old.shape != shape;
}

class _GlassBack extends CustomPainter {
  _GlassBack(this.shape, this.glow, this.tint);
  final BlobShape shape;
  final double glow;
  final Color? tint;

  @override
  void paint(Canvas canvas, Size size) {
    final path = shape.path(size);
    final r = Offset.zero & size;
    if (glow > 0) {
      canvas.drawPath(
        path,
        Paint()
          ..color = Aurora.violet.withValues(alpha: glow)
          ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 18),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x15FFFFFF), Color(0x08FFFFFF)],
        ).createShader(r),
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.55, -0.9),
          radius: 1.3,
          colors: [(tint ?? Aurora.violet).withValues(alpha: 0.1), (tint ?? Aurora.violet).withValues(alpha: 0)],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_GlassBack old) => old.glow != glow || old.tint != tint || old.shape != shape;
}

class _GlassRim extends CustomPainter {
  _GlassRim(this.shape, this.strength);
  final BlobShape shape;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    final path = shape.path(size);
    final r = Offset.zero & size;
    canvas.save();
    canvas.clipPath(path);
    if (shape is FeatureShape) {
      // Reflect a broad light on the left shoulder, with a second much
      // narrower reflection along the concave lower edge.
      final edge = Paint()..style = PaintingStyle.stroke;
      canvas.drawPath(
        path,
        edge
          ..strokeWidth = size.height * .16
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0x88F2EEFF), Color(0x15B4A7EE), Color(0x42A69DE5), Color(0x0DDACBFF)],
            stops: [0, .25, .62, 1],
          ).createShader(r)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );
      canvas.drawPath(
        path,
        edge
          ..strokeWidth = 3
          ..shader = LinearGradient(
            colors: [
              Colors.white.withValues(alpha: strength),
              Aurora.lilac.withValues(alpha: strength * .48),
              Aurora.lilac.withValues(alpha: strength * .26),
            ],
          ).createShader(r)
          ..maskFilter = null,
      );
      canvas.restore();
      return;
    }
    // A milky frosted band just inside the edge, like thick glass.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..color = const Color(0xFFE6DDFF).withValues(alpha: 0.2 * strength)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    // Light catching the top of the glass.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.center,
          colors: [
            Colors.white.withValues(alpha: 0.5 * strength),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(r)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    canvas.restore();
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFFEDE6FF).withValues(alpha: 0.95 * strength),
            Aurora.lilac.withValues(alpha: 0.5 * strength),
            Aurora.lilac.withValues(alpha: 0.8 * strength),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_GlassRim old) => old.strength != strength || old.shape != shape;
}

/// A piece of frosted glass in a soft organic shape. With [image], a photo
/// fills the shape and fades darker at the bottom, so text on it reads well.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    this.child,
    this.shape = const BlobShape(),
    this.glow = 0.28,
    this.rim = 1,
    this.padding = EdgeInsets.zero,
    this.image,
    this.fade = true,
    this.tint,
    this.onTap,
    this.onLongPress,
  });

  final Widget? child;
  final BlobShape shape;
  final double glow, rim;
  final EdgeInsetsGeometry padding;
  final Widget? image;
  final bool fade;
  final Color? tint;
  final VoidCallback? onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    Widget inside = Padding(padding: padding, child: child);
    if (image != null) {
      inside = Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(child: image!),
          if (fade)
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0x15000000), Color(0xD9090712)],
                    stops: [0, 0.36, 1],
                  ),
                ),
              ),
            ),
          inside,
        ],
      );
    }
    if (onTap != null || onLongPress != null) {
      inside = Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          splashColor: Aurora.lilac.withValues(alpha: 0.12),
          highlightColor: Aurora.lilac.withValues(alpha: 0.06),
          child: inside,
        ),
      );
    }
    return RepaintBoundary(
      child: BakedPaint(
        margin: 56,
        painter: _GlassBack(shape, glow, tint),
        foregroundPainter: _GlassRim(shape, rim),
        child: ClipPath(clipper: _BlobClipper(shape), child: inside),
      ),
    );
  }
}

// ---------------------------------------------------------------- the night

/// The dark background with a soft purple glow at the top.
class AuroraBackground extends StatelessWidget {
  const AuroraBackground({super.key});

  @override
  Widget build(BuildContext context) => const RepaintBoundary(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Aurora.night,
        gradient: RadialGradient(
          center: Alignment(0.7, -1.05),
          radius: 1.25,
          colors: [Color(0x402F1F6E), Color(0x00090810)],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-0.9, 0.55),
            radius: 1.1,
            colors: [Color(0x261E1450), Color(0x00090810)],
          ),
        ),
        child: SizedBox.expand(),
      ),
    ),
  );
}

/// A soft dark fade under the status bar, so the clock reads over photos.
class StatusScrim extends StatelessWidget {
  const StatusScrim({super.key});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return IgnorePointer(
      child: Container(
        height: top + 12,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xF209080E), Color(0x0009080E)],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- titles

/// Strands of light that start thin far from the title and open up behind
/// it, with a soft haze around the title.
class LightStreak extends CustomPainter {
  LightStreak({required this.rtl, required this.inset});
  final bool rtl;
  final double inset;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    canvas.save();
    if (!rtl) {
      canvas.translate(w, 0);
      canvas.scale(-1, 1);
    }
    final area = Rect.fromLTRB(inset, 0, w * .8, 52);
    for (final offset in [0.0, -10.0, 11.0]) {
      final main = offset == 0;
      final p = Path()
        ..moveTo(inset, 32)
        ..cubicTo(w * .34, 78, w * .49, 15 + offset, w * .8, 19 + offset);
      final ink = Paint()
        ..style = PaintingStyle.stroke
        ..shader = const LinearGradient(
          colors: [Color(0x00D7D2FF), Color(0x99C6BBEC), Color(0xFFDED6FF), Color(0x00BDADEB)],
          stops: [0, .28, .7, 1],
        ).createShader(area);
      if (main) {
        canvas.drawPath(
          p,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 8
            ..shader = const LinearGradient(colors: [Color(0x00AE95FF), Color(0x99AE95FF)]).createShader(area)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        );
      } else {
        ink
          ..color = const Color(0x44FFFFFF)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5);
      }
      canvas.drawPath(p, ink..strokeWidth = main ? 2.1 : 1.5);
    }
    canvas.translate(w * .85, 23);
    canvas.scale(w / 84, 1);
    final flare = Rect.fromCircle(center: Offset.zero, radius: 23);
    canvas.drawOval(
      flare,
      Paint()..shader = const RadialGradient(colors: [Color(0x55B3A0FF), Color(0x009582DA)]).createShader(flare),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(LightStreak old) => old.rtl != rtl || old.inset != inset;
}

/// The big title at the top of a screen, with a streak of light behind it,
/// an optional line under it and buttons on the other side.
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.title, {super.key, this.subtitle, this.actions = const []});
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(22, top + 10, 10, 8),
      child: CustomPaint(
        painter: LightStreak(rtl: rtl, inset: actions.isEmpty ? 12 : 46),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontFamily: 'Heebo',
                        fontSize: 26,
                        height: 1.55,
                        fontWeight: FontWeight.w700,
                        color: Aurora.text,
                        shadows: [Shadow(color: Color(0x888E6BFF), blurRadius: 18)],
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: const TextStyle(fontFamily: 'Heebo', fontSize: 12, color: Aurora.muted),
                      ),
                  ],
                ),
              ),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }
}

/// A section name inside a screen, with an optional link on the other side.
class GlassSection extends StatelessWidget {
  const GlassSection(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(22, 10, 12, 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontFamily: 'Heebo', fontSize: 16, fontWeight: FontWeight.w700, color: Aurora.text),
          ),
        ),
        if (action != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: Aurora.lilac,
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(fontFamily: 'Heebo', fontSize: 12),
            ),
            child: Text(action!),
          ),
      ],
    ),
  );
}

// ---------------------------------------------------------------- lines

/// Thin glowing curves joining points, drawn behind shapes.
class LinksPainter extends CustomPainter {
  LinksPainter(this.links, {this.alpha = 0.5, this.arch = false});
  final bool arch;
  final List<(Offset, Offset)> links;
  final double alpha;

  @override
  void paint(Canvas canvas, Size size) {
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..color = Aurora.violet.withValues(alpha: alpha * 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..color = Aurora.lilac.withValues(alpha: alpha);
    for (final (a, b) in links) {
      final p = Path()..moveTo(a.dx, a.dy);
      if (arch) {
        final y = (a.dy + b.dy) / 2 + (a.dy > b.dy ? -44 : 44);
        p.cubicTo(a.dx, y, b.dx, y, b.dx, b.dy);
      } else if ((b.dx - a.dx).abs() > (b.dy - a.dy).abs()) {
        final mx = (a.dx + b.dx) / 2;
        p.cubicTo(mx, a.dy, mx, b.dy, b.dx, b.dy);
      } else {
        final my = (a.dy + b.dy) / 2;
        p.cubicTo(a.dx, my, b.dx, my, b.dx, b.dy);
      }
      canvas.drawPath(p, glow);
      canvas.drawPath(p, line);
    }
  }

  @override
  bool shouldRepaint(LinksPainter old) => old.links != links || old.alpha != alpha || old.arch != arch;
}

/// A short glowing curve from one point across to another, between two
/// stacked shapes. [from] and [to] are fractions of the width from the start.
class LinkGap extends StatelessWidget {
  const LinkGap({super.key, required this.from, required this.to, this.height = 26, this.inset = 6});
  final double from, to, height, inset;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, c) {
          double x(double f) => rtl ? c.maxWidth * (1 - f) : c.maxWidth * f;
          return CustomPaint(painter: LinksPainter([(Offset(x(from), -inset), Offset(x(to), height + 6))]));
        },
      ),
    );
  }
}

/// A day name in soft italic, a glowing line coming in from the side and
/// curling down along the day's photos.
class DayHeading extends StatelessWidget {
  const DayHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(0, 18, 24, 8),
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            SizedBox(width: 30, height: 40, child: CustomPaint(painter: _Curl(rtl))),
            const SizedBox(width: 4),
            Transform(
              transform: Matrix4.skewX(rtl ? 0.2 : -0.2),
              alignment: Alignment.center,
              child: Text(text, style: Aurora.hand),
            ),
            const SizedBox(width: 10),
            Expanded(child: CustomPaint(painter: _Trail(rtl))),
          ],
        ),
      ),
    );
  }
}

class _Curl extends CustomPainter {
  _Curl(this.rtl);
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    double x(double f) => rtl ? w * (1 - f) : w * f;
    // From the name, out to the side, and down into the line along the day.
    final p = Path()
      ..moveTo(x(1), h * 0.45)
      ..cubicTo(x(0.4), h * 0.45, x(0.25), h * 0.6, x(0.27), h * 1.3);
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..color = Aurora.lilac.withValues(alpha: 0.6),
    );
  }

  @override
  bool shouldRepaint(_Curl old) => old.rtl != rtl;
}

class _Trail extends CustomPainter {
  _Trail(this.rtl);
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    double x(double f) => rtl ? w * (1 - f) : w * f;
    final p = Path()
      ..moveTo(x(0), h * 0.5)
      ..cubicTo(x(0.4), h * 0.52, x(0.7), h * 0.38, x(1), h * 0.3);
    final r = Offset.zero & size;
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
          end: rtl ? Alignment.centerLeft : Alignment.centerRight,
          colors: [Aurora.lilac.withValues(alpha: 0.7), Aurora.lilac.withValues(alpha: 0)],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_Trail old) => old.rtl != rtl;
}

// ---------------------------------------------------------------- buttons

/// A light lilac pill button with dark text, like "התחל" and "תן שם".
class PillButton extends StatelessWidget {
  const PillButton({super.key, required this.label, required this.onPressed, this.icon});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      boxShadow: [BoxShadow(color: Aurora.violet.withValues(alpha: 0.45), blurRadius: 16)],
    ),
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: Aurora.lilac,
        foregroundColor: const Color(0xFF1B1238),
        minimumSize: const Size(84, 42),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontFamily: 'Heebo', fontWeight: FontWeight.w700, fontSize: 15),
      ),
      child: icon == null
          ? Text(label)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [Icon(icon, size: 18), const SizedBox(width: 6), Text(label)],
            ),
    ),
  );
}

/// A small soft pill for a count, like "248 תמונות".
class CountPill extends StatelessWidget {
  const CountPill(this.text, {super.key, this.size = 12.5});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(color: Aurora.lilac.withValues(alpha: 0.82), borderRadius: BorderRadius.circular(20)),
    child: Text(
      text,
      style: TextStyle(
        fontFamily: 'Heebo',
        fontSize: size,
        fontWeight: FontWeight.w600,
        color: const Color(0xFF1B1238),
      ),
    ),
  );
}

/// Text that sits on a photo: white, with a soft shadow.
TextStyle onPhoto(double size, {FontWeight weight = FontWeight.w800}) => TextStyle(
  fontFamily: 'Heebo',
  fontSize: size,
  fontWeight: weight,
  color: Colors.white,
  height: 1.15,
  shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 10)],
);

/// A magic wand with a five-pointed star, for cleanup.
class WandIcon extends StatelessWidget {
  const WandIcon({super.key, this.size = 26, this.color});
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _Wand(color ?? IconTheme.of(context).color ?? Colors.white)),
  );
}

class _Wand extends CustomPainter {
  _Wand(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    canvas.drawLine(
      Offset(s * 0.16, s * 0.86),
      Offset(s * 0.58, s * 0.44),
      Paint()
        ..color = color
        ..strokeWidth = s * 0.1
        ..strokeCap = StrokeCap.round,
    );
    final c = Offset(s * 0.72, s * 0.28);
    final star = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? s * 0.2 : s * 0.085;
      final a = -math.pi / 2 + i * math.pi / 5;
      final p = c + Offset(math.cos(a) * r, math.sin(a) * r);
      i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      star..close(),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.07
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(Offset(s * 0.3, s * 0.2), s * 0.05, Paint()..color = color);
    canvas.drawCircle(Offset(s * 0.9, s * 0.66), s * 0.045, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Wand old) => old.color != color;
}

// ---------------------------------------------------------------- big photos

/// A photo sharp enough for a large shape: the grid picture first, then a
/// bigger one. [focus] (0..1 in each direction) keeps a face in view.
class BigPhoto extends StatefulWidget {
  const BigPhoto(this.id, {super.key, this.max = 720, this.focus});
  final int id;
  final int max;
  final Offset? focus;

  @override
  State<BigPhoto> createState() => _BigPhotoState();
}

class _BigPhotoState extends State<BigPhoto> {
  // ignore: prefer_collection_literals
  static final _cache = LinkedHashMap<int, Uint8List>();
  static final _loading = <int, Future<Uint8List?>>{};
  Uint8List? _bytes;
  ThumbRequest? _req;

  /// Up to 640 px the phone's stored 512 px thumbnail is sharp enough, and it
  /// comes in a few milliseconds; only bigger asks decode the original.
  bool get _small => widget.max <= 640;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(BigPhoto old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) {
      _req?.cancelled = true;
      _bytes = null;
      _load();
    }
  }

  @override
  void dispose() {
    _req?.cancelled = true;
    super.dispose();
  }

  void _load() {
    final id = widget.id;
    if (_small) {
      _bytes = ThumbCache.large.peek(id);
      if (_bytes != null) return;
      final req = _req = ThumbCache.large.request(id);
      req.completer.future.then((b) {
        if (mounted && widget.id == id && b != null) setState(() => _bytes = b);
      });
      return;
    }
    _bytes = _cache[id];
    if (_bytes != null) return;
    final f = _loading[id] ??= Native.image(id, widget.max).catchError((_) => null).then((b) {
      _loading.remove(id);
      if (b != null) {
        _cache[id] = b;
        while (_cache.length > 40) {
          _cache.remove(_cache.keys.first);
        }
      }
      return b;
    });
    f.then((b) {
      if (mounted && widget.id == id && b != null) setState(() => _bytes = b);
    });
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.focus;
    final align = f == null ? Alignment.center : Alignment((f.dx * 2 - 1).clamp(-1, 1), (f.dy * 2 - 1).clamp(-1, 1));
    final b = _bytes;
    if (b == null) {
      return FittedBox(
        fit: BoxFit.cover,
        alignment: align,
        clipBehavior: Clip.hardEdge,
        child: SizedBox.square(dimension: 256, child: PhotoThumb(widget.id)),
      );
    }
    return Image.memory(
      b,
      fit: BoxFit.cover,
      alignment: align,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, _, _) => PhotoThumb(widget.id),
    );
  }
}
