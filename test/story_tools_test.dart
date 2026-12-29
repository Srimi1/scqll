import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flowframe/drafts.dart';
import 'package:flowframe/fold.dart';
import 'package:flowframe/paper.dart';
import 'package:flowframe/personal_style.dart';
import 'package:flowframe/photo_effects.dart';
import 'package:flowframe/photo_insights.dart';
import 'package:flowframe/scene.dart';
import 'package:flowframe/story_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

void main() {
  final settings = FoldSettings(
    order: ['a', 'b', 'c', 'd', 'e'],
    locked: true,
    pairs: {'b'},
    focus: {'d': const Rect.fromLTWH(0, 0, 1, 1)},
  );
  final aspects = {for (final id in settings.order) id: 1.0};
  final doc = compose(Project.blank(3, '4:5'), settings, aspects);
  test('alternate cut excludes all references to omitted photos', () {
    final selected = subset(settings, {'c', 'e'});
    final cut = compose(doc, selected, aspects);
    expect(cut.fold!.locked, false);
    expect(cut.fold!.pairs, isEmpty);
    expect(cut.fold!.focus, isEmpty);
    expect(cut.layers.map((p) => p.path), ['c', 'e']);
    expect(doc.layers, hasLength(5));
  });
  test('route adds a cover and shifts original layers once', () {
    final original = doc.edit(
      canvasPaper: const Paper(scraps: [Scrap('note', page: 1, text: 'Goa')]),
    );
    final trip = itinerary(original, ['Mumbai', 'Goa', 'Kochi']);
    expect(trip.slides, 4);
    expect(trip.canvasPaper.scraps.single.page, 2);
    expect(original.canvasPaper.scraps.single.page, 1);
    expect(
      trip.layers.take(5).map((p) => p.x),
      doc.layers.map((p) => p.x + 1080),
    );
    expect(trip.layers.where((p) => p.kind == 'text').map((p) => p.text), [
      'THE ROUTE',
      'Mumbai',
      'Goa',
      'Kochi',
    ]);
  });
  test('reveal preview and copy omit all original slide stickers', () {
    final original = doc.edit(
      canvasPaper: const Paper(
        material: 'graph',
        scraps: [Scrap('place', page: 2, text: 'Private location')],
      ),
    );
    final first = original.layers.first;
    final second = original.layers[1];
    final preview = revealLayout(original, first, second, blend: .5);
    final copy = revealLayout(original, first, second);
    for (final reveal in [preview, copy]) {
      expect(reveal.layers.map((p) => p.path), [first.path, second.path]);
      expect(reveal.canvasPaper.material, 'graph');
      expect(reveal.canvasPaper.scraps, isEmpty);
      expect(reveal.fold, isNull);
    }
    expect(original.canvasPaper.scraps.single.text, 'Private location');
  });
  test('colors and similar images stay local', () {
    final red = Uint8List.fromList([255, 0, 0, 255]);
    expect(averageColor(red), 0xffff0000);
    expect(similarPhotos({'a': red, 'b': red, 'c': Uint8List(4)}), [
      ('a', 'b'),
    ]);
  });
  test('JPEG capture time, paired groups, missing timestamps', () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final shot = im.Image(width: 8, height: 8);
    shot.exif.exifIfd['DateTimeOriginal'] = '2026:12:25 08:31:00';
    final file = await File(
      '${root.path}/sample.photo',
    ).writeAsBytes(im.encodeJpg(shot));
    expect(await captureTime(file), DateTime(2026, 12, 25, 8, 31));
    expect(
      moments(settings, {
        'c': DateTime(2026, 1, 1, 12),
        'd': DateTime(2026, 1, 1, 9),
      }),
      [
        ['d'],
        ['b', 'c'],
        ['e'],
      ],
    );
  });
  test('styles persist and survive length changes and recovery', () async {
    final root = await Directory.systemTemp.createTemp();
    final db = Drafts(root);
    addTearDown(() async {
      await db.close();
      await root.delete(recursive: true);
    });
    const style = PersonalStyle(
      0xff111111,
      0xffffffff,
      'Manrope',
      24,
      0,
      PhotoStyle(look: 'retro'),
    );
    await db.styles();
    await db.saveStyle('Coast', style.toJson());
    final styled = PersonalStyle.fromJson(
      (await db.styles())['Coast']!,
    ).apply(doc, aspects);
    final next = compose(styled.edit(slides: 4), styled.fold!, aspects);
    expect(next.layers.first.photoStyle.look, 'retro');
    expect(next.layers.first.x, 24);
    await db.save(next);
    await db.save(next.edit(slides: 1));
    expect((await db.list()).single.slides, 4);
    await db.removeStyle('Coast');
    expect(await db.styles(), isEmpty);
  });
}
