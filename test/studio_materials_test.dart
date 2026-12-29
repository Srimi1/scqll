import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flowframe/export.dart';
import 'package:flowframe/fold.dart';
import 'package:flowframe/hair_color.dart';
import 'package:flowframe/media.dart';
import 'package:flowframe/scene.dart';
import 'package:flowframe/photo_effects.dart';
import 'package:flowframe/paper.dart';
import 'package:flowframe/paper_studio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        MaterialApp,
        MaterialPageRoute,
        Navigator,
        Scaffold,
        Builder,
        TextButton,
        Text,
        ValueKey;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Hair Color applies to the retained subject with its alpha', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('hair-paper');
    final pool = MediaPool(root);
    addTearDown(() {
      pool.dispose();
      root.deleteSync(recursive: true);
    });
    const source = Piece(
      kind: 'image',
      path: 'photo.png',
      x: 0,
      y: 0,
      w: 48,
      h: 48,
      photoStyle: PhotoStyle(
        paper: Paper(mode: 'collage', subject: 'matte.png'),
      ),
    );
    await tester.runAsync(() async {
      for (final (key, rect) in [
        (source.path, const Rect.fromLTWH(0, 0, 48, 48)),
        ('matte.png', const Rect.fromLTWH(4, 4, 40, 40)),
      ]) {
        final recorder = PictureRecorder();
        Canvas(
          recorder,
        ).drawRect(rect, Paint()..color = const Color(0xff808080));
        final picture = recorder.endRecording();
        await writeImage(picture.toImageSync(48, 48), pool.file(key));
        picture.dispose();
      }
      await pool.ensure(source);
    });
    final finished = Completer<Piece?>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  finished.complete(colorHair(context, pool, source)),
              child: const Text('Edit Hair Color'),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Edit Hair Color'));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    final canvas = find.byKey(const ValueKey('hair-color-canvas'));
    await tester.dragFrom(
      tester.getCenter(canvas) - const Offset(16, 0),
      const Offset(32, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    final colored = await tester.runAsync(
      () => finished.future.timeout(const Duration(seconds: 5)),
    );
    await tester.pumpAndSettle();
    final matte = colored!.photoStyle.paper.subject;
    expect(matte, isNot('matte.png'));
    expect(colored.photoStyle.paper.mode, 'collage');
    expect(pool.file('matte.png').existsSync(), isTrue);
    final pixels = (await tester.runAsync(
      () => pool.images[matte]!.toByteData(),
    ))!;
    final center = (24 * 48 + 24) * 4;
    expect(pixels.getUint8(center), greaterThan(pixels.getUint8(center + 2)));
    expect(pixels.getUint8(3), 0);
  });

  test('motion blur keeps changing above 40 percent', () async {
    const size = Size(96, 48);
    final sourceRecording = PictureRecorder();
    final canvas = Canvas(sourceRecording);
    canvas.drawColor(const Color(0xffffffff), BlendMode.src);
    canvas.drawRect(const Rect.fromLTWH(24, 0, 48, 48), Paint());
    final sourcePicture = sourceRecording.endRecording();
    final source = sourcePicture.toImageSync(96, 48);
    sourcePicture.dispose();
    addTearDown(source.dispose);
    final matteRecording = PictureRecorder();
    Canvas(matteRecording).drawColor(const Color(0x00000000), BlendMode.src);
    final picture = matteRecording.endRecording();
    final matte = picture.toImageSync(96, 48);
    picture.dispose();
    addTearDown(matte.dispose);

    Future<int> edgePixel(double depth) async {
      final recording = PictureRecorder();
      drawPiece(
        Canvas(recording),
        Piece(
          x: 0,
          y: 0,
          w: size.width,
          h: size.height,
          kind: 'image',
          photoStyle: PhotoStyle(
            paper: Paper(mode: 'blur', subject: 'matte.png', depth: depth),
          ),
        ),
        source,
        subject: matte,
      );
      final picture = recording.endRecording();
      final image = picture.toImageSync(96, 48);
      picture.dispose();
      try {
        final pixels = (await image.toByteData())!;
        return pixels.getUint8((24 * 96 + 29) * 4);
      } finally {
        image.dispose();
      }
    }

    expect(await edgePixel(.8), greaterThan(await edgePixel(.4)));
  });

  testWidgets(
    'Original clears the collage without installing a stock texture',
    (tester) async {
      final recording = PictureRecorder();
      Canvas(recording).drawColor(const Color(0xff00ff00), BlendMode.src);
      final picture = recording.endRecording();
      final image = picture.toImageSync(32, 32);
      picture.dispose();
      addTearDown(image.dispose);
      StudioEdit? edit;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  edit = await Navigator.push<StudioEdit>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PaperStudio(
                        photo: const Piece(
                          kind: 'image',
                          path: 'photo',
                          x: 0,
                          y: 0,
                          w: 100,
                          h: 100,
                        ),
                        images: {'photo': image, 'matte.png': image},
                        cutout: () async => 'matte.png',
                        tab: 3,
                      ),
                    ),
                  );
                },
                child: const Text('Open studio'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open studio'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Paper collage'));
      await tester.pumpAndSettle();
      expect(find.text('Outline'), findsOneWidget);
      await tester.tap(find.text('Original'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(edit?.paper.plain, isTrue);
    },
  );
  test(
    'legacy overlays stack independently with paper and photo attachments across reflows',
    () {
      final legacy = PhotoStyle.fromJson({
        'overlay': 'grain',
        'overlayStrength': .4,
      });
      final style = legacy
          .withOverlay('dust', .2)
          .withOverlay('leak', .6)
          .copyWith(
            paper: const Paper(
              material: 'kraft',
              edge: 'torn',
              frame: 'instant',
              scraps: [
                Scrap('washi'),
                Scrap('label', text: 'GOA'),
              ],
            ),
          );
      final reverse = legacy
          .withOverlay('vignette', .9)
          .withOverlay('dust', .5)
          .withOverlay('flare', .1);
      expect(
        PhotoStyle.fromJson(
          jsonDecode(jsonEncode(reverse.toJson())),
        ).stack.keys,
        orderedEquals(reverse.stack.keys),
      );
      expect(style.stack, {'grain': .4, 'dust': .2, 'leak': .6});
      expect(style.withOverlay('dust', null).stack, {'grain': .4, 'leak': .6});
      final order = List.generate(12, (i) => 'photo$i');
      final ratios = {for (final key in order) key: 1.35};
      final rules = FoldSettings(
        order: order,
        locked: true,
      ).pair('photo2', 'photo7');
      final base = compose(Project.blank(8, '4:5'), rules, ratios);
      final edited = base.edit(
        layers: [
          for (final p in base.layers)
            p.path == 'photo2' ? p.set(photoStyle: style) : p,
        ],
      );
      final copy = Project.fromJson(jsonDecode(jsonEncode(edited.toJson())));
      final result = compose(
        copy.edit(slides: 5),
        copy.fold!.shuffle(),
        ratios,
      );
      expect(
        result.layers
            .singleWhere((p) => p.path == 'photo2')
            .photoStyle
            .toJson(),
        style.toJson(),
      );
      expect(
        result.layers
            .where((p) => p.path != 'photo2')
            .every((p) => p.photoStyle.isDefault),
        true,
      );
    },
  );

  test(
    'materials render across slides with matching pixels at 1x and 2x',
    () async {
      final recording = PictureRecorder();
      Canvas(recording).drawColor(const Color(0xff592aad), BlendMode.src);
      final picture = recording.endRecording();
      final image = await picture.toImage(128, 128);
      picture.dispose();
      addTearDown(image.dispose);
      final project = Project.blank(2, '16:9').edit(
        canvasPaper: const Paper(
          material: 'graph',
          scraps: [Scrap('washi', x: 1, y: .4, opacity: .8), Scrap('clip')],
        ),
        layers: [
          const Piece(
            kind: 'image',
            path: 'p',
            x: 660,
            y: 40,
            w: 840,
            h: 500,
            photoStyle: PhotoStyle(
              paper: Paper(
                material: 'crumpled',
                edge: 'torn',
                shadow: .7,
                corner: true,
                frame: 'instant',
                scraps: [Scrap('washi'), Scrap('clear')],
              ),
              extras: {'dust': .6},
              overlay: 'grain',
            ),
          ),
        ],
      );
      for (final width in [1080, 2160]) {
        final combined = await render(
          project,
          {'p': image},
          0,
          width,
          count: 2,
        );
        final expected = (await combined.toByteData())!;
        for (int slide = 0; slide < 2; slide++) {
          final tile = await render(project, {'p': image}, slide, width);
          final data = (await tile.toByteData())!;
          int errors = 0;
          for (int y = 0; y < tile.height; y += 2) {
            for (int x = 0; x < 10; x++) {
              final dx = slide == 0 ? width - 1 - x : x;
              final i = (y * width + dx) * 4;
              final j = (y * width * 2 + slide * width + dx) * 4;
              for (int channel = 0; channel < 3; channel++) {
                if ((data.getUint8(i + channel) -
                            expected.getUint8(j + channel))
                        .abs() >
                    6) {
                  errors++;
                }
              }
            }
          }
          tile.dispose();
          expect(errors, lessThan(100), reason: 'width $width, slide $slide');
        }
        combined.dispose();
      }
    },
  );
  test(
    'every stock, frame and sticker paints safely on a protected print',
    () async {
      final recording = PictureRecorder();
      Canvas(recording).drawColor(const Color(0xff00ff00), BlendMode.src);
      final picture = recording.endRecording();
      final image = await picture.toImage(120, 100);
      picture.dispose();
      addTearDown(image.dispose);
      final order = ['first', 'next'];
      final rules = FoldSettings(
        order: order,
        focus: {'first': const Rect.fromLTWH(.3, .3, .1, .1)},
      );
      final aspects = {for (final id in order) id: 1.2};
      final doc = compose(Project.blank(2, '4:5'), rules, aspects);
      for (int i = 0; i < stickers.length; i++) {
        final stock = Paper(
          material: materials.keys.elementAt(i % materials.length),
          frame: frames.keys.elementAt(i % frames.length),
          edge: edges.keys.elementAt(i % edges.length),
          corner: true,
          roughness: 1,
          shadow: 1,
          scraps: [Scrap(stickers.keys.elementAt(i), text: '2026')],
        );
        final result = compose(
          doc.edit(
            layers: [
              doc.layers.first.set(photoStyle: PhotoStyle(paper: stock)),
              doc.layers.last,
            ],
          ),
          rules,
          aspects,
        );
        expect(result.layers.first.fit, true);
        final tile = await render(result, {'first': image}, 0, 300);
        tile.dispose();
      }
    },
  );

  test(
    'slide decorations cross a swipe seam and follow slide rearrangement',
    () async {
      final doc = Project.blank(3, '1:1').edit(
        bg: 0xff000000,
        canvasPaper: const Paper(
          scraps: [
            Scrap('note', x: 1, y: .5, angle: 0, color: 0xffff0000),
            Scrap('clip', page: 2),
          ],
        ),
      );
      final tile = await render(doc, {}, 1, 300);
      final pixels = await tile.toByteData();
      expect(pixels!.getUint8((150 * 300 + 5) * 4), greaterThan(180));
      tile.dispose();
      final moved = doc.moveSlide(0, 1);
      expect(moved.canvasPaper.scraps.first.page, 1);
      final removed = moved.removeSlide(1);
      expect(removed.canvasPaper.scraps.single.kind, 'clip');
      expect(removed.canvasPaper.scraps.single.page, 1);
    },
  );
}
