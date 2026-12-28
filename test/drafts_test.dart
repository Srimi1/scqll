import 'package:flowframe/drafts.dart';
import 'package:flowframe/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:io';

void main() {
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
