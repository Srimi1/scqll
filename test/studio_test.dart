import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowframe/catalog.dart';
import 'package:flowframe/main.dart';
import 'package:flowframe/drafts.dart';
import 'package:flowframe/scene.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('all templates round-trip and allow media-free sharing', () {
    final names = <String>{};
    for (int i = 0; i < 100; i++) {
      final p = preset(i);
      names.add(p.name);
      expect(Project.fromJson(p.toJson()).toJson(), p.toJson());
      expect(fromCommunity(shareLayout(p)).layers.length, p.layers.length);
      expect(p.layers.any((p) => p.kind == 'slot'), true);
    }
    expect(names.length, 100);
    expect(
      [for (int i = 0; i < 50; i++) grid(i, 1350)].every(
        (g) => g.every(
          (c) =>
              c.box.left >= 0 &&
              c.box.right <= 1080.01 &&
              c.box.bottom <= 1350.01,
        ),
      ),
      isTrue,
    );
  });
  test(
    'reordering slides moves whole cross-boundary layers with their center',
    () {
      final d = Project.blank(3, '4:5').edit(
        layers: [
          const Piece(
            kind: 'image',
            x: 900,
            y: 80,
            w: 600,
            h: 900,
            path: 'local.jpg',
          ),
        ],
      );
      expect(d.moveSlide(1, 2).layers.single.x, 1980);
      expect(shareLayout(d).toString(), isNot(contains('local.jpg')));
    },
  );
  testWidgets('create, add a sticker, undo and redo on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = Directory.systemTemp.createTempSync();
    final db = Drafts(root);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [library.overrideWithValue(db)],
        child: const Studio(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('New carousel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start creating'));
    await tester.pumpAndSettle();
    expect(find.text('Export'), findsOneWidget);
    await tester.tap(find.text('Stickers'));
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .descendant(of: find.byType(GridView), matching: find.byType(InkWell))
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Stickers'), findsOneWidget);
    await tester.tap(find.byTooltip('Redo'));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await db.close();
    root.deleteSync(recursive: true);
  });
}
