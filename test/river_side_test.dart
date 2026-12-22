import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/obsidian.dart';

void main() {
  test('A day drawn group by group is one unbroken curve', () async {
    for (final scale in [1.0, 1.6, 3.0]) {
      const size = Size(360, 160), narrow = [175.0, 246.0];
      Future<(Image, ByteData)> draw(void Function(Canvas) paint) async {
        final recorder = PictureRecorder();
        paint(Canvas(recorder)..scale(scale));
        final image = await recorder.endRecording().toImage(
          (size.width * scale).round(),
          (4 * size.height * scale).round(),
        );
        return (image, (await image.toByteData())!);
      }

      // The day in four groups, and the same day as one piece.
      final (parts, partPixels) = await draw((canvas) {
        for (var i = 0; i < 4; i++) {
          RiverSide(last: i == 3, afterHook: i == 0, before: i * 160.0, total: 640, narrow: narrow).paint(canvas, size);
          canvas.translate(0, size.height);
        }
      });
      final (whole, wholePixels) = await draw((canvas) {
        RiverSide(last: true, afterHook: true, total: 640, narrow: narrow).paint(canvas, const Size(360, 640));
      });
      // The brightest point of a row, near the right edge.
      int peak(Image image, ByteData pixels, int y) {
        int alpha(int x) => pixels.getUint8((y * image.width + x) * 4 + 3);
        var best = image.width - (45 * scale).round();
        for (var x = best + 1; x < image.width; x++) {
          if (alpha(x) > alpha(best)) best = x;
        }
        expect(alpha(best), greaterThan(60));
        return best;
      }

      for (var i = 1; i < 4; i++) {
        final y = (i * size.height * scale).round();
        for (final dy in [-2, 2]) {
          expect(
            peak(parts, partPixels, y + dy),
            closeTo(peak(whole, wholePixels, y + dy), 1),
            reason: 'join $i at scale $scale',
          );
        }
      }
      parts.dispose();
      whole.dispose();
    }
  });
}
