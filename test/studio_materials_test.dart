import 'dart:convert';
import 'dart:ui';
import 'package:flowframe/fold.dart';
import 'package:flowframe/scene.dart';
import 'package:flowframe/photo_effects.dart';
import 'package:flowframe/paper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
