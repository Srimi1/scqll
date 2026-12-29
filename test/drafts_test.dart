import 'package:flowframe/fold.dart';
import 'package:flowframe/drafts.dart';
import 'package:flowframe/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:io';

void main() {
  test('freeform copy owns its media and survives deleting source', () async {
    final root = Directory.systemTemp.createTempSync();
    final db = Drafts(root);
    addTearDown(() async {
      await db.close();
      root.deleteSync(recursive: true);
    });
    final doc = compose(
      Project.blank(2, '4:5'),
      FoldSettings(order: ['a', 'b']),
      {'a': 1, 'b': 2},
    );
    final folder = await db.folder(doc.id).create();
    for (final path in doc.fold!.order) {
      await File('${folder.path}/$path').writeAsString(path);
    }
    await db.save(doc);
    final copy = await db.copyPhotos(doc, freeform: true);
    expect(copy.fold, isNull);
    await db.remove(doc.id);
    expect((await db.list()).single.id, copy.id);
    for (final p in copy.layers) {
      expect(
        await File('${db.folder(copy.id).path}/${p.path}').readAsString(),
        p.path,
      );
    }
  });
  test(
    'draft and favorite survive closing and reopening the database',
    () async {
      final root = Directory.systemTemp.createTempSync();
      final first = Drafts(root);
      final page = Project.blank(5, '4:5').edit(
        name: 'Goa',
        layers: [
          const Piece(
            kind: 'text',
            text: 'Beach',
            x: 999,
            y: 120,
            w: 960,
            h: 110,
          ),
        ],
      );
      await first.save(page);
      await first.favorite('travel-1', true);
      await first.close();
      final reopened = Drafts(root);
      expect((await reopened.list()).single.toJson(), page.toJson());
      expect(await reopened.favorites(), contains('travel-1'));
      await reopened.close();
      root.deleteSync(recursive: true);
    },
  );
}
