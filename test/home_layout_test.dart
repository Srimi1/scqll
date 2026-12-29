import 'dart:io';
import 'dart:ui' as ui;

import 'package:flowframe/catalog.dart';
import 'package:flowframe/drafts.dart';
import 'package:flowframe/main.dart';
import 'package:flowframe/studio_hero_art.dart';
import 'package:flutter/rendering.dart'
    show RenderRepaintBoundary, RenderSliverGrid;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _grid = find.byKey(const Key('studio-template-grid'));

Future<void> _showHome(
  WidgetTester tester,
  Size size, {
  double textScale = 1,
  bool reduceMotion = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: reduceMotion);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

  final directory = Directory.systemTemp.createTempSync('flowframe-home-');
  final db = Drafts(directory);
  addTearDown(() async {
    await db.close();
    directory.deleteSync(recursive: true);
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [library.overrideWithValue(db)],
      child: const Studio(),
    ),
  );
}

void _expectColumns(WidgetTester tester, int columns) {
  final grid = tester.renderObject<RenderSliverGrid>(_grid);
  final layout = grid.gridDelegate.getLayout(grid.constraints);
  final first = layout.getGeometryForChildIndex(0);
  for (var i = 1; i < columns; i++) {
    final cell = layout.getGeometryForChildIndex(i);
    expect(cell.scrollOffset, first.scrollOffset);
    expect(cell.crossAxisExtent, closeTo(first.crossAxisExtent, 0.01));
    expect(cell.crossAxisOffset, greaterThan(first.crossAxisOffset));
  }
  final nextRow = layout.getGeometryForChildIndex(columns);
  expect(nextRow.scrollOffset, greaterThan(first.scrollOffset));
  expect(nextRow.crossAxisOffset, first.crossAxisOffset);
}

void main() {
  testWidgets('the glass hero preserves photo color', (tester) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xffda5428), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final photograph = picture.toImageSync(240, 100);
    picture.dispose();
    addTearDown(photograph.dispose);
    final scroll = ValueNotifier(0.0);
    addTearDown(scroll.dispose);
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      Center(
        child: SizedBox(
          width: 320,
          height: 160,
          child: RepaintBoundary(
            key: boundaryKey,
            child: StudioHeroArt(
              scrollProgress: scroll,
              motion: false,
              photograph: photograph,
            ),
          ),
        ),
      ),
    );
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(boundaryKey),
    );
    final pixel = await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final data = (await image.toByteData())!;
        final center =
            (image.width * (image.height ~/ 2) + image.width ~/ 2) * 4;
        return (data.getUint8(center), data.getUint8(center + 2));
      } finally {
        image.dispose();
      }
    });
    expect(pixel!.$1 - pixel.$2, greaterThan(60));
  });

  for (final (width, columns) in [
    (320.0, 2),
    (599.0, 2),
    (600.0, 3),
    (1023.0, 3),
    (1024.0, 4),
    (1440.0, 4),
  ]) {
    testWidgets('home shows $columns template columns at width $width', (
      tester,
    ) async {
      await _showHome(tester, Size(width, 900));
      await tester.pumpAndSettle();
      for (final label in [
        'Rollfold',
        'Create from photos',
        'New carousel',
        'Panorama',
        'Grid',
        'Templates',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.textContaining('Offline by default'), findsOneWidget);
      _expectColumns(tester, columns);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('large text fits a 320 px phone through the first template row', (
    tester,
  ) async {
    await _showHome(tester, const Size(320, 640), textScale: 1.6);
    await tester.pumpAndSettle();
    for (final label in ['New carousel', 'Panorama', 'Grid', 'Templates']) {
      final item = find.text(label);
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      final bounds = tester.getRect(item);
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(320));
    }
    _expectColumns(tester, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion exposes the primary action on the first frame', (
    tester,
  ) async {
    await _showHome(tester, const Size(390, 844), reduceMotion: true);
    final action = find.text('New carousel');
    expect(MediaQuery.disableAnimationsOf(tester.element(action)), isTrue);
    // A fully transparent action can still receive taps during a fade.
    expect(find.bySemanticsLabel(RegExp('New carousel')), findsWidgets);
    expect(action.hitTestable(), findsOneWidget);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('Start creating'), findsOneWidget);
  });

  testWidgets('launch tolerates a zero-sized viewport before window metrics', (
    tester,
  ) async {
    await _showHome(tester, Size.zero);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.text('New carousel').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'category selection narrows the catalog and Explore restores it',
    (tester) async {
      await _showHome(tester, const Size(800, 1080));
      await tester.pumpAndSettle();
      Finder card(int index) =>
          find.descendant(of: _grid, matching: find.text(preset(index).name));
      expect(card(0), findsOneWidget);
      expect(card(10), findsOneWidget);
      await tester.tap(find.text('Travel'));
      await tester.pumpAndSettle();
      expect(card(0), findsOneWidget);
      expect(card(1), findsOneWidget);
      expect(card(10), findsNothing);
      await tester.tap(find.text('Explore'));
      await tester.pumpAndSettle();
      expect(card(10), findsOneWidget);
    },
  );
}
