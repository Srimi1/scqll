import 'scene.dart';
import 'fonts.dart';

const categories = [
  'Travel',
  'Film',
  'Minimal',
  'Journal',
  'Love',
  'Birthday',
  'Fashion',
  'Monthly',
  'Studio',
  'Scrapbook',
];
const titles = [
  'Wander',
  'After hours',
  'Still life',
  'Dear diary',
  'Us, always',
  'Make a wish',
  'Off duty',
  'Lately',
  'Edition',
  'Keepsakes',
];
const editions = [
  'Sunrise',
  'Archive',
  'Sunday',
  'Field notes',
  'Postcards',
  'Soft light',
  'Weekend',
  'Dusk',
  'In bloom',
  'Daydream',
];

List<(int, int)> get gradients => [
  for (int i = 0; i < 40; i++)
    (palette[i % 12], palette[(i + 2 + i ~/ 12) % 12]),
];
Piece sticker(int i) => Piece(
  kind: 'sticker',
  x: 0,
  y: 0,
  w: 250,
  h: 250,
  color: palette[2 + i ~/ 20],
  shape: [
    'circle',
    'square',
    'frame',
    'ring',
    for (int k = 4; k < 20; k++) 'star$k',
  ][i % 20],
);
Piece frame(int i) => Piece(
  kind: 'sticker',
  x: 0,
  y: 0,
  w: 650,
  h: 840,
  color: palette[i % 10],
  shape: ['frame', 'ring', 'frame'][i ~/ 10],
  radius: i >= 20 ? 150 : 0,
);
List<Piece> grid(int i, double h) {
  final columns = 1 + i % 5, rows = 1 + (i ~/ 5) % 5;
  final gap = i < 25 ? 12.0 : 34.0;
  final result = <Piece>[];
  final stagger = i >= 25;
  for (int r = 0; r < rows; r++) {
    final n = columns + (stagger && r.isEven ? 1 : 0);
    final w = (1080 - gap) / n, cell = (h - gap) / rows;
    for (int c = 0; c < n; c++) {
      result.add(
        Piece(
          kind: 'slot',
          x: gap + c * w,
          y: gap + r * cell,
          w: w - gap,
          h: cell - gap,
          color: palette[(r + c) % 2 == 0 ? 11 : 3],
        ),
      );
    }
  }
  return result;
}

Project preset(int i) {
  final theme = i ~/ 10, variant = i % 10;
  final slides = 2 + variant % 4;
  final doc = Project.blank(slides, '4:5');
  final dark = (theme + variant).isOdd;
  final bg = dark ? 0xff171717 : 0xfff4f4f4;
  final ink = dark ? 0xffffffff : 0xff101010;
  final placeholders = dark
      ? const [0xff515151, 0xff696969]
      : const [0xffd3d3d3, 0xffb5b5b5];
  var slotIndex = 0;
  final pieces = <Piece>[];
  for (int s = 0; s < slides; s++) {
    final x = s * 1080.0;
    final v = (theme + variant + s) % 5;
    void slot(double left, double top, double w, double h, [double angle = 0]) {
      pieces.add(
        Piece(
          kind: 'slot',
          x: x + left,
          y: top,
          w: w,
          h: h,
          color: placeholders[slotIndex++ % placeholders.length],
          angle: angle,
          radius: variant >= 5 ? 96 : 0,
        ),
      );
    }

    switch (v) {
      case 0:
        slot(56, 330, 1180, 930);
      case 1:
        slot(166, 84, 810, 960, -.075);
        slot(740, 780, 428, 500, .11);
      case 2:
        slot(46, 68, 458, 1060);
        slot(550, 262, 480, 970);
      case 3:
        slot(-30, 286, 1140, 720);
        slot(626, 830, 380, 432, -.15);
      case 4:
        slot(92, 388, 892, 860);
        slot(340, 90, 360, 370, .12);
    }
    final upper = v == 0 || v == 3 || v == 4;
    pieces.add(
      Piece(
        kind: 'text',
        x: x + 55,
        y: upper ? 44 : 1100,
        w: 954,
        h: 202,
        text: s == 0 ? titles[theme] : editions[(variant + s) % 10],
        font: fonts[(theme * 3 + variant) % fonts.length],
        color: ink,
      ),
    );
    pieces.add(
      Piece(
        kind: 'text',
        x: x + 60,
        y: upper ? 253 : 1045,
        w: 260,
        h: 43,
        text: 'VOL. 0${s + 1}   /   ${categories[theme].toUpperCase()}',
        font: 'SpaceMono',
        color: ink,
      ),
    );
    if (theme != 2) {
      pieces.add(
        sticker(4 + theme % 8).set(
          x: x + 814,
          y: upper ? 230 : 926,
          w: 156,
          h: 156,
          color: ink,
          angle: variant * .14,
        ),
      );
    }
  }
  return doc.edit(
    name: '${categories[theme]} · ${editions[variant]}',
    layers: pieces,
    bg: bg,
  );
}

Json shareLayout(Project doc) => {
  'name': doc.name,
  'bg': doc.bg,
  'end': doc.end,
  'slides': doc.slides,
  'ratio': doc.ratio,
  'layers': [
    for (final l in doc.layers)
      if (l.kind != 'ink')
        {
          'kind': ['video', 'image'].contains(l.kind) ? 'slot' : l.kind,
          'x': l.x,
          'y': l.y,
          'w': l.w,
          'h': l.h,
          'angle': l.angle,
          'opacity': l.opacity,
          'color': l.kind == 'image' || l.kind == 'video'
              ? palette[11]
              : l.color,
          'shape': l.shape,
          'radius': l.radius,
          'text': l.text,
          'font': l.font,
        },
  ],
};
Project fromCommunity(Json j) {
  final raw = j['layers'] as List;
  if (raw.length > 100) throw const FormatException('Too many template layers');
  final layers = <Piece>[];
  for (final item in raw) {
    final p = Piece.fromJson(item);
    if (!{'text', 'slot', 'sticker'}.contains(p.kind) ||
        p.path.isNotEmpty ||
        p.w <= 0 ||
        p.w > 21600 ||
        p.h <= 0 ||
        p.h > 21600 ||
        p.opacity < 0 ||
        p.opacity > 1 ||
        p.text.length > 120) {
      throw const FormatException('Invalid template');
    }
    layers.add(p);
  }
  return Project.blank(
    j['slides'],
    j['ratio'],
  ).edit(name: j['name'], bg: j['bg'], end: j['end'], layers: layers);
}

/// Preview only. Each theme leads with its own portrait. Coprime strides
/// vary the supporting photos without repeating a cell within a template.
Project poster(Project project, int index) {
  final theme = index ~/ 10;
  final stride = const [5, 7, 11, 1][index % 10 % 4];
  var slot = 0;
  return project.edit(
    layers: [
      for (final piece in project.layers)
        if (piece.kind == 'slot')
          piece.set(kind: 'sample', filter: (theme + slot++ * stride) % 12)
        else
          piece,
    ],
  );
}
