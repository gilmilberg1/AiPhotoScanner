import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/obsidian.dart';

void main() {
  test('Long days keep a continuous stroke across alternating photo blocks', () async {
    for (final scale in [1.0, 1.6, 3.0]) {
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder)..scale(scale);
      const size = Size(360, 160);
      for (var i = 0; i < 4; i++) {
        RiverSide(last: i == 3, afterHook: i == 0, bendFrom: i.isOdd ? 86 : 0).paint(canvas, size);
        canvas.translate(0, size.height);
      }
      final picture = recorder.endRecording();
      final image = await picture.toImage((size.width * scale).round(), (4 * size.height * scale).round());
      final pixels = (await image.toByteData())!;
      // Compare the brightest point just above and below each join.
      int peak(int y) {
        int alpha(int x) => pixels.getUint8((y * image.width + x) * 4 + 3);
        var best = image.width - (40 * scale).round();
        for (var x = best + 1; x < image.width; x++) {
          if (alpha(x) > alpha(best)) best = x;
        }
        expect(alpha(best), greaterThan(60));
        return best;
      }

      for (var i = 1; i < 4; i++) {
        final y = (i * size.height * scale).round();
        final d = (2 * scale).round();
        expect(peak(y - d), closeTo(peak(y + d), 1), reason: 'join $i at scale $scale');
      }
      image.dispose();
      picture.dispose();
    }
  });
}
