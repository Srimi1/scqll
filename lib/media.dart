import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:image/image.dart' as im;
import 'package:ffmpeg_kit_flutter_new_min_gpl/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min_gpl/return_code.dart';
import 'package:image_picker/image_picker.dart';
import 'scene.dart';
import 'photo_effects.dart';

Future<void> transcode(List<String> args) async {
  final session = await FFmpegKit.executeWithArguments([
    '-y',
    '-loglevel',
    'error',
    // Some Android emulators report SVE2 but trap on SVE instructions.
    // FFmpeg and x264 each select their own optimized routines.
    if (Platform.isAndroid) ...['-cpuflags', '0'],
    for (final arg in args) ...[
      arg,
      if (Platform.isAndroid && arg == 'libx264') ...['-x264-params', 'asm=0'],
    ],
  ]);
  if (!ReturnCode.isSuccess(await session.getReturnCode())) {
    throw StateError(
      'Media conversion failed. Check video format and available space.',
    );
  }
}

String uniqueName() => DateTime.now().microsecondsSinceEpoch.toString();

const _maxSourcePixels = 100 * 1000 * 1000;
const _maxImagePixels = 12 * 1000 * 1000;
const _tileImagePixels = 28 * 1000 * 1000;

Future<ui.Image> decode(
  File file,
  int width, {
  int pixelBudget = _maxImagePixels,
}) async {
  final data = await ui.ImmutableBuffer.fromFilePath(file.path);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(data);
    try {
      final pixels = descriptor.width * descriptor.height;
      if (pixels <= 0 || pixels > _maxSourcePixels) {
        throw const FormatException(
          'Image dimensions exceed the import limit.',
        );
      }
      final scale = [
        1.0,
        width / descriptor.width,
        math.max(2160, width) / descriptor.height,
        math.sqrt(pixelBudget / pixels),
      ].reduce(math.min);
      final targetWidth = math.max(1, (descriptor.width * scale).floor());
      final targetHeight = math.max(1, (descriptor.height * scale).floor());
      final codec = await descriptor.instantiateCodec(
        targetWidth: targetWidth,
        targetHeight: targetHeight,
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    data.dispose();
  }
}

class MediaPool {
  final Directory dir;
  final images = <String, ui.Image>{};
  final durations = <String, double>{};
  bool closed = false;
  MediaPool(this.dir);
  File file(String path) {
    if (path.isEmpty || path.contains('/') || path.contains('..')) {
      throw const FormatException('Invalid asset');
    }
    return File('${dir.path}/$path');
  }

  File still(Piece p) => file(p.kind == 'video' ? '${p.path}.jpg' : p.path);
  Future<void> ensure(Piece p) async {
    final subject = p.photoStyle.paper.subject;
    if (subject.isNotEmpty && !images.containsKey(subject)) {
      await ensure(p.set(path: subject, photoStyle: const PhotoStyle()));
    }
    if (p.path.isEmpty || images.containsKey(p.path)) return;
    final image = await decode(still(p), 720);
    if (closed) {
      image.dispose();
      return;
    }
    images[p.path] = image;
    if (p.kind == 'video') durations[p.path] = await duration(file(p.path));
  }

  Future<double> duration(File f) async {
    final info = (await FFprobeKit.getMediaInformation(
      f.path,
    )).getMediaInformation();
    return double.tryParse(info?.getDuration() ?? '') ?? 0;
  }

  Future<Piece> add(XFile source, Piece slot) async =>
      (await addBatch([(source, slot)])).single;

  /// Decode and validate all imports before any asset is attached to this pool.
  Future<List<Piece>> addBatch(List<(XFile, Piece)> entries) async {
    if (entries.isEmpty) return [];
    await dir.create(recursive: true);
    final staging = MediaPool(await dir.createTemp('.import-'));
    final imported = <Piece>[];
    final promoted = <File>[];
    try {
      for (final (source, slot) in entries) {
        if (closed) throw StateError('Import cancelled.');
        imported.add(await staging._stage(source, slot));
      }
      for (final piece in imported) {
        for (final key in [
          piece.path,
          if (piece.kind == 'video') '${piece.path}.jpg',
        ]) {
          if (closed) throw StateError('Import cancelled.');
          final destination = file(key);
          if (await destination.exists()) {
            throw StateError('Media name already exists. Retry the import.');
          }
          promoted.add(await staging.file(key).rename(destination.path));
        }
      }
      if (closed) throw StateError('Import cancelled.');
      images.addAll(staging.images);
      durations.addAll(staging.durations);
      staging.images.clear();
      return imported;
    } catch (_) {
      for (final file in promoted) {
        await _removeFile(file);
      }
      rethrow;
    } finally {
      staging.dispose();
      try {
        await staging.dir.delete(recursive: true);
      } on FileSystemException {
        // A later draft deletion also removes unused staging files.
      }
    }
  }

  Future<void> discard(Piece piece) async {
    await removeAsset(piece.path);
    if (piece.kind == 'video') await removeAsset('${piece.path}.jpg');
  }

  Future<void> removeAsset(String key) async {
    final asset = file(key);
    images.remove(key)?.dispose();
    durations.remove(key);
    await _removeFile(asset);
  }

  Future<void> _removeFile(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // Cleanup is best effort. Never replace the original import error.
    }
  }

  Future<Piece> _stage(XFile source, Piece slot) async {
    final video =
        source.mimeType?.startsWith('video/') == true ||
        RegExp(
          r'\.(mov|mp4|m4v|webm|3gp|mkv)$',
          caseSensitive: false,
        ).hasMatch(source.path);
    final key = '${uniqueName()}.${video ? 'mov' : 'photo'}';
    final dest = file(key);
    await source.saveTo(dest.path);
    if (video) {
      await transcode([
        '-i',
        dest.path,
        '-frames:v',
        '1',
        '-vf',
        'scale=720:720:force_original_aspect_ratio=decrease:force_divisible_by=2',
        file('$key.jpg').path,
      ]);
    }
    final p = slot.set(
      kind: video ? 'video' : 'image',
      path: key,
      shape: video ? '' : slot.shape,
      radius: video ? 0 : slot.radius,
      filter: 0,
      exposure: 0,
      photoStyle: const PhotoStyle(),
      zoom: 1,
      dx: 0,
      dy: 0,
      stop: 0,
      start: 0,
    );
    await ensure(p);
    if (video && (durations[key] ?? 0) <= 0) {
      throw const FormatException('Video duration could not be read.');
    }
    return video ? p.set(stop: durations[key]) : p;
  }

  Future<ui.Image> tile(
    Project doc,
    int index,
    int width, {
    bool background = true,
  }) async {
    final high = <String, ui.Image>{};
    final viewport = ui.Rect.fromLTWH(index * 1080.0, 0, 1080, doc.height);
    try {
      final needed = <String, int>{};
      final visible = doc.layers
          .where(
            (p) => p.path.isNotEmpty && p.bounds.inflate(16).overlaps(viewport),
          )
          .map((p) => p.path)
          .toSet();
      for (final p in doc.layers.where((p) => visible.contains(p.path))) {
        final ratio = images[p.path] == null
            ? 1
            : images[p.path]!.width / images[p.path]!.height;
        final size = (math.max(p.w, p.h * ratio) * p.zoom * width / 1080)
            .ceil()
            .clamp(1, 8192);
        final subject = p.photoStyle.paper.subject;
        if (subject.isNotEmpty) {
          needed[subject] = math.max(size, needed[subject] ?? 0);
        }
        if ((needed[p.path] ?? 0) >= size) continue;
        needed[p.path] = size;
      }
      // Bound aggregate decoded pixel memory for this tile. Video and mask
      // derivatives count against the same budget as the original layers.
      final pixelsPerAsset = _tileImagePixels ~/ math.max(1, needed.length);
      for (final asset in needed.entries) {
        high[asset.key] = await decode(
          visible.contains(asset.key)
              ? still(doc.layers.firstWhere((p) => p.path == asset.key))
              : file(asset.key),
          asset.value,
          pixelBudget: pixelsPerAsset,
        );
      }
      return await render(doc, high, index, width, background: background);
    } finally {
      for (final image in high.values) {
        image.dispose();
      }
    }
  }

  void dispose() {
    closed = true;
    for (final i in images.values) {
      i.dispose();
    }
    images.clear();
  }

  Future<Piece> cutout(Piece p) async {
    final image = await decode(file(p.path), 2160);
    final width = image.width, height = image.height;
    final Uint8List pixels;
    try {
      final bytes = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (bytes == null) throw StateError('Could not read photo pixels.');
      pixels = bytes.buffer.asUint8List(
        bytes.offsetInBytes,
        bytes.lengthInBytes,
      );
    } finally {
      image.dispose();
    }
    final tensor = await compute(preprocess, (pixels, width, height));
    final session = await OnnxRuntime().createSessionFromAsset(
      'assets/u2netp.onnx',
    );
    try {
      final input = await OrtValue.fromList(tensor, [1, 3, 320, 320]);
      try {
        final outputs = await session.run({session.inputNames.first: input});
        try {
          final mask = Float32List.fromList(
            (await outputs[session.outputNames.first]!.asFlattenedList())
                .cast<double>(),
          );
          final key = '${uniqueName()}.png';
          try {
            await file(key).writeAsBytes(
              await compute(applyMask, (pixels, width, height, mask)),
            );
            final updated = p.set(
              path: key,
              photoStyle: p.photoStyle.copyWith(
                paper: p.photoStyle.paper.edit({'subject': ''}),
              ),
            );
            await ensure(updated);
            return updated;
          } catch (_) {
            await removeAsset(key);
            rethrow;
          }
        } finally {
          for (final out in outputs.values) {
            await out.dispose();
          }
        }
      } finally {
        await input.dispose();
      }
    } finally {
      await session.close();
    }
  }
}

Float32List preprocess((Uint8List, int, int) input) {
  final (bytes, w, h) = input;
  final out = Float32List(3 * 320 * 320);
  const means = [.485, .456, .406], dev = [.229, .224, .225];
  for (int y = 0; y < 320; y++) {
    for (int x = 0; x < 320; x++) {
      final j = ((y * h ~/ 320) * w + (x * w ~/ 320)) * 4;
      for (int c = 0; c < 3; c++) {
        out[c * 102400 + y * 320 + x] =
            (bytes[j + c] / 255 - means[c]) / dev[c];
      }
    }
  }
  return out;
}

Uint8List applyMask((Uint8List, int, int, Float32List) input) {
  final (pixels, w, h, mask) = input;
  final lo = mask.reduce(math.min), hi = mask.reduce(math.max);
  if (hi - lo < .001) throw StateError('No distinct subject found');
  final matte = im.Image(width: 320, height: 320, numChannels: 1);
  for (int i = 0; i < 102400; i++) {
    matte.setPixelR(
      i % 320,
      i ~/ 320,
      ((mask[i] - lo) * 255 / (hi - lo)).round(),
    );
  }
  final scaled = im.copyResize(
    matte,
    width: w,
    height: h,
    interpolation: im.Interpolation.linear,
  );
  for (int i = 0; i < w * h; i++) {
    pixels[i * 4 + 3] =
        (pixels[i * 4 + 3] * scaled.getPixel(i % w, i ~/ w).r / 255).round();
  }
  return im.encodePng(
    im.Image.fromBytes(
      width: w,
      height: h,
      bytes: pixels.buffer,
      numChannels: 4,
    ),
  );
}
