import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flowframe/media.dart';
import 'package:flowframe/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

Future<Uint8List> png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xff112233), ui.BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  try {
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('failed import rolls back earlier files and decoded previews', () async {
    final folder = await Directory.systemTemp.createTemp('rollfold-test-');
    final pool = MediaPool(folder);
    addTearDown(() async {
      pool.dispose();
      await folder.delete(recursive: true);
    });
    final photo = XFile.fromData(await png(16, 16), mimeType: 'image/png');
    final invalid = XFile.fromData(
      Uint8List.fromList([1, 2, 3]),
      mimeType: 'image/png',
    );
    const slot = Piece(kind: 'slot', x: 0, y: 0, w: 100, h: 100);
    await expectLater(
      pool.addBatch([(photo, slot), (invalid, slot)]),
      throwsA(isA<Exception>()),
    );
    expect(await folder.list().toList(), isEmpty);
    expect(pool.images, isEmpty);
    final uploaded = await pool.addBatch([(photo, slot), (photo, slot)]);
    expect(uploaded, hasLength(2));
    expect(pool.images.keys, uploaded.map((p) => p.path));
    await pool.discard(uploaded.first);
    expect(await folder.list().length, 1);
  });

  test(
    'portrait decode respects the supplied pixel budget and keeps its ratio',
    () async {
      final folder = await Directory.systemTemp.createTemp('rollfold-decode-');
      addTearDown(() => folder.delete(recursive: true));
      final photo = await File(
        '${folder.path}/portrait.png',
      ).writeAsBytes(await png(200, 1600));
      final result = await decode(photo, 720, pixelBudget: 80000);
      addTearDown(result.dispose);
      expect(result.width * result.height, lessThanOrEqualTo(80000));
      expect(result.height / result.width, closeTo(8, .1));
    },
  );
}
