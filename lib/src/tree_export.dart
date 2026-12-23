// The family tree as one picture: what the map shows, all of it, on the
// app's night background, with a quiet title. Saved to the gallery and
// handed to Android's share sheet.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'glass.dart';

/// Paints [tree] (already captured from the screen) onto the night
/// background, with the title above it. Returns PNG bytes.
Future<List<int>?> composeTreeImage(ui.Image tree, {required double pixelRatio}) async {
  final pad = 40 * pixelRatio;
  final titleHeight = 70 * pixelRatio;
  final footHeight = 44 * pixelRatio;
  // Only what is drawn: the empty margin of the screen is left out.
  final drawn = await _drawnArea(tree) ?? Rect.fromLTWH(0, 0, tree.width.toDouble(), tree.height.toDouble());
  final width = drawn.width + pad * 2;
  final height = drawn.height + titleHeight + footHeight + pad;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final all = Rect.fromLTWH(0, 0, width, height);
  canvas.drawRect(all, Paint()..color = Aurora.night);
  // A soft violet glow from the top, as on the app's screens.
  canvas.drawRect(
    all,
    Paint()
      ..shader = ui.Gradient.radial(Offset(width / 2, 0), math.max(width, height) * .75, [
        const Color(0x553B2A7A),
        const Color(0x003B2A7A),
      ]),
  );
  void text(String s, TextStyle style, double top) {
    final p = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
    )..layout(maxWidth: width - pad * 2);
    p.paint(canvas, Offset((width - p.width) / 2, top));
  }

  text(
    'עץ המשפחה',
    Aurora.hand.copyWith(
      fontSize: 30 * pixelRatio,
      shadows: [Shadow(color: const Color(0xAA8E6BFF), blurRadius: 14 * pixelRatio)],
    ),
    pad * .6,
  );
  canvas.drawImageRect(
    tree,
    drawn,
    Rect.fromLTWH(pad, titleHeight, drawn.width, drawn.height),
    Paint()..filterQuality = FilterQuality.high,
  );
  text(
    'Kinsight',
    TextStyle(fontFamily: 'Heebo', fontSize: 13 * pixelRatio, color: Aurora.muted, letterSpacing: 1.2),
    titleHeight + drawn.height + footHeight * .35,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width.round(), height.round());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data?.buffer.asUint8List();
}

/// The part of [image] that has anything drawn on it.
Future<Rect?> _drawnArea(ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (data == null) return null;
  final w = image.width, h = image.height;
  var left = w, right = -1, top = h, bottom = -1;
  for (var y = 0; y < h; y += 2) {
    final row = y * w * 4;
    for (var x = 0; x < w; x += 2) {
      if (data.getUint8(row + x * 4 + 3) > 10) {
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
  }
  if (right < 0) return null;
  return Rect.fromLTRB(
    left.toDouble(),
    top.toDouble(),
    right + 2.0,
    bottom + 2.0,
  ).intersect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
}

/// Captures the tree area that [key] wraps, at a size where faces and names
/// stay sharp even when the camera had to step back to fit everything.
Future<ui.Image?> captureTree(GlobalKey key, {required double fitScale}) async {
  final box = key.currentContext?.findRenderObject();
  if (box is! RenderRepaintBoundary) return null;
  final ratio = (2.6 / fitScale).clamp(3.0, 6.0);
  return box.toImage(pixelRatio: ratio);
}
