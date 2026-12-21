// A message with "ביטול" stays five seconds, with a ring that empties as the
// time runs out. It can still be swiped away at once.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'glass.dart';

const undoTime = Duration(seconds: 5);

/// A floating message whose action undoes what just happened.
SnackBar undoBar(String text, VoidCallback undo, {String label = 'ביטול'}) => SnackBar(
  content: Row(
    children: [
      const CountdownRing(duration: undoTime),
      const SizedBox(width: 12),
      Expanded(child: Text(text)),
    ],
  ),
  action: SnackBarAction(label: label, onPressed: undo),
  behavior: SnackBarBehavior.floating,
  duration: undoTime,
  // A message with an action would otherwise stay until it is swiped away.
  persist: false,
  dismissDirection: DismissDirection.horizontal,
);

/// A thin ring that runs out over [duration], with the seconds left inside.
class CountdownRing extends StatelessWidget {
  const CountdownRing({super.key, required this.duration, this.size = 28});
  final Duration duration;
  final double size;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 1, end: 0),
    duration: duration,
    builder: (_, left, _) => SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _Ring(left),
        child: Center(
          child: Text(
            '${(left * duration.inSeconds).ceil()}',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Aurora.lilac),
          ),
        ),
      ),
    ),
  );
}

class _Ring extends CustomPainter {
  const _Ring(this.left);
  final double left;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final rect = r.deflate(2);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = Aurora.lilac.withValues(alpha: .18),
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * left,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..color = Aurora.lilac,
    );
  }

  @override
  bool shouldRepaint(_Ring old) => old.left != left;
}
