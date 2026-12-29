import 'dart:io';
import 'dart:ui' as ui;

import 'package:flowframe/catalog.dart';
import 'package:flowframe/drafts.dart';
import 'package:flowframe/home_motion.dart';
import 'package:flowframe/launch_motion.dart';
import 'package:flowframe/main.dart';
import 'package:flowframe/scene.dart';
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
  Drafts Function(Directory)? makeStore,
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
  final db = makeStore?.call(directory) ?? Drafts(directory);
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

class _FavoriteStore extends Drafts {
  _FavoriteStore(super.root);

  final saved = <String>{};

  @override
  Future<int> retryDeletions() async => 0;

  @override
  Future<List<Project>> list() async => [];

  @override
  Future<Set<String>> favorites() async => {...saved};

  @override
  Future<void> favorite(String id, bool value) async {
    if (value) {
      saved.add(id);
    } else {
      saved.remove(id);
    }
  }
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
        'Escape',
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
    expect(find.byKey(const ValueKey('launch-mark')), findsNothing);
    final action = find.text('New carousel');
    expect(MediaQuery.disableAnimationsOf(tester.element(action)), isTrue);
    // A fully transparent action can still receive taps during a fade.
    expect(find.bySemanticsLabel(RegExp('New carousel')), findsWidgets);
    expect(action.hitTestable(), findsOneWidget);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('Start creating'), findsOneWidget);
  });

  testWidgets('launch mark hands off to the studio and account shortcut', (
    tester,
  ) async {
    await _showHome(tester, const Size(390, 844));
    final mark = find.byKey(const ValueKey('launch-mark'));
    final primaryAction = find.text('Create from photos');
    expect(mark, findsOneWidget);
    expect(primaryAction.hitTestable(), findsNothing);
    await tester.pump(const Duration(milliseconds: 580));
    expect(mark, findsNothing);
    expect(primaryAction.hitTestable(), findsOneWidget);
    expect(find.text('Account').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('launch window exposes the center before the edges', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final boundary = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: boundary,
          child: const LaunchMotion(
            child: ColoredBox(color: Color(0xff3278c2)),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 197));
    final render = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(boundary),
    );
    final colors = await tester.runAsync(() async {
      final image = await render.toImage();
      try {
        final data = (await image.toByteData())!;
        int rgb(int x, int y) {
          final offset = (y * image.width + x) * 4;
          return data.getUint32(offset) >> 8;
        }

        return (center: rgb(195, 422), corner: rgb(8, 8));
      } finally {
        image.dispose();
      }
    });
    expect(colors?.center, 0x3278c2);
    expect(colors?.corner, 0x0b0b0b);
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

  testWidgets('search unrolls, filters templates and rolls closed on 320 px', (
    tester,
  ) async {
    await _showHome(tester, const Size(320, 640));
    await tester.pumpAndSettle();

    final shell = find.byKey(const ValueKey('home-search-shell'));
    final input = find.byKey(const ValueKey('home-search-input'));
    final closedWidth = tester.getSize(shell).width;
    await tester.tap(find.byTooltip('Search templates and drafts'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 95));
    final expanding = tester.getSize(shell).width;
    await tester.pumpAndSettle();
    expect(expanding, greaterThan(closedWidth));
    expect(expanding, lessThan(tester.getSize(shell).width));
    await tester.enterText(input, 'film sunrise');
    await tester.pumpAndSettle();
    final homeScroll = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Film · Sunrise'),
      110,
      scrollable: homeScroll,
    );
    expect(find.text('Film · Sunrise'), findsOneWidget);
    expect(find.text('Travel · Sunrise'), findsNothing);

    await tester.ensureVisible(input);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();
    expect(input, findsNothing);
    expect(tester.getSize(shell).width, closedWidth);
    await tester.scrollUntilVisible(
      find.text('Travel · Sunrise'),
      110,
      scrollable: homeScroll,
    );
    expect(find.text('Travel · Sunrise'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'category highlight moves its front edge before its trailing edge',
    (tester) async {
      var selected = 'Explore';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, update) => HomeCategoryStrip(
                labels: const ['Explore', 'Saved', 'Travel'],
                selected: selected,
                onSelect: (item) => update(() => selected = item),
              ),
            ),
          ),
        ),
      );
      final highlight = find.byKey(const ValueKey('template-tab-highlight'));
      final start = tester.getRect(highlight);
      await tester.tap(find.text('Travel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 115));
      final moving = tester.getRect(highlight);
      await tester.pumpAndSettle();
      final end = tester.getRect(highlight);
      expect(moving.right, lessThan(end.right));
      expect(moving.left, greaterThan(start.left));
      final frontProgress =
          (moving.right - start.right) / (end.right - start.right);
      final backProgress = (moving.left - start.left) / (end.left - start.left);
      expect(frontProgress, greaterThan(backProgress));
    },
  );

  testWidgets('template artwork reveals inside its existing skeleton bounds', (
    tester,
  ) async {
    var loading = true;
    final artwork = GlobalKey();
    final project = poster(preset(2), 2);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 120,
              height: 150,
              child: StatefulBuilder(
                builder: (_, update) => GestureDetector(
                  onTap: () => update(() => loading = false),
                  child: TemplateArtwork(
                    key: artwork,
                    project: project,
                    loading: loading,
                    child: const ColoredBox(color: Colors.orange),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final skeleton = find.byKey(const ValueKey('template-artwork-skeleton'));
    final before = tester.getRect(skeleton);
    await tester.tap(find.byKey(artwork));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    expect(tester.getRect(skeleton), before);
    await tester.pumpAndSettle();
    expect(skeleton, findsNothing);
    expect(tester.getRect(find.byKey(artwork)), before);
  });

  testWidgets('unliking a saved template leaves time for its heart to drain', (
    tester,
  ) async {
    await _showHome(
      tester,
      const Size(320, 900),
      makeStore: _FavoriteStore.new,
    );
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('template-favorite-0'));
    final homeScroll = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(card, 110, scrollable: homeScroll);
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    final savedTab = find.text('Saved');
    await tester.scrollUntilVisible(savedTab, -110, scrollable: homeScroll);
    await tester.ensureVisible(savedTab);
    await tester.pumpAndSettle();
    await tester.tap(savedTab);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(card, 110, scrollable: homeScroll);
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove from favorites'), findsOneWidget);

    await tester.tap(card);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(card, findsOneWidget);
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
