// Soft glows and glass edges are drawn with blurs, and a phone's graphics
// chip has to redo every blur on every frame while the screen scrolls. On a
// simple phone that makes scrolling heavy. BakedPaint draws such a painter
// once into a picture and then only places that picture, which costs almost
// nothing, until the painter or the size changes.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

class BakedPaint extends StatefulWidget {
  const BakedPaint({super.key, this.painter, this.foregroundPainter, this.margin = 0, this.child});

  final CustomPainter? painter, foregroundPainter;

  /// How far the painters draw outside their box (glows, lines that run on).
  final double margin;
  final Widget? child;

  @override
  State<BakedPaint> createState() => _BakedPaintState();
}

class _BakedPaintState extends State<BakedPaint> {
  final _back = _Bake(), _front = _Bake();

  @override
  void didUpdateWidget(BakedPaint old) {
    super.didUpdateWidget(old);
    _back.check(old.painter, widget.painter);
    _front.check(old.foregroundPainter, widget.foregroundPainter);
  }

  @override
  void dispose() {
    _back.drop();
    _front.drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return CustomPaint(
      painter: widget.painter == null ? null : _Placed(_back, widget.painter!, widget.margin, dpr),
      foregroundPainter: widget.foregroundPainter == null
          ? null
          : _Placed(_front, widget.foregroundPainter!, widget.margin, dpr),
      child: widget.child,
    );
  }
}

/// One baked picture and what it was baked for.
class _Bake {
  ui.Image? image;
  Size? size;
  double? dpr;

  void check(CustomPainter? old, CustomPainter? now) {
    if (now == null || old == null || old.runtimeType != now.runtimeType || now.shouldRepaint(old)) drop();
  }

  void drop() {
    image?.dispose();
    image = null;
  }
}

class _Placed extends CustomPainter {
  _Placed(this.bake, this.inner, this.margin, this.dpr);
  final _Bake bake;
  final CustomPainter inner;
  final double margin, dpr;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (bake.image == null || bake.size != size || bake.dpr != dpr) {
      bake.drop();
      final w = size.width + margin * 2, h = size.height + margin * 2;
      final rec = ui.PictureRecorder();
      final c = Canvas(rec)
        ..scale(dpr)
        ..translate(margin, margin);
      inner.paint(c, size);
      final pic = rec.endRecording();
      bake.image = pic.toImageSync((w * dpr).ceil(), (h * dpr).ceil());
      pic.dispose();
      bake.size = size;
      bake.dpr = dpr;
    }
    final img = bake.image!;
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromLTWH(-margin, -margin, img.width / dpr, img.height / dpr),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  // The bake itself decides when to redraw; a new picture means a new paint.
  @override
  bool shouldRepaint(_Placed old) => old.bake.image != bake.image || bake.image == null || old.dpr != dpr;
}
