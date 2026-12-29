import 'dart:io';
import 'dart:ui' as ui;

import 'package:flowframe/drafts.dart';
import 'package:flowframe/main.dart';
import 'package:flowframe/studio_appearance.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'theme spread opens at the tapped switch rather than the center',
    (tester) async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const Color(0xff101010), BlendMode.src);
      final picture = recorder.endRecording();
      final oldFrame = picture.toImageSync(100, 100);
      picture.dispose();
      addTearDown(oldFrame.dispose);
      final boundary = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: boundary,
              child: SizedBox.square(
                dimension: 100,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: Color(0xfff8f5ee)),
                    ThemeSpread(
                      oldFrame: oldFrame,
                      origin: const Offset(.15, .15),
                      progress: const AlwaysStoppedAnimation(.28),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final render = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(boundary),
      );
      final samples = await tester.runAsync(() async {
        final frame = await render.toImage();
        try {
          final bytes = (await frame.toByteData())!;
          int colorAt(int x, int y) =>
              bytes.getUint32((y * frame.width + x) * 4) >> 8;
          return (origin: colorAt(15, 15), center: colorAt(50, 50));
        } finally {
          frame.dispose();
        }
      });
      expect(samples?.origin, 0xf8f5ee);
      expect(samples?.center, 0x101010);
    },
  );

  testWidgets(
    'reduced motion switches both themes immediately on a 320pt Home',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final directory = Directory.systemTemp.createTempSync(
        'rollfold-appearance-',
      );
      final drafts = Drafts(directory);
      addTearDown(() async {
        await drafts.close();
        directory.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [library.overrideWithValue(drafts)],
          child: const Studio(),
        ),
      );
      final create = find.text('Create from photos');
      StudioAppearance mode() =>
          StudioAppearance.maybeOf(tester.element(create))!;
      Brightness brightness() => Theme.of(tester.element(create)).brightness;

      expect(brightness(), Brightness.dark);
      expect(MediaQuery.disableAnimationsOf(tester.element(create)), isTrue);
      mode().toggle(const Offset(280, 60));
      await tester.pump();
      expect(mode().dark, isFalse);
      expect(brightness(), Brightness.light);
      expect(find.byType(ThemeSpread), findsNothing);
      expect(create.hitTestable(), findsOneWidget);

      mode().toggle(const Offset(280, 60));
      await tester.pump();
      expect(brightness(), Brightness.dark);
      expect(find.byType(ThemeSpread), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
