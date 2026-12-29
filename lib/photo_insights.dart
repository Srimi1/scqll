import 'dart:io';
import 'dart:ui';
import 'dart:typed_data';
import 'package:image/image.dart' as im;
import 'fold_settings.dart';

/// Compare a tiny, smoothed RGB sample. Use only as a suggestion, never delete.
Future<Uint8List> sampleImage(Image image) async {
  final rec = PictureRecorder();
  Canvas(rec).drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    const Rect.fromLTWH(0, 0, 8, 8),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final picture = rec.endRecording();
  final small = await picture.toImage(8, 8);
  picture.dispose();
  try {
    return (await small.toByteData())!.buffer.asUint8List();
  } finally {
    small.dispose();
  }
}

int averageColor(Uint8List sample) {
  int channel(int index) {
    var sum = 0;
    for (int i = index; i < sample.length; i += 4) {
      sum += sample[i];
    }
    return sum * 4 ~/ sample.length;
  }

  return Color.fromARGB(255, channel(0), channel(1), channel(2)).toARGB32();
}

List<(String, String)> similarPhotos(Map<String, Uint8List> samples) {
  final hits = <(String, String)>[];
  final seen = <String>[];
  for (final entry in samples.entries) {
    for (final other in seen) {
      final a = samples[other]!, b = entry.value;
      var distance = 0;
      for (int i = 0; i < a.length; i++) {
        if (i % 4 != 3) distance += (a[i] - b[i]).abs();
      }
      if (distance < 8 * a.length * 3 / 4) {
        hits.add((other, entry.key));
        break;
      }
    }
    seen.add(entry.key);
  }
  return hits;
}

Future<DateTime?> captureTime(File original) async {
  try {
    final handle = await original.open();
    try {
      final data = await handle.read(256 * 1024);
      final raw = im
          .decodeJpgExif(data)
          ?.exifIfd['DateTimeOriginal']
          ?.toString();
      if (raw == null || raw.length < 19) return null;
      return DateTime.tryParse(
        '${raw.substring(0, 10).replaceAll(':', '-')}${raw.substring(10, 19)}',
      );
    } finally {
      await handle.close();
    }
  } catch (_) {
    return null;
  }
}

/// Preserve user pairs, pin cover, keep undated groups in their relative order.
List<List<String>> moments(FoldSettings rules, Map<String, DateTime> times) {
  final groups = rules.groups.skip(rules.locked ? 1 : 0).toList();
  DateTime? time(List<String> group) =>
      group.map((p) => times[p]).nonNulls.firstOrNull;
  final dated = groups.where((g) => time(g) != null).toList()
    ..sort((a, b) {
      final delta = time(a)!.compareTo(time(b)!);
      return delta == 0
          ? rules.order.indexOf(a.first).compareTo(rules.order.indexOf(b.first))
          : delta;
    });
  final result = <List<String>>[];
  DateTime? previous;
  for (final group in dated) {
    final stamp = time(group)!;
    if (previous == null ||
        stamp.difference(previous) > const Duration(minutes: 90)) {
      result.add([]);
    }
    result.last.addAll(group);
    previous = stamp;
  }
  final undated = groups
      .where((g) => time(g) == null)
      .expand((g) => g)
      .toList();
  if (undated.isNotEmpty) result.add(undated);
  return result;
}

/// Only inspect metadata when the creator explicitly picks Location.
Future<String?> placeLabel(File original) async {
  try {
    final handle = await original.open();
    try {
      final gps = im.decodeJpgExif(await handle.read(256 * 1024))?.gpsIfd;
      if (gps == null) return null;
      String component(int id, String refs, double max) {
        final ref = gps[id].toString().trim().toUpperCase();
        final value = gps[id + 1]!;
        final degrees =
            value.toDouble() +
            value.toDouble(1) / 60 +
            value.toDouble(2) / 3600;
        if (!degrees.isFinite ||
            degrees < 0 ||
            degrees > max ||
            ref.length != 1 ||
            !refs.contains(ref)) {
          throw const FormatException();
        }
        return '${degrees.toStringAsFixed(2)}°$ref';
      }

      return "${component(1, 'NS', 90)}  ${component(3, 'EW', 180)}";
    } finally {
      await handle.close();
    }
  } catch (_) {
    return null;
  }
}
