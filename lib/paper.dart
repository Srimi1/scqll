import 'fonts.dart';

const materials = {
  'none': 'Original',
  'matte': 'Matte',
  'kraft': 'Kraft',
  'crumpled': 'Crumpled',
  'folded': 'Folded',
  'news': 'Newsprint',
  'notebook': 'Notebook',
  'graph': 'Graph',
  'vintage': 'Vintage',
  'recycled': 'Recycled',
};
const edges = {
  'none': 'Straight',
  'torn': 'Torn',
  'ripped': 'Ripped',
  'burnt': 'Burnt',
  'cut': 'Cutout',
};
const frames = {
  'none': 'None',
  'instant': 'Instant',
  'film': 'Film',
  'booth': 'Photo booth',
  'stamp': 'Postage',
  'magazine': 'Magazine',
  'mat': 'Gallery',
};
const stickers = {
  'washi': 'Washi',
  'clear': 'Clear tape',
  'masking': 'Masking',
  'clip': 'Clip',
  'note': 'Sticky note',
  'stamp': 'Stamp',
  'label': 'Torn label',
  'writing': 'Handwriting',
  'type': 'Text',
  'letter': 'Alphabet',
  'number': 'Numbers',
  'place': 'Location',
  'gems': 'Gems',
  'badge': 'Badge',
};
const paperColors = [
  0xfffff8e9,
  0xffe0b580,
  0xfff4df8d,
  0xfff29b85,
  0xffe94b36,
  0xffb9ddc9,
  0xffa6cbec,
  0xff6457bb,
  0xff202126,
  0xffffffff,
];

double _number(Object? v, double fallback, [double min = 0, double max = 1]) =>
    v is num && v.isFinite ? v.clamp(min, max).toDouble() : fallback;
int _color(Object? v, int fallback) =>
    v is int && v >= 0 && v <= 0xffffffff ? v : fallback;

class Scrap {
  final String kind, text, font, material, origin;
  final bool sourceAnchor;
  final double x, y, size, angle, opacity, spacing, outline, strength, scale;
  final int color, ink, page;
  const Scrap(
    this.kind, {
    this.strength = .55,
    this.scale = 1,
    this.sourceAnchor = false,
    this.origin = '',
    this.text = '',
    this.font = 'Caveat',
    this.material = 'none',
    this.x = .5,
    this.y = .5,
    this.size = .47,
    this.angle = -.09,
    this.opacity = 1,
    this.spacing = 0,
    this.outline = 0,
    this.color = 0xfff4df8d,
    this.ink = 0xff202126,
    this.page = 0,
  });
  Map<String, dynamic> toJson() => {
    'strength': strength,
    'scale': scale,
    if (sourceAnchor) 'sourceAnchor': true,
    'origin': origin,
    'kind': kind,
    'text': text,
    'font': font,
    'material': material,
    'x': x,
    'y': y,
    'size': size,
    'angle': angle,
    'opacity': opacity,
    'color': color,
    'ink': ink,
    'spacing': spacing,
    'outline': outline,
    'page': page,
  };
  factory Scrap.fromJson(Map j) => Scrap(
    stickers.containsKey(j['kind']) ? j['kind'] : 'label',
    strength: _number(j['strength'], .55),
    scale: _number(j['scale'], 1, .5, 2),
    sourceAnchor: j['sourceAnchor'] == true,
    origin: ['kit', 'pack'].contains(j['origin']) ? j['origin'] : '',
    text: j['text'] is String
        ? (j['text'] as String).split('\n').first.substringSafe(80)
        : '',
    font: fonts.contains(j['font']) ? j['font'] : 'Caveat',
    material: materials.containsKey(j['material']) ? j['material'] : 'none',
    x: _number(j['x'], .5),
    y: _number(j['y'], .5),
    size: _number(j['size'], .47, .08, 1.5),
    angle: _number(j['angle'], 0, -3.15, 3.15),
    opacity: _number(j['opacity'], 1),
    spacing: _number(j['spacing'], 0, -5, 24),
    outline: _number(j['outline'], 0),
    color: _color(j['color'], 0xfff4df8d),
    ink: _color(j['ink'], 0xff202126),
    page: _number(j['page'], 0, 0, 19).toInt(),
  );
  int slide(int slides) => page.clamp(0, slides - 1);
  Scrap edit(Map<String, dynamic> patch) =>
      Scrap.fromJson({...toJson(), ...patch});
}

extension on String {
  String substringSafe(int max) =>
      length <= max ? this : String.fromCharCodes(runes.take(max));
}

class Paper {
  final String material, edge, frame, subject, mode;
  final double strength,
      roughness,
      shadow,
      direction,
      width,
      backing,
      scale,
      depth,
      offsetX,
      offsetY;
  final int color, sides, seed;
  final bool corner;
  final List<Scrap> scraps;
  const Paper({
    this.material = 'none',
    this.edge = 'none',
    this.frame = 'none',
    this.subject = '',
    this.mode = 'none',
    this.strength = .55,
    this.roughness = .55,
    this.shadow = 0,
    this.direction = .25,
    this.width = .5,
    this.backing = .5,
    this.scale = 1,
    this.depth = .5,
    this.offsetX = 0,
    this.offsetY = 0,
    this.color = 0xfffff8e9,
    this.sides = 15,
    this.seed = 0,
    this.corner = false,
    this.scraps = const [],
  });
  bool get shaped => edge != 'none' || frame != 'none' || corner || shadow > 0;
  bool get plain =>
      !shaped && material == 'none' && scraps.isEmpty && mode == 'none';
  Map<String, dynamic> toJson() => {
    'material': material,
    'edge': edge,
    'frame': frame,
    'strength': strength,
    'roughness': roughness,
    'shadow': shadow,
    'direction': direction,
    'width': width,
    'backing': backing,
    'scale': scale,
    'color': color,
    'sides': sides,
    'seed': seed,
    'corner': corner,
    'scraps': scraps.map((s) => s.toJson()).toList(),
    'subject': subject,
    'mode': mode,
    'depth': depth,
    'offsetX': offsetX,
    'offsetY': offsetY,
  };
  factory Paper.fromJson(Object? data) {
    if (data is! Map) return const Paper();
    final key = data['subject'];
    final valid =
        key is String && RegExp(r'^[a-zA-Z0-9_-]+\.png$').hasMatch(key);
    return Paper(
      material: materials.containsKey(data['material'])
          ? data['material']
          : 'none',
      edge: edges.containsKey(data['edge']) ? data['edge'] : 'none',
      frame: frames.containsKey(data['frame']) ? data['frame'] : 'none',
      subject: valid ? key : '',
      mode: valid && ['split', 'blur', 'collage'].contains(data['mode'])
          ? data['mode']
          : 'none',
      depth: _number(data['depth'], .5),
      offsetX: _number(data['offsetX'], 0, -.5, .5),
      offsetY: _number(data['offsetY'], 0, -.5, .5),
      strength: _number(data['strength'], .55),
      roughness: _number(data['roughness'], .55),
      shadow: _number(data['shadow'], 0),
      direction: _number(data['direction'], .25),
      width: _number(data['width'], .5),
      backing: _number(data['backing'], .5),
      scale: _number(data['scale'], 1, .5, 2),
      color: _color(data['color'], 0xfffff8e9),
      sides: _number(data['sides'], 15, 0, 15).toInt(),
      seed: _number(data['seed'], 0, 0, 0x7fffffff).toInt(),
      corner: data['corner'] == true,
      scraps: data['scraps'] is List
          ? List.unmodifiable(
              (data['scraps'] as List).whereType<Map>().map(Scrap.fromJson),
            )
          : const [],
    );
  }
  Paper edit(Map<String, dynamic> patch) =>
      Paper.fromJson({...toJson(), ...patch});
  Paper attach(List<Scrap> items) =>
      edit({'scraps': items.map((s) => s.toJson()).toList()});
  Paper get reusable =>
      edit({'seed': 0, 'subject': '', 'mode': 'none', 'scraps': []});
  Paper onPhoto(Paper target) => edit({
    'seed': target.seed,
    'scraps': target.scraps.map((s) => s.toJson()).toList(),
    'subject': target.subject,
    'mode': target.mode,
    'depth': target.depth,
    'offsetX': target.offsetX,
    'offsetY': target.offsetY,
  });
}

int paperSeed(String id) =>
    id.codeUnits.fold(17, (hash, unit) => (hash * 31 + unit) & 0x7fffffff);
