import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:ffmpeg_kit_flutter_new_min_gpl/ffprobe_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as im;
import 'package:path_provider/path_provider.dart';
import 'scene.dart';
import 'media.dart';

Uint8List jpeg((Uint8List, int, int) args) => im.encodeJpg(
  im.Image.fromBytes(
    width: args.$2,
    height: args.$3,
    bytes: args.$1.buffer,
    numChannels: 4,
  ),
  quality: 96,
  chroma: im.JpegChroma.yuv444,
);
Future<void> writeImage(ui.Image image, File out) async {
  try {
    final png = out.path.endsWith('.png');
    final bytes = (await image.toByteData(
      format: png ? ui.ImageByteFormat.png : ui.ImageByteFormat.rawRgba,
    ))!.buffer.asUint8List();
    await out.writeAsBytes(
      png ? bytes : await compute(jpeg, (bytes, image.width, image.height)),
    );
  } finally {
    image.dispose();
  }
}

const encoding = [
  '-c:v',
  'libx264',
  '-preset',
  'veryfast',
  '-crf',
  '18',
  '-pix_fmt',
  'yuv420p',
  '-r',
  '30',
  '-c:a',
  'aac',
  '-movflags',
  '+faststart',
];

typedef ClipInfo = ({double duration, bool audio});
Future<ClipInfo> inspectClip(String path) async {
  final info = (await FFprobeKit.getMediaInformation(
    path,
  )).getMediaInformation();
  if (info == null) throw StateError('Cannot read video');
  return (
    duration: double.tryParse(info.getDuration() ?? '') ?? 0,
    audio: info.getStreams().any((s) => s.getType() == 'audio'),
  );
}

class Exporter {
  final Project doc;
  final MediaPool pool;
  final Future<void> Function(List<String>) execute;
  final Future<ClipInfo> Function(String) probe;
  Exporter(
    this.doc,
    this.pool, {
    this.execute = transcode,
    this.probe = inspectClip,
  });
  Future<List<File>> run(
    int width,
    String format,
    void Function(int) progress, {
    bool scroll = false,
    bool reel = false,
    int seconds = 2,
    bool dissolve = false,
    int? only,
  }) async {
    final cache = await getTemporaryDirectory();
    await for (final entry in cache.list(followLinks: false)) {
      if (entry is Directory &&
          entry.path.split('/').last.startsWith('flowframe-')) {
        try {
          if (DateTime.now()
                  .difference((await entry.stat()).modified)
                  .inHours >=
              24) {
            await entry.delete(recursive: true);
          }
        } on FileSystemException {
          continue;
        }
      }
    }
    final root = await cache.createTemp('flowframe-');
    final outputs = <File>[];
    try {
      for (int i = only ?? 0; i < doc.slides; i++) {
        final viewport = ui.Rect.fromLTWH(i * 1080.0, 0, 1080, doc.height);
        final video = doc.layers.any(
          (p) => p.kind == 'video' && p.bounds.overlaps(viewport),
        );
        final out = File(
          '${root.path}/${(i + 1).toString().padLeft(2, '0')}.${video ? 'mp4' : format}',
        );
        if (video) {
          await movie(i, out, viewport);
        } else {
          await writeImage(await pool.tile(doc, i, width), out);
        }
        outputs.add(out);
        progress(outputs.length);
        if (only != null) break;
      }
      if (scroll || reel) {
        final film = await scrolling(
          outputs,
          root,
          vertical: reel,
          seconds: seconds,
          dissolve: dissolve,
        );
        await for (final entry in root.list()) {
          if (entry.path != film.path) await entry.delete();
        }
        return [film];
      }
      return outputs;
    } catch (_) {
      await root.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> movie(int index, File output, ui.Rect viewport) async {
    final work = await output.parent.createTemp('layers');
    final inputs = <String>[], filters = <String>[], audio = <String>[];
    final pieces = <Piece>[];
    int stream = 0;
    double length = doc.layers
        .where((l) => l.kind == 'video')
        .fold(0.0, (longest, l) => math.max(longest, l.stop - l.start));
    final background = doc.canvasPaper.attach([]);
    Future<void> flatten({bool last = false}) async {
      if (stream != 0 &&
          pieces.isEmpty &&
          (!last || doc.canvasPaper.scraps.isEmpty)) {
        return;
      }
      final file = File('${work.path}/$stream.png');
      await writeImage(
        await pool.tile(
          doc.edit(
            layers: pieces,
            canvasPaper: last ? doc.canvasPaper : background,
          ),
          index,
          1080,
          background: stream == 0,
        ),
        file,
      );
      inputs.addAll(['-loop', '1', '-framerate', '30', '-i', file.path]);
      if (stream == 0) {
        filters.add('[0:v]format=rgba[m0]');
      } else {
        filters.add('[m${stream - 1}][$stream:v]overlay=format=auto[m$stream]');
      }
      pieces.clear();
      stream++;
    }

    try {
      for (final p in doc.layers.where((l) => l.bounds.overlaps(viewport))) {
        if (p.kind != 'video') {
          pieces.add(p);
          continue;
        }
        await flatten();
        final path = pool.file(p.path).path;
        final info = await probe(path);
        final duration = (p.stop > 0 ? p.stop : info.duration) - p.start;
        if (duration <= 0) throw StateError('Choose a longer clip');
        length = math.max(duration, length);
        final trimmed = '${work.path}/clip$stream.mp4';
        await execute([
          '-ss',
          '${p.start}',
          '-i',
          path,
          '-t',
          '$duration',
          '-vf',
          'scale=trunc(iw/2)*2:trunc(ih/2)*2',
          ...encoding,
          trimmed,
        ]);
        inputs.addAll([
          if (p.loop) ...['-stream_loop', '-1'],
          '-i',
          trimmed,
        ]);
        final w = math.max(2, p.w.round()), h = math.max(2, p.h.round());
        // Crop a wide panorama before scaling, avoiding a full 20-slide video frame.
        final wide = p.angle == 0 && !p.fit && p.w > 2160;
        final clipped = p.box.intersect(viewport);
        final center = wide ? clipped.center : p.box.center;
        final size = wide
            ? "crop=w='min(iw,ih*$w/$h)':h='min(ih,iw*$h/$w)':exact=1,crop=w='max(1,iw*${clipped.width}/$w)':h='max(1,ih*${clipped.height}/$h)':x=iw*${clipped.left - p.x}/$w:y=ih*${clipped.top - p.y}/$h:exact=1,scale=${math.max(2, clipped.width.round())}:${math.max(2, clipped.height.round())}"
            : p.fit
            ? 'scale=$w:$h:force_original_aspect_ratio=decrease,format=rgba,pad=$w:$h:(ow-iw)/2:(oh-ih)/2:color=black@0'
            : 'scale=$w:$h:force_original_aspect_ratio=increase,crop=$w:$h';
        final rot =
            'rotate=${p.angle}:ow=rotw(${p.angle}):oh=roth(${p.angle}):c=black@0';
        filters.add(
          '[$stream:v]setpts=PTS-STARTPTS,$size,setsar=1,format=rgba,colorchannelmixer=aa=${p.opacity},$rot[v$stream]',
        );
        filters.add(
          '[m${stream - 1}][v$stream]overlay=x=${center.dx - viewport.left}-overlay_w/2:y=${center.dy}-overlay_h/2:format=auto[m$stream]',
        );
        if (p.volume > 0 && info.audio) {
          filters.add(
            '[$stream:a]asetpts=PTS-STARTPTS,volume=${p.volume},apad[a$stream]',
          );
          audio.add('[a$stream]');
        }
        stream++;
      }
      await flatten(last: true);
      if (audio.isNotEmpty) {
        filters.add(
          '${audio.join()}amix=inputs=${audio.length}:normalize=0[sound]',
        );
      }
      await execute([
        ...inputs,
        '-filter_complex',
        filters.join(';'),
        '-map',
        '[m${stream - 1}]',
        if (audio.isNotEmpty) ...['-map', '[sound]'],
        '-t',
        '$length',
        ...encoding,
        output.path,
      ]);
    } finally {
      await work.delete(recursive: true);
    }
  }

  Future<File> scrolling(
    List<File> files,
    Directory root, {
    bool vertical = false,
    int seconds = 2,
    bool dissolve = false,
  }) async {
    if (seconds < 1 || seconds > 5) throw ArgumentError.value(seconds);
    final segments = <String>[];
    final h = vertical ? 1920 : doc.height.round();
    for (int i = 0; i < files.length; i++) {
      final part = File('${root.path}/part$i.mp4');
      final args = <String>[];
      for (final f in [files[i], files[math.min(i + 1, files.length - 1)]]) {
        args.addAll([
          if (f.path.endsWith('.mp4')) ...[
            '-stream_loop',
            '-1',
            '-ss',
            '${seconds * i}',
          ] else ...[
            '-loop',
            '1',
          ],
          '-i',
          f.path,
        ]);
      }
      final start = seconds - .5;
      final size = vertical
          ? 'scale=1080:1920:force_original_aspect_ratio=decrease,pad=1080:1920:(ow-iw)/2:(oh-ih)/2:color=0x101010'
          : 'scale=1080:$h';
      final position = i == files.length - 1
          ? '0'
          : vertical
          ? '1080*max(0\\,(t-$start)*2)'
          : '1080*t/$seconds';
      final transition = vertical && dissolve && i < files.length - 1
          ? "blend=all_expr='A*(1-clip((T-$start)*2,0,1))+B*clip((T-$start)*2,0,1)'"
          : 'hstack,crop=1080:$h:$position:0';
      await execute([
        ...args,
        '-filter_complex',
        '[0:v]$size,setsar=1,fps=30,format=yuv420p[a];[1:v]$size,setsar=1,fps=30,format=yuv420p[b];[a][b]$transition',
        '-an',
        '-t',
        '$seconds',
        ...encoding,
        part.path,
      ]);
      segments.add('file part$i.mp4');
    }
    final manifest = await File(
      '${root.path}/parts.txt',
    ).writeAsString(segments.join('\n'));
    final out = File('${root.path}/Rollfold.mp4');
    await execute([
      '-f',
      'concat',
      '-i',
      manifest.path,
      '-c',
      'copy',
      out.path,
    ]);
    return out;
  }
}
