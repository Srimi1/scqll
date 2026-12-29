import 'dart:io';
import 'package:flowframe/export.dart';
import 'package:flowframe/media.dart';
import 'package:flowframe/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'video_test.dart' show ffmpeg;

void main() {
  test('vertical reels have matching slide and dissolve duration', () async {
    final dir = await Directory.systemTemp.createTemp('rollfold-reel');
    addTearDown(() => dir.delete(recursive: true));
    final frames = <File>[];
    for (final color in ['red', 'green']) {
      final f = File('${dir.path}/$color.png');
      await ffmpeg([
        '-f',
        'lavfi',
        '-i',
        'color=$color:s=320x400',
        '-frames:v',
        '1',
        f.path,
      ]);
      frames.add(f);
    }
    final exporter = Exporter(
      Project.blank(2, '4:5'),
      MediaPool(dir),
      execute: ffmpeg,
    );
    for (final dissolve in [false, true]) {
      final output = await exporter.scrolling(
        frames,
        dir,
        vertical: true,
        seconds: 1,
        dissolve: dissolve,
      );
      final probe = await Process.run('ffprobe', [
        '-v',
        'error',
        '-show_streams',
        output.path,
      ]);
      expect(probe.stdout, contains('width=1080'));
      expect(probe.stdout, contains('height=1920'));
      expect(probe.stdout, contains('nb_frames=60'));
    }
  }, skip: Platform.environment['FLOWFRAME_FFMPEG_TEST'] != '1');
}
