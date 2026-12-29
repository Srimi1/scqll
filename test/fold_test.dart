import 'dart:ui';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowframe/fold.dart';
import 'package:flowframe/scene.dart';

void main() {
  test(
    'crop follows right edge focus and falls back to full photo for a wide region',
    () {
      final rules = FoldSettings(
        order: ['a', 'b'],
        focus: {
          'a': const Rect.fromLTRB(.85, .2, 1, .7),
          'b': const Rect.fromLTRB(.1, 0, .9, 1),
        },
      );
      final d = compose(Project.blank(2, '1:1'), rules, {'a': 2, 'b': 2});
      expect(d.layers.first.dx, closeTo(-.5, .001));
      expect(d.layers.last.fit, isTrue);
    },
  );
  test('all available counts stay exact and keep pairs after shuffle', () {
    for (int n = 2; n <= 30; n++) {
      final order = List.generate(n, (i) => 'p$i');
      final rules = FoldSettings(
        order: order,
        locked: true,
        pairs: {for (int i = 1; i < n - 1; i += 3) order[i]},
      ).shuffle();
      for (final count in lengths(rules)) {
        final doc = compose(Project.blank(count, '9:16'), rules, {
          for (final id in order) id: 1,
        });
        expect(doc.layers.map((p) => p.path), rules.order);
        expect(doc.slides, count);
        for (int i = 0; i < n; i++) {
          final p = doc.layers[i];
          if (rules.pairs.contains(p.path)) {
            expect(p.home(count), doc.layers[i + 1].home(count));
          }
          expect(p.box.right, lessThanOrEqualTo(doc.width));
        }
      }
    }
  });
  test(
    'Goa collection keeps cover, pairs and all 12 photos through reopening and shortening',
    () {
      final photos = List.generate(12, (i) => 'photo$i');
      final aspects = {for (final p in photos) p: 1.5};
      final rules = FoldSettings(
        order: photos,
      ).pin('photo10').pair('photo3', 'photo8');
      final long = compose(Project.blank(8, '4:5'), rules, aspects);
      final reopened = Project.fromJson(jsonDecode(jsonEncode(long.toJson())));
      for (final length in [5, 8, 5]) {
        final doc = compose(
          reopened.edit(slides: length),
          reopened.fold!,
          aspects,
        );
        expect(doc.slides, length);
        expect(doc.layers.map((p) => p.path), unorderedEquals(photos));
        expect(doc.layers.first.path, 'photo10');
        expect(doc.layers[1].home(length), 1);
        int page(String p) =>
            doc.layers.singleWhere((e) => e.path == p).home(length);
        expect(page('photo3'), page('photo8'));
        expect(
          doc.layers.map((p) => p.home(length)).toSet(),
          hasLength(length),
        );
      }
    },
  );
}
