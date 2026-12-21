import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import 'family_map.dart';
import 'people.dart';

const nasiKey = 'family.nasi.v1';
const _duration = Duration(seconds: 5);
const _light = Color(0xffffd28b);

/// Keep the portrait outside the InteractiveViewer. Only the map endpoints
/// follow its camera. These rays never take part in kinship or hit testing.
class NasiScene extends StatefulWidget {
  const NasiScene({
    super.key,
    required this.person,
    required this.map,
    required this.camera,
    required this.height,
    required this.album,
    required this.actions,
    required this.child,
  });
  final PersonInfo person;
  final FamilyMap map;
  final TransformationController camera;
  final double height;
  final VoidCallback album, actions;
  final Widget child;
  @override
  State<NasiScene> createState() => _NasiSceneState();
}

class _NasiSceneState extends State<NasiScene> with SingleTickerProviderStateMixin {
  late final wave = AnimationController(vsync: this, duration: _duration);
  Timer? _reset;

  void illuminate() {
    _reset?.cancel();
    if (MediaQuery.disableAnimationsOf(context)) {
      wave.value = .5;
      _reset = Timer(_duration, wave.reset);
    } else {
      wave.forward(from: 0);
    }
  }

  @override
  void dispose() {
    wave.dispose();
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final diameter = widget.height - 36;
    final still = MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(painter: NasiLight(widget.map, widget.camera, widget.height, wave, still)),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: widget.height),
          child: widget.child,
        ),
        Align(
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                button: true,
                label: 'הארת כל החיבורים',
                child: GestureDetector(
                  key: const ValueKey('nasi-wave'),
                  onLongPress: widget.actions,
                  onTap: illuminate,
                  child: Container(
                    width: diameter,
                    height: diameter,
                    padding: const EdgeInsets.all(2.3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xffffe2af), width: 1.5),
                      boxShadow: const [
                        BoxShadow(color: Color(0x66ffad59), blurRadius: 21),
                        BoxShadow(color: Color(0x55ffd594), blurRadius: 5),
                      ],
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(1),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: _light),
                      ),
                      child: FaceAvatar(widget.person.cover, size: diameter - 10),
                    ),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: 'פתיחת האלבום',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.album,
                  onLongPress: widget.actions,
                  child: SizedBox(
                    height: 35,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final right in [true, false]) ...[
                          Container(
                            width: 41,
                            height: 1,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: right ? [_light, Colors.transparent] : [Colors.transparent, _light],
                              ),
                            ),
                          ),
                          if (right)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xff0c0911),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: const Text(
                                'נשיא הדור',
                                textScaler: TextScaler.noScaling,
                                style: TextStyle(
                                  color: _light,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  shadows: [Shadow(color: Color(0x99ed9947), blurRadius: 10)],
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class NasiLight extends CustomPainter {
  NasiLight(this.map, this.camera, this.header, this.wave, this.still)
    : super(repaint: Listenable.merge([camera, wave]));
  final FamilyMap map;
  final TransformationController camera;
  final double header;
  final Animation<double> wave;
  final bool still;

  Offset endpoint(String id) {
    final p = map.points[id]! - Offset(0, map.sizes[id]! * .51);
    return MatrixUtils.transformPoint(camera.value, p) + Offset(0, header);
  }

  // Reuse the curves across pulse frames until a camera or layout change.
  final _routes = <String, ({Offset start, Offset end, Path path, PathMetric metric})>{};
  ({Offset start, Offset end, Path path, PathMetric metric}) _route(String id, Offset start, Offset end) {
    final old = _routes[id];
    if (old != null && old.start == start && old.end == end) return old;
    final dx = end.dx - start.dx;
    final depth = map.points[id]!.dy;
    final outer = depth > 320;
    // Stagger rays to vertically aligned people on opposite sides of the trunk.
    final side = dx.abs() < 18 ? (outer ? 1.0 : -1.0) : dx.sign;
    final spread = depth < 150 ? 0.0 : side * (outer ? 81.0 : 49.0);
    final bend = (end.dx + spread).clamp(-14.0, start.dx * 2 + 14);
    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..cubicTo(bend, start.dy + 32, bend, end.dy - 48, end.dx, end.dy);
    return _routes[id] = (start: start, end: end, path: path, metric: path.computeMetrics().first);
  }

  static double _smooth(double value) {
    final x = value.clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final start = Offset(size.width / 2, (header - 36) / 2);
    final t = wave.value * _duration.inSeconds;
    final active = t > 0 && t < _duration.inSeconds;
    final fade = _smooth((_duration.inSeconds - t) / .55);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final soft = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    final dot = Paint();
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (active) {
      final glow = still ? 1.0 : fade * _smooth(t / .12) * (.75 + .25 * math.cos(t * 5));
      canvas.drawCircle(
        start,
        (header - 36) / 2 + 1,
        soft
          ..strokeWidth = 5
          ..color = _light.withValues(alpha: .87 * glow),
      );
    }
    for (final id in map.points.keys) {
      final end = endpoint(id);
      if (end.dy < header || !(Offset.zero & size).contains(end)) continue;
      final route = _route(id, start, end);
      canvas.drawPath(
        route.path,
        stroke
          ..strokeWidth = .8
          ..color = _light.withValues(alpha: .095),
      );
      canvas.drawCircle(end, 1.65, dot..color = _light.withValues(alpha: .55));
      if (!active) continue;

      // Match the preview's 0.65–1.29 s travel times, including at different zooms.
      final depth = ((end.dy - header) / (size.height - header)).clamp(0.0, 1.0);
      final travel = .48 + depth * 1.13;
      final metric = route.metric;
      final progress = still ? 1.0 : (t / travel).clamp(0.0, 1.0);
      final lit = progress == 1 ? route.path : metric.extractPath(0, metric.length * progress);
      canvas.drawPath(
        lit,
        soft
          ..strokeWidth = 3.6
          ..color = const Color(0xffffaf40).withValues(alpha: .44 * fade),
      );
      canvas.drawPath(
        lit,
        stroke
          ..strokeWidth = 1.2
          ..color = _light.withValues(alpha: .89 * fade),
      );

      double arrival = 0;
      // Independent moving heads with tapered tails. No ticker runs at rest.
      for (int k = 0; !still && k < 4; k++) {
        final age = t - k * 1.14;
        if (age < 0 || age > travel + .45) continue;
        final delta = (age - travel) / .21;
        arrival = math.max(arrival, math.exp(-delta * delta));
        final head = age / travel;
        for (int j = 0; j < 5; j++) {
          final a = (head - (j + 1) * .052 / travel).clamp(0.0, 1.0);
          final b = (head - j * .052 / travel).clamp(0.0, 1.0);
          if (b <= a) continue;
          final trail = metric.extractPath(a * metric.length, b * metric.length);
          final alpha = fade * (1 - j * .2);
          canvas.drawPath(
            trail,
            soft
              ..strokeWidth = 5
              ..color = _light.withValues(alpha: alpha * .8),
          );
          canvas.drawPath(
            trail,
            stroke
              ..strokeWidth = 2.4 - j * .3
              ..color = const Color(0xfffff5cd).withValues(alpha: alpha),
          );
        }
        if (head <= 1) {
          final pos = metric.getTangentForOffset(head * metric.length)!.position;
          canvas.drawCircle(pos, 2.1, dot..color = Colors.white.withValues(alpha: fade));
        }
      }
      final glow = fade * (still ? 0.65 : .25 * _smooth((t - travel) / .1) + .75 * arrival);
      if (glow > 0) {
        final radius = map.sizes[id]! * .5 * camera.value.getMaxScaleOnAxis();
        canvas.drawCircle(
          end + Offset(0, radius),
          radius + 1,
          soft
            ..strokeWidth = 5
            ..color = _light.withValues(alpha: glow),
        );
        canvas.drawCircle(end, 2 + glow, dot..color = _light.withValues(alpha: glow));
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(NasiLight old) =>
      old.map != map || old.header != header || old.still != still || old.camera != camera || old.wave != wave;
}
