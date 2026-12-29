import 'dart:ui' as ui;

import 'package:flowframe/effects_editor.dart';
import 'package:flowframe/photo_effects.dart';
import 'package:flowframe/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('a photo look round-trips and legacy filter IDs remain intact', () {
    final legacy = Piece.fromJson({
      'kind': 'image',
      'w': 1080,
      'h': 1350,
      'filter': 14,
      'exposure': .2,
    });
    expect(legacy.photoStyle.isDefault, isTrue);

    final piece = legacy.set(
      photoStyle: const PhotoStyle(
        look: 'golden',
        overlay: 'leak',
        warmth: .4,
        overlayStrength: .8,
      ),
    );
    final doc = Project.blank(1, '4:5').edit(layers: [piece]);
    final restored = Project.fromJson(doc.toJson()).layers.single;
    expect(restored.filter, 14);
    expect(restored.exposure, .2);
    expect(restored.photoStyle.toJson(), piece.photoStyle.toJson());

    final disabled = piece.set(
      photoStyle: const PhotoStyle(
        look: 'golden',
        strength: 0,
        overlay: 'leak',
        overlayStrength: 0,
      ),
    );
    expect(
      Piece.fromJson(disabled.toJson()).photoStyle.toJson(),
      disabled.photoStyle.toJson(),
    );
  });

  testWidgets('apply combines a look, a texture, and batch intent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final image = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xff6285af), BlendMode.src);
      final picture = recorder.endRecording();
      final output = await picture.toImage(80, 100);
      picture.dispose();
      return output;
    }))!;
    addTearDown(image.dispose);
    EffectEdit? applied;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return TextButton(
                onPressed: () async {
                  applied = await Navigator.push<EffectEdit>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => EffectsEditor(
                        photo: const Piece(
                          kind: 'image',
                          x: 0,
                          y: 0,
                          w: 1080,
                          h: 1350,
                        ),
                        image: image,
                        multiplePhotos: true,
                      ),
                    ),
                  );
                },
                child: const Text('Edit'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Instant Print'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show before'));
    await tester.pumpAndSettle();
    expect(find.text('Show after'), findsOneWidget);

    await tester.tap(find.text('Overlays'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Film Grain'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply to all photos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(applied!.photo.photoStyle.look, 'instant');
    expect(applied!.photo.photoStyle.overlay, 'grain');
    expect(applied!.allPhotos, isTrue);
  });
}
