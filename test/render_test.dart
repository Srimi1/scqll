import 'package:flutter_test/flutter_test.dart';
import 'package:flowframe/scene.dart';
import 'dart:ui' as ui;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'reassembled slices preserve a rotated object crossing the seam',
    () async {
      final doc = Project.blank(2, '4:5').edit(
        layers: [
          const Piece(
            kind: 'sticker',
            x: 850,
            y: 210,
            w: 420,
            h: 380,
            angle: 0.53,
            color: 0xffff2244,
            shape: 'square',
          ),
        ],
      );
      Future<List<int>> pixels(int index, int count) async {
        final img = await render(doc, {}, index, 108, count: count);
        final data = (await img.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
        img.dispose();
        return data;
      }

      final whole = await pixels(0, 2),
          left = await pixels(0, 1),
          right = await pixels(1, 1);
      expect(whole.length, 216 * 135 * 4);
      expect(whole.sublist((108 + 40 * 216) * 4, (108 + 40 * 216) * 4 + 4), [
        255,
        34,
        68,
        255,
      ]);
      final combined = [
        for (int y = 0; y < 135; y++) ...[
          ...left.sublist(y * 432, (y + 1) * 432),
          ...right.sublist(y * 432, (y + 1) * 432),
        ],
      ];
      expect(combined, whole);
    },
  );

  test(
    'twenty full-size slides keep an unbroken photo and ordered edges',
    () async {
      final r = ui.PictureRecorder();
      final strip = ui.Canvas(r);
      for (int i = 0; i < 20; i++) {
        strip.drawRect(
          ui.Rect.fromLTWH(i * 108.0, 0, 108, 135),
          ui.Paint()..color = ui.Color.fromARGB(255, 10 * i, 100, 255 - i),
        );
      }
      final picture = r.endRecording();
      final photo = await picture.toImage(2160, 135);
      final doc = Project.blank(20, '4:5').edit(
        layers: [
          const Piece(
            kind: 'image',
            path: 'strip',
            x: 0,
            y: 0,
            w: 21600,
            h: 1350,
          ),
        ],
      );
      for (int i = 0; i < 20; i++) {
        final tile = await render(doc, {'strip': photo}, i, 1080);
        expect((tile.width, tile.height), (1080, 1350));
        final bytes = (await tile.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        expect(bytes.getUint8((670 * 1080 + 540) * 4), i * 10);
        for (final x in [0, 1079]) {
          expect(bytes.getUint8((670 * 1080 + x) * 4 + 1), 100);
        }
        tile.dispose();
      }
      photo.dispose();
      picture.dispose();
    },
  );
}
