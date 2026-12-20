import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import 'family_map.dart';
import 'people.dart';

const nasiKey = 'family.nasi.v1';
const _light = Color(0xffffd28b);

/// Keep the portrait outside the InteractiveViewer. Only the map endpoints
/// follow its camera. These rays never take part in kinship or hit testing.
class NasiScene extends StatefulWidget {
  const NasiScene({
    super.key,
    required this.person,
    required this.map,
    required this.camera,
    required this.focus,
    required this.height,
    required this.album,
    required this.actions,
    required this.child,
  });
  final PersonInfo person;
  final FamilyMap map;
  final TransformationController camera;
  final String? focus;
  final double height;
  final VoidCallback album, actions;
  final Widget child;
  @override
  State<NasiScene> createState() => _NasiSceneState();
}

class _NasiSceneState extends State<NasiScene> with TickerProviderStateMixin {
  late final wave = AnimationController(vsync: this, duration: const Duration(milliseconds: 3400));
  late final drift = AnimationController(vsync: this, duration: const Duration(seconds: 9));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The light drifts once when the tree opens and then rests, so a tree
    // left open does not redraw itself on every frame (a weak phone would
    // spend its battery and its smoothness on it). A tap on the portrait
    // sends the gold wave again.
    if (MediaQuery.disableAnimationsOf(context)) {
      drift.stop();
    } else if (!drift.isAnimating && drift.value == 0) {
      drift.forward(from: 0);
    }
  }

  @override
  void dispose() {
    wave.dispose();
    drift.dispose();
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
            child: CustomPaint(
              painter: NasiLight(widget.map, widget.camera, widget.focus, widget.height, drift, wave, still),
            ),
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
                  onTap: () {
                    if (still) {
                      setState(() => wave.value = wave.value == 0 ? 0.5 : 0);
                    } else {
                      wave.forward(from: 0);
                    }
                  },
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
  NasiLight(this.map, this.camera, this.focus, this.header, this.drift, this.wave, this.still)
    : super(repaint: Listenable.merge([camera, drift, wave]));
  final FamilyMap map;
  final TransformationController camera;
  final String? focus;
  final double header;
  final Animation<double> drift, wave;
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

  @override
  void paint(Canvas canvas, Size size) {
    final start = Offset(size.width / 2, (header - 36) / 2);
    final t = wave.value;
    final intensity = math.min(1.0, math.min(t * 6, (1 - t) * 3));
    final glow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (intensity > 0) {
      canvas.drawCircle(start, header * .42, glow..color = _light.withValues(alpha: .5 * intensity));
    }
    for (final id in map.points.keys) {
      final end = endpoint(id);
      if (end.dy < header || !(Offset.zero & size).contains(end)) continue;
      final route = _route(id, start, end);
      final path = route.path;
      final selected = focus == id;
      final strength = selected ? 0.86 : .095;
      canvas.drawPath(
        path,
        stroke
          ..strokeWidth = selected ? 1.35 : .8
          ..color = _light.withValues(alpha: strength),
      );
      final progress = (t * size.height * 2.15 / (end - start).distance).clamp(0.0, 1.0);
      final metric = route.metric;
      if (intensity > 0) {
        final lit = metric.extractPath(0, metric.length * progress);
        canvas.drawPath(
          lit,
          stroke
            ..maskFilter = glow.maskFilter
            ..strokeWidth = 4
            ..color = _light.withValues(alpha: .65 * intensity),
        );
        canvas.drawPath(
          lit,
          stroke
            ..maskFilter = null
            ..strokeWidth = 1.6
            ..color = _light.withValues(alpha: intensity),
        );
      }
      if (!still) {
        final phase = intensity > 0 ? progress : (drift.value + id.hashCode % 100 / 100) % 1;
        final p = metric.getTangentForOffset(metric.length * phase)!.position;
        canvas.drawCircle(
          p,
          intensity > 0 ? 2.4 : 1.3,
          Paint()..color = _light.withValues(alpha: selected || intensity > 0 ? 1 : .42),
        );
      }
      final lit = progress == 1 ? intensity : 0.0;
      final power = math.max(selected ? 0.8 : 0.0, lit);
      if (power > 0) {
        final radius = map.sizes[id]! * .5 * camera.value.getMaxScaleOnAxis();
        canvas.drawCircle(
          end + Offset(0, radius),
          radius + 1,
          stroke
            ..strokeWidth = 3.5
            ..maskFilter = glow.maskFilter
            ..color = _light.withValues(alpha: .83 * power),
        );
        stroke.maskFilter = null;
      }
      canvas.drawCircle(end, 3, glow..color = _light.withValues(alpha: .6 + power * .4));
      canvas.drawCircle(end, 2 + power, Paint()..color = _light);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(NasiLight old) =>
      old.map != map || old.focus != focus || old.header != header || old.still != still;
}
