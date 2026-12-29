import 'package:flowframe/ai_layout.dart';
import 'package:flowframe/scene.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Piece photo(String path) =>
      Piece(kind: 'image', x: 0, y: 0, w: 100, h: 100, path: path);

  test('a design orders every selected photo and produces editable layers', () {
    final base = Project.blank(1, '4:5');
    final photos = [
      photo('first.photo'),
      photo('second.photo'),
      photo('third.photo'),
    ];
    const response = '''
      {"version":1,"title":"Weekend","style":"editorial","pages":[
        {"layout":"inset","images":["p2"],"caption":"First light"},
        {"layout":"split","images":["p3","p1"],"caption":""}
      ]}
    ''';
    final draft = AiLayout.parse(response).apply(base, photos);
    expect(draft.project.ratio, '4:5');
    expect(draft.project.slides, 2);
    expect(
      draft.project.layers
          .where((layer) => layer.kind == 'image')
          .map((layer) => layer.path),
      ['second.photo', 'third.photo', 'first.photo'],
    );
    expect(
      draft.project.layers.singleWhere((layer) => layer.kind == 'text').text,
      'First light',
    );

    expect(
      () => AiLayout.parse(
        response.replaceFirst('"p3","p1"', '"p3","p2"'),
      ).apply(base, photos),
      throwsFormatException,
    );
  });

  test('local layouts cover the smallest and largest selections', () {
    for (final count in [1, 7, 20]) {
      final photos = List.generate(count, (index) => photo('$index.photo'));
      final candidate = AiLayout.local(
        count,
      ).apply(Project.blank(1, '4:5'), photos);
      expect(
        candidate.project.layers.map((layer) => layer.path),
        photos.map((layer) => layer.path),
      );
      expect(candidate.project.slides, 1 + count ~/ 2);
    }
  });

  test('a full-photo focus point cannot shift the photo outside the frame', () {
    final candidate =
        AiLayout.parse('''
      {"version":1,"title":"Portrait","style":"clean","pages":[
        {"layout":"full","images":["p1"],"caption":"","focus":[[0.8,0.2]]}
      ]}
    ''').apply(
          Project.blank(1, '4:5'),
          [photo('portrait.photo')],
          aspects: {'portrait.photo': 4 / 5},
        );
    final layer = candidate.project.layers.single;
    expect(layer.dx, 0);
    expect(layer.dy, 0);
  });
}
