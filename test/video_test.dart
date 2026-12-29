import 'package:flowframe/paper.dart';
import 'dart:io';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowframe/media.dart';
import 'package:flowframe/export.dart';
import 'package:flowframe/scene.dart';

Future<void> ffmpeg(List<String> args) async {
  final r = await Process.run('ffmpeg', ['-v', 'error', '-y', ...args]);
  expect(r.exitCode, 0, reason: r.stderr as String);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'wide video reaches last tile with AAC audio and a foreground layer',
    () async {
      final dir = await Directory.systemTemp.createTemp('flowframe-video-test');
      try {
        final clip = File('${dir.path}/movie.mp4');
        await ffmpeg([
          '-f',
          'lavfi',
          '-i',
          'color=red:s=640x360:r=30',
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=400',
          '-t',
          '0.5',
          '-pix_fmt',
          'yuv420p',
          '-c:v',
          'libx264',
          '-c:a',
          'aac',
          clip.path,
        ]);
        final doc = Project.blank(20, '4:5').edit(
          layers: [
            const Piece(
              kind: 'video',
              x: 0,
              y: 0,
              w: 21600,
              h: 1350,
              path: 'movie.mp4',
              stop: .4,
            ),
            const Piece(
              kind: 'video',
              x: 0,
              y: 0,
              w: 1080,
              h: 1350,
              path: 'first-slide-only.mp4',
              stop: 4,
            ),
            const Piece(
              kind: 'sticker',
              x: 20555,
              y: 30,
              w: 90,
              h: 90,
              shape: 'circle',
            ),
          ],
        );
        final out = File('${dir.path}/20.mp4');
        final exporter = Exporter(
          doc,
          MediaPool(dir),
          execute: ffmpeg,
          probe: (_) async => (duration: .5, audio: true),
        );
        await exporter.movie(
          19,
          out,
          const Rect.fromLTWH(20520, 0, 1080, 1350),
        );
        final probe = await Process.run('ffprobe', [
          '-v',
          'error',
          '-show_streams',
          out.path,
        ]);
        expect(probe.stdout, contains('codec_name=aac'));
        expect(probe.stdout, contains('width=1080'));
        expect(probe.stdout, contains('height=1350'));
        expect(probe.stdout, contains('nb_frames=12'));
        final result = await Process.run('ffmpeg', [
          '-v',
          'error',
          '-i',
          out.path,
          '-frames:v',
          '1',
          '-vf',
          'crop=2:2:540:670',
          '-f',
          'rawvideo',
          '-pix_fmt',
          'rgb24',
          '-',
        ], stdoutEncoding: null);
        final rgb = result.stdout as List<int>;
        expect(rgb[0], greaterThan(230));
        expect(rgb[1], lessThan(25));
        final decorated = doc.edit(
          layers: [doc.layers.first],
          canvasPaper: const Paper(
            scraps: [Scrap('note', page: 19, color: 0xff00ff00, angle: 0)],
          ),
        );
        final sticker = Exporter(
          decorated,
          MediaPool(dir),
          execute: ffmpeg,
          probe: (_) async => (duration: .5, audio: true),
        );
        await sticker.movie(19, out, const Rect.fromLTWH(20520, 0, 1080, 1350));
        final frame = await Process.run('ffmpeg', [
          '-v',
          'error',
          '-i',
          out.path,
          '-frames:v',
          '1',
          '-vf',
          'crop=2:2:540:670',
          '-f',
          'rawvideo',
          '-pix_fmt',
          'rgb24',
          '-',
        ], stdoutEncoding: null);
        expect((frame.stdout as List<int>)[1], greaterThan(220));
      } finally {
        await dir.delete(recursive: true);
      }
    },
    skip: Platform.environment['FLOWFRAME_FFMPEG_TEST'] != '1',
  );
}
