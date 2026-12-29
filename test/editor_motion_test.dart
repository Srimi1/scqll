import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flowframe/editor_motion.dart';
import 'package:flowframe/media.dart';
import 'package:flowframe/preview.dart';
import 'package:flowframe/scene.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void smallPhone(WidgetTester tester, {double height = 640}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(320, height);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('local photo fan opens, scrolls, and closes on a small phone', (
    tester,
  ) async {
    smallPhone(tester);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
    final picture = recorder.endRecording();
    final photo = picture.toImageSync(32, 32);
    picture.dispose();
    addTearDown(photo.dispose);
    int? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MomentPhotoFan(
            photos: List.filled(10, photo),
            selected: 0,
            onPhoto: (index) => selected = index,
          ),
        ),
      ),
    );
    final last = find.bySemanticsLabel('Select photo 10');
    expect(last, findsNothing);
    await tester.tap(find.byTooltip('Expand photos'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    await tester.tap(last);
    expect(selected, 9);
    await tester.tap(find.byTooltip('Collapse photos'));
    await tester.pumpAndSettle();
    expect(last, findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (export, ratio, fraction, height) in [
    (false, '4:5', .80, 640.0),
    (false, '9:16', .64, 568.0),
    (true, '9:16', 1.0, 568.0),
  ]) {
    testWidgets('preview skeleton reserves space ($ratio export: $export)', (
      tester,
    ) async {
      smallPhone(tester, height: height);
      final root = Directory.systemTemp.createTempSync('flowframe-preview-');
      final pool = MediaPool(root);
      final available = Completer<String>();
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) => available.future);
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        pool.dispose();
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Preview(Project.blank(3, ratio), pool, export: export),
          ),
        );
      });
      final save = find.widgetWithText(FilledButton, 'Save all');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      final footerBefore = tester.getRect(save);
      final pagerFinder = find.byType(PageView);
      expect(pagerFinder, findsNothing);
      await tester.runAsync(() async {
        available.complete(root.path);
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (pagerFinder.evaluate().isEmpty &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(pagerFinder, findsOneWidget);
      final pager = tester.widget<PageView>(pagerFinder);
      expect(pager.controller!.viewportFraction, fraction);
      expect(tester.getRect(save), footerBefore);
      if (!export && ratio == '9:16') {
        final slides = find.descendant(
          of: pagerFinder,
          matching: find.byType(Image),
        );
        expect(tester.getTopLeft(slides.at(1)).dx, lessThan(320));
      }
      await tester.drag(pagerFinder, const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsOneWidget);
      await tester.tap(find.byTooltip('Previous slide'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
