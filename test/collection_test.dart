import 'dart:io';
import 'dart:ui';
import 'package:flowframe/collections.dart';
import 'package:flowframe/drafts.dart';
import 'package:flowframe/fold.dart';
import 'package:flowframe/handoff.dart';
import 'package:flowframe/media.dart';
import 'package:flowframe/paper.dart';
import 'package:flowframe/personal_style.dart';
import 'package:flowframe/photo_effects.dart';
import 'package:flowframe/scene.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final ids = List.generate(12, (i) => 'photo-$i.photo');
  final rules = FoldSettings(
    order: ids,
    locked: true,
    focus: {ids[4]: const Rect.fromLTWH(.1, .1, .6, .6)},
  ).pair(ids[1], ids[2]);
  final aspects = {for (final id in ids) id: 1.0};
  final base = compose(Project.blank(8, '4:5'), rules, aspects);
  final original = base.edit(
    canvasPaper: const Paper(
      material: 'graph',
      scraps: [Scrap('clip', page: 2)],
    ),
    layers: [
      base.layers.first.set(
        photoStyle: const PhotoStyle(
          paper: Paper(
            subject: '123.png',
            mode: 'collage',
            scraps: [Scrap('clip')],
          ),
        ),
      ),
      ...base.layers.skip(1),
    ],
  );
  test('packs reflow without breaking pairs, cutouts or manual decoration', () {
    for (final key in collections.keys) {
      final pack = applyCollection(original, aspects, key, {
        ids[4]: DateTime(2025, 4),
        ids[1]: DateTime(2025, 11),
      });
      final copy = Project.fromJson(pack.toJson());
      final again = applyCollection(copy, aspects, key, {
        ids[4]: DateTime(2025, 4),
        ids[1]: DateTime(2025, 11),
      });
      expect(
        again.layers.first.photoStyle.paper.scraps.length,
        pack.layers.first.photoStyle.paper.scraps.length,
      );
      expect(copy.fold!.cover, ids.first);
      expect(copy.fold!.partner(ids[1]), ids[2]);
      expect(copy.layers.first.photoStyle.paper.subject, '123.png');
      expect(copy.layers.first.photoStyle.paper.scraps.last.kind, 'clip');
      expect(copy.canvasPaper.scraps.single.page, 2);
      expect(copy.layers.firstWhere((p) => p.path == ids[4]).fit, true);
      if (key == 'recap') {
        expect(copy.fold!.order.take(4), [ids.first, ids[4], ids[1], ids[2]]);
        expect(copy.layers[1].photoStyle.paper.scraps.first.text, 'APR 2025');
      }
      if (key == 'booth') {
        expect(copy.fold!.layout, 'strip');
        expect(copy.layers[1].x, copy.layers[2].x);
        expect(copy.layers[1].y, lessThan(copy.layers[2].y));
      }
    }
  });
  test('saved brand kit keeps only reusable styling and applies one badge', () {
    final style = PersonalStyle(
      0xff101010,
      0xffffffff,
      'Anton',
      12,
      0,
      original.layers.first.photoStyle.copyWith(
        paper: original.layers.first.photoStyle.paper.edit({
          'material': 'kraft',
        }),
      ),
      'RF',
    );
    final restored = PersonalStyle.fromJson(style.toJson());
    expect(restored.photo.paper.subject, isEmpty);
    final next = restored.apply(restored.apply(original, aspects), aspects);
    expect(next.layers.first.photoStyle.paper.subject, '123.png');
    expect(next.layers.first.photoStyle.paper.scraps.length, 2);
    expect(next.layers.last.photoStyle.paper.scraps.single.text, 'RF');
    expect(next.layers.last.photoStyle.paper.subject, isEmpty);
  });
  test('manual recap dates survive reopening and reflow', () {
    final manual = DateTime(2024, 8);
    final captured = {
      ids[4]: DateTime(2025, 4, 20),
      ids[5]: DateTime(2025, 5, 15),
    };
    final pack = applyCollection(
      original,
      aspects,
      'recap',
      captured,
      recapDates: {ids[4]: manual},
    );
    final reopened = Project.fromJson(pack.toJson());
    final reflowed = compose(reopened.edit(slides: 4), reopened.fold!, aspects);
    final reapplied = applyCollection(reflowed, aspects, 'recap', captured);
    expect(reapplied.fold!.recapDates, {ids[4]: manual});
    expect(
      reapplied.layers
          .singleWhere((p) => p.path == ids[4])
          .photoStyle
          .paper
          .scraps
          .first
          .text,
      'AUG 2024',
    );
  });
  test(
    'editable handoff reopens offline with separate media, rejects broken copies',
    () async {
      final root = await Directory.systemTemp.createTemp('rfhandoff');
      final db = Drafts(root);
      addTearDown(() async {
        await db.close();
        await root.delete(recursive: true);
      });
      final pool = MediaPool(await db.folder(original.id).create());
      addTearDown(pool.dispose);
      final rec = PictureRecorder();
      Canvas(rec).drawColor(const Color(0xff336699), BlendMode.src);
      final pic = rec.endRecording();
      final bitmap = await pic.toImage(64, 64);
      final bytes = (await bitmap.toByteData(
        format: ImageByteFormat.png,
      ))!.buffer.asUint8List();
      pic.dispose();
      bitmap.dispose();
      for (final key in [...ids, '123.png']) {
        await pool.file(key).writeAsBytes(bytes);
      }
      final dated = original.edit(
        fold: original.fold!.edit(recapDates: {ids.first: DateTime(2025, 12)}),
      );
      await db.save(dated);
      final file = File('${root.path}/draft.rollfold');
      await Handoff.write(dated, pool, file);
      final copy = await Handoff.read(file, db);
      expect(copy.id, isNot(original.id));
      expect(copy.fold!.recapDates, dated.fold!.recapDates);
      await db.remove(original.id);
      final free = await db.copyPhotos(copy, freeform: true);
      await db.remove(copy.id);
      final next = MediaPool(db.folder(free.id));
      addTearDown(next.dispose);
      await next.ensure(free.layers.first);
      expect(next.images.keys, contains('123.png'));
      final tile = await next.tile(free, 0, 320);
      tile.dispose();
      expect((await db.list()).single.canvasPaper.scraps.single.page, 2);
      final truncated = await file.readAsBytes();
      await file.writeAsBytes(truncated.sublist(0, truncated.length - 10));
      await expectLater(Handoff.read(file, db), throwsFormatException);
      expect(await db.list(), hasLength(1));
      expect(root.listSync().whereType<Directory>(), hasLength(1));
    },
  );
  test(
    'handoff explains whether slide or photo stickers exceed limits',
    () async {
      final root = await Directory.systemTemp.createTemp('handoff-limit');
      addTearDown(() => root.delete(recursive: true));
      final pool = MediaPool(root);
      addTearDown(pool.dispose);
      final file = File('${root.path}/Story.rollfold');
      final slides = original.edit(
        canvasPaper: original.canvasPaper.attach(
          List.filled(301, const Scrap('clip')),
        ),
      );
      final first = original.layers.first;
      final photo = original.edit(
        layers: [
          first.set(
            photoStyle: first.photoStyle.copyWith(
              paper: first.photoStyle.paper.attach(
                List.filled(101, const Scrap('clip')),
              ),
            ),
          ),
          ...original.layers.skip(1),
        ],
      );
      for (final (doc, reason) in [
        (slides, 'slide stickers'),
        (photo, 'Photo 1'),
      ]) {
        await expectLater(
          Handoff.write(doc, pool, file),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains(reason),
            ),
          ),
        );
      }
      expect(await file.exists(), isFalse);
    },
  );
}
