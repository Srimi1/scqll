import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flowframe/fold_editor.dart';
import 'package:flowframe/drafts.dart';
import 'package:flowframe/scene.dart';
import 'package:flowframe/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _SampleDrafts extends Drafts {
  _SampleDrafts(super.root);
  Project? saved;
  int writes = 0;
  late final _importFinished = Completer<void>();
  Future<void> get importFinished => _importFinished.future;

  @override
  Future<void> finishPickedDraft(Project doc) async {
    await save(doc);
    _importFinished.complete();
  }

  @override
  Future<void> save(Project doc) async {
    saved = doc;
    writes++;
  }
}

void main() {
  testWidgets('sample changes length, undoes and saves through swipe review', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 810);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final root = Directory.systemTemp.createTempSync();
    final db = _SampleDrafts(root);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
    final sample = recorder.endRecording().toImageSync(400, 300);
    addTearDown(() async {
      sample.dispose();
      await db.close();
      root.deleteSync(recursive: true);
    });
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: studioTheme(),
          home: FoldEditor(Project.blank(5, '4:5'), db, sample: sample),
        ),
      );
      // File I/O and image decoding during import run in the real async zone.
      await db.importFinished.timeout(const Duration(seconds: 30));
    });
    await tester.pumpAndSettle();
    expect(find.text('5 slides'), findsOneWidget);
    final countSlider = find.byKey(const ValueKey('fold-slide-count'));
    final slider = tester.widget<Slider>(countSlider);
    final beforeDrag = db.writes;
    slider.onChangeStart!(slider.value);
    slider.onChanged!(slider.value + 1);
    await tester.pump();
    expect(find.text('6 slides'), findsOneWidget);
    slider.onChanged!(slider.value + 3);
    await tester.pump();
    expect(find.text('8 slides'), findsOneWidget);
    expect(db.writes, beforeDrag);
    slider.onChangeEnd!(slider.value + 3);
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(db.writes, beforeDrag + 1);
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('5 slides'), findsOneWidget);
    await tester.tap(find.text('8'));
    await tester.pumpAndSettle();
    expect(find.text('8 slides'), findsOneWidget);
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('5 slides'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Photo 2'));
    await tester.pumpAndSettle();
    Future<void> press(String name) async {
      final target = find.text(name).first;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await press('Paper Studio');
    await press('Kraft');
    await press('Torn');
    await press('Frames');
    await press('Instant');
    await press('Stickers');
    await press('Washi');
    await tester.drag(
      find.byKey(const ValueKey('paper-preview')),
      const Offset(18, 25),
    );
    await tester.pumpAndSettle();
    await press('Apply');
    await press('Paper Studio');
    await press('Matte');
    await tester.tap(find.byTooltip('Cancel studio'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    for (int i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    expect(db.saved!.layers[1].photoStyle.paper.plain, isTrue);
    await tester.tap(find.byTooltip('Redo'));
    await tester.pumpAndSettle();
    await press('Effects');
    await press('Overlays');
    await press('Film Grain');
    await press('Dust');
    await press('Apply to all photos');
    await press('Apply');
    await press('8');
    for (int i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    final id = db.saved!.fold!.order[1];
    final style = db.saved!.layers.firstWhere((p) => p.path == id).photoStyle;
    expect(style.paper.material, 'kraft');
    expect(style.paper.frame, 'instant');
    expect(style.paper.edge, 'torn');
    expect(style.paper.scraps.single.y, greaterThan(.1));
    expect(style.stack.keys, containsAll(['grain', 'dust']));
    expect(db.saved!.layers.first.photoStyle.paper.plain, true);
    expect(db.saved!.layers.first.photoStyle.stack, style.stack);
    await press('5');
    await tester.ensureVisible(find.text('Keep together'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep together'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pick a second photo'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Swipe check'));
    await tester.tap(find.text('Swipe check'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review crop').at(3));
    await tester.pumpAndSettle();
    expect(find.text('Protect focus'), findsWidgets);
    await tester.tap(find.text('Keep full photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    for (int i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    expect(db.saved!.fold!.pairs, isEmpty);
    expect(db.saved!.fold!.focus, hasLength(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
