import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flowframe/photo_effects.dart';
import 'package:flutter_test/flutter_test.dart';

const frame = ui.Rect.fromLTWH(0, 0, 256, 128);

Future<ui.Image> draw(int width, void Function(ui.Canvas) record) async {
  final recorder = ui.PictureRecorder();
  record(ui.Canvas(recorder));
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, 128);
  picture.dispose();
  return image;
}

Future<Uint8List> render(
  ui.Image image,
  PhotoStyle style, {
  List<double>? base,
  int left = 0,
  int width = 256,
}) async {
  final photo = await draw(width, (c) {
    c.translate(-left.toDouble(), 0);
    c.clipRect(frame);
    drawStyledPhoto(c, image, frame, frame, style, baseMatrix: base);
  });
  final pixels = await photo.toByteData(format: ui.ImageByteFormat.rawRgba);
  photo.dispose();
  return pixels!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ui.Image image;
  setUpAll(() async {
    image = await draw(256, (c) {
      // Include a transparent edge, a half-transparent band and tonal extremes.
      for (final (i, color) in const [
        (1, 0x80ed8755),
        (2, 0xff102030),
        (3, 0xff808080),
        (4, 0xffc36744),
        (5, 0xff133ec0),
        (6, 0xffe4e4e4),
      ]) {
        c.drawRect(
          ui.Rect.fromLTWH(i * 32.0, 0, 32, 128),
          ui.Paint()..color = ui.Color(color),
        );
      }
    });
  });
  tearDownAll(() => image.dispose());

  test(
    'old documents load neutrally, invalid inputs are bounded and edits persist',
    () {
      expect(PhotoStyle.fromJson(null).isDefault, isTrue);
      expect(
        PhotoStyle.fromJson({
          'look': 'future',
          'overlay': 'unavailable',
        }).isDefault,
        isTrue,
      );
      final style = PhotoStyle.fromJson({
        'look': 'golden',
        'strength': 2,
        'contrast': -3,
        'saturation': 0.6,
        'warmth': double.nan,
        'tint': 1,
        'shadows': -.3,
        'highlights': .1,
        'overlay': 'dust',
        'overlayStrength': -1,
      });
      expect(
        [style.strength, style.contrast, style.warmth, style.overlayStrength],
        [1, -1, 0, 0],
      );
      final edited = style.copyWith(overlayStrength: .4, highlights: .29);
      expect(style.overlayStrength, 0);
      expect(edited.isDefault, isFalse);
      expect(
        PhotoStyle.fromJson(jsonDecode(jsonEncode(edited))).toJson(),
        edited.toJson(),
      );
    },
  );

  test(
    'zero strength leaves legacy exposure intact, adjustments follow the base matrix',
    () async {
      const matrix = <double>[
        1,
        0,
        0,
        0,
        24,
        0,
        1,
        0,
        0,
        24,
        0,
        0,
        1,
        0,
        24,
        0,
        0,
        0,
        1,
        0,
      ];
      const disabled = PhotoStyle(
        look: 'flash',
        strength: 0,
        overlay: 'dust',
        overlayStrength: 0,
      );
      expect(disabled.isDefault, isTrue);
      final plain = await render(image, disabled, base: matrix);
      expect(plain[100 * 4], 152);
      final adjusted = await render(
        image,
        disabled.copyWith(contrast: 1),
        base: matrix,
      );
      expect(adjusted[100 * 4], closeTo(165, 1));
      final mono = await render(image, const PhotoStyle(look: 'noir'));
      expect(mono[140 * 4], mono[140 * 4 + 1]);
      expect(mono[140 * 4], mono[140 * 4 + 2]);
    },
  );

  test(
    'each look produces a distinct grade and preserves source alpha',
    () async {
      final grades = <String>{};
      for (final look in photoLooks) {
        final pixels = await render(image, PhotoStyle(look: look.id));
        final samples = [
          for (int i = 0; i < 8; i++)
            ...pixels.sublist((32 * i + 16) * 4, (32 * i + 17) * 4),
        ];
        expect(grades.add(samples.join(',')), isTrue, reason: look.id);
        expect(samples[3], 0);
        expect(samples[7], 128);
        expect(samples.last, 0);
      }
      expect(grades.length, greaterThanOrEqualTo(17));
    },
  );

  test(
    'overlays preserve cutouts and stay anchored across slide boundaries',
    () async {
      const base = PhotoStyle(look: 'instant');
      final original = await render(image, base);
      for (final overlay in photoOverlays.skip(1)) {
        final style = base.copyWith(overlay: overlay.id, overlayStrength: 1);
        final full = await render(image, style);
        final left = await render(image, style, width: 128);
        final right = await render(image, style, left: 128, width: 128);
        var changed = 0, alphaError = 0, maxDiff = 0;
        for (int i = 0; i < full.length; i++) {
          final x = i % 1024, y = i ~/ 1024;
          final split = (x < 512 ? left : right)[y * 512 + x % 512];
          final diff = (full[i] - split).abs();
          if (diff > maxDiff) maxDiff = diff;
          if (full[i] != original[i]) {
            changed++;
            if (i % 4 == 3) alphaError++;
          }
        }
        expect(changed, greaterThan(0), reason: overlay.id);
        expect(alphaError, 0, reason: overlay.id);
        expect(maxDiff, lessThanOrEqualTo(1), reason: overlay.id);
      }
    },
  );
}
