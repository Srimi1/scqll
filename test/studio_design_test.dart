import 'dart:ui' as ui;

import 'package:flowframe/home_motion.dart';
import 'package:flowframe/launch_motion.dart';
import 'package:flowframe/studio_hero_art.dart';
import 'package:flowframe/studio_layout.dart';
import 'package:flowframe/studio_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance() + .05;
  final y = b.computeLuminance() + .05;
  return x > y ? x / y : y / x;
}

void main() {
  for (final dark in [true, false]) {
    test('text and actions meet contrast targets in dark=$dark', () {
      final theme = studioTheme(dark: dark);
      final scheme = theme.colorScheme;
      for (final bg in [
        theme.scaffoldBackgroundColor,
        scheme.surface,
        scheme.surfaceContainerHigh,
      ]) {
        for (final fg in [
          scheme.onSurface,
          scheme.onSurfaceVariant,
          scheme.primary,
        ]) {
          expect(contrast(fg, bg), greaterThanOrEqualTo(4.5));
        }
      }
      final button = theme.filledButtonTheme.style!;
      expect(
        contrast(
          button.backgroundColor!.resolve({})!,
          button.foregroundColor!.resolve({})!,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        button.side!.resolve({WidgetState.focused})!.width,
        greaterThanOrEqualTo(2),
      );
    });
  }

  testWidgets(
    'launch hands off to title, supporting line and action in 580 ms',
    (tester) async {
      final scroll = ValueNotifier(0.0);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LaunchMotion(
              child: StudioHero(
                grid: const StudioGrid(390),
                scrollProgress: scroll,
                onCreate: () {},
              ),
            ),
          ),
        ),
      );
      double opacity(String text) => tester
          .widget<FadeTransition>(
            find
                .ancestor(
                  of: find.text(text),
                  matching: find.byType(FadeTransition),
                )
                .first,
          )
          .opacity
          .value;
      await tester.pump(const Duration(milliseconds: 275));
      expect(find.byKey(const ValueKey('launch-mark')), findsNothing);
      expect(opacity('Escape'), greaterThan(0));
      expect(opacity('One story. Any length.'), 0);
      await tester.pump(const Duration(milliseconds: 48));
      expect(opacity('One story. Any length.'), greaterThan(0));
      expect(opacity('Create from photos'), 0);
      await tester.pump(const Duration(milliseconds: 257));
      expect(opacity('Create from photos'), 1);
      expect(find.text('Create from photos').hitTestable(), findsOneWidget);
    },
  );

  for (final (platform, reduced) in [
    (TargetPlatform.macOS, false),
    (TargetPlatform.macOS, true),
    (TargetPlatform.android, false),
  ]) {
    testWidgets(
      'glass deck responds only on motion-enabled desktop ($platform, $reduced)',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final scroll = ValueNotifier(0.0);
        addTearDown(scroll.dispose);
        final key = GlobalKey();
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: 360,
                  height: 180,
                  child: StudioHeroArt(scrollProgress: scroll, motion: true),
                ),
              ),
            ),
          ),
        );
        Future<List<int>> pixels() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(key),
          );
          return (await tester.runAsync(() async {
            final image = await boundary.toImage();
            try {
              return (await image.toByteData())!.buffer.asUint8List();
            } finally {
              image.dispose();
            }
          }))!;
        }

        final start = await pixels();
        final interactive = platform == TargetPlatform.macOS && !reduced;
        final mouse = await tester.createGesture(
          kind: ui.PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(
          tester.getCenter(find.byKey(key)) + const Offset(90, 20),
        );
        await tester.pumpAndSettle();
        expect(listEquals(start, await pixels()), !interactive);
        await mouse.moveTo(Offset.zero);
        await tester.pumpAndSettle();
        expect(listEquals(start, await pixels()), isTrue);
        await mouse.removePointer();
        scroll.value = 1;
        await tester.pump();
        expect(listEquals(start, await pixels()), !interactive);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'workspace switches between stacked and 7/5 split without losing controls',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const stage = ValueKey('stage');
      const tools = ValueKey('tools');
      for (final width in [320.0, 768.0, 1024.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 640);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StudioWorkspace(
                stage: const SizedBox.expand(key: stage),
                controls: Column(
                  key: tools,
                  children: [
                    const SizedBox(height: 720),
                    TextButton(onPressed: () {}, child: const Text('Apply')),
                  ],
                ),
              ),
            ),
          ),
        );
        final grid = StudioGrid(width);
        final canvas = tester.getRect(find.byKey(stage));
        final panel = tester.getRect(find.byKey(tools));
        if (grid.wide) {
          expect(canvas.width, closeTo(grid.span(7), .01));
          expect(panel.left - canvas.right, closeTo(grid.gutter, .01));
        } else {
          expect(canvas.bottom, lessThanOrEqualTo(panel.top));
        }
        await tester.ensureVisible(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(find.text('Apply').hitTestable(), findsOneWidget);
        expect(tester.getRect(find.byKey(stage)), canvas);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );

  testWidgets('slide count and ratio preview fits a small phone', (
    tester,
  ) async {
    for (final aspect in [9 / 16, 16 / 9, 4 / 5]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 288,
              child: SlideStrip(count: 20, aspect: aspect),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final slides = find.descendant(
        of: find.byType(SlideStrip),
        matching: find.byType(Container),
      );
      expect(slides, findsNWidgets(20));
      expect(tester.getSize(slides.first).aspectRatio, closeTo(aspect, .001));
      expect(tester.takeException(), isNull);
    }
  });
}
