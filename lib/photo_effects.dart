import 'paper.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// RGB offsets at black and white, in the same 0–255 units as ColorFilter.
typedef _Tone = (double, double, double);

class PhotoLook {
  final String id, name, category;
  final double _saturation;
  final _Tone _black, _white;
  const PhotoLook._(
    this.id,
    this.name,
    this.category,
    this._saturation,
    this._black,
    this._white,
  );
}

// Keep IDs stable across releases. The display name and order can change.
const List<PhotoLook> photoLooks = [
  PhotoLook._('original', 'Original', 'Natural', 1, (0, 0, 0), (0, 0, 0)),
  PhotoLook._(
    'instant',
    'Instant Print',
    'Film',
    .82,
    (28, 19, 26),
    (1, -7, -28),
  ),
  PhotoLook._(
    'night',
    'Night Flash',
    'Light',
    1.14,
    (-42, -43, -31),
    (56, 54, 58),
  ),
  PhotoLook._(
    'flash',
    'Disposable Flash',
    'Film',
    1.18,
    (-26, -20, -12),
    (44, 42, 34),
  ),
  PhotoLook._(
    'golden',
    'Golden Hour',
    'Light',
    1.08,
    (16, 0, -9),
    (32, 13, -35),
  ),
  PhotoLook._(
    'cinematic',
    'Cinematic',
    'Cinema',
    .85,
    (-24, -3, 6),
    (28, 6, -15),
  ),
  PhotoLook._('retro', 'Retro', 'Film', .93, (29, 23, 2), (14, -12, -36)),
  PhotoLook._('noir', 'Noir', 'Mono', 0, (-44, -44, -44), (40, 40, 40)),
  PhotoLook._('soft', 'Soft Focus', 'Light', .76, (31, 26, 31), (11, 5, 2)),
  PhotoLook._('chrome', 'Chrome', 'Film', 1.37, (-17, -20, -10), (10, 14, 21)),
  PhotoLook._('copper', 'Copper', 'Cinema', .72, (14, -13, -17), (21, 7, -18)),
  PhotoLook._('alpine', 'Alpine', 'Natural', .91, (-7, 5, 13), (1, 14, 24)),
  PhotoLook._('dusk', 'Dusk', 'Cinema', .83, (0, -14, 26), (24, -10, 6)),
  PhotoLook._('forest', 'Forest', 'Natural', 1.04, (-20, 1, -2), (5, 11, -24)),
  PhotoLook._(
    'faded',
    'Faded Film',
    'Film',
    .68,
    (35, 32, 41),
    (-12, -14, -18),
  ),
  PhotoLook._('silver', 'Silver', 'Mono', 0, (18, 18, 18), (-4, -4, -4)),
  PhotoLook._('sepia', 'Sepia', 'Mono', 0, (19, 9, 1), (27, -12, -63)),
  PhotoLook._('pearl', 'Pearl', 'Light', .63, (15, 16, 24), (35, 28, 28)),
];

class PhotoOverlay {
  final String id, name;
  const PhotoOverlay(this.id, this.name);
}

const List<PhotoOverlay> photoOverlays = [
  PhotoOverlay('none', 'None'),
  PhotoOverlay('grain', 'Film Grain'),
  PhotoOverlay('dust', 'Dust'),
  PhotoOverlay('leak', 'Light Leak'),
  PhotoOverlay('flare', 'Lens Flare'),
  PhotoOverlay('vignette', 'Vignette'),
  PhotoOverlay('bloom', 'Bloom'),
];

class PhotoStyle {
  final Paper paper;
  final Map<String, double> extras;
  Map<String, double> get stack => {
    ...extras,
    if (overlay != 'none') overlay: overlayStrength,
  };
  PhotoStyle withOverlay(String id, double? value) {
    final layers = stack;
    if (id == 'none') {
      layers.clear();
    } else if (value == null) {
      layers.remove(id);
    } else if (photoOverlays.any((o) => o.id == id)) {
      layers[id] = value.clamp(0, 1);
    }
    final last = layers.isEmpty ? 'none' : layers.keys.last;
    return copyWith(
      overlay: last,
      overlayStrength: layers.remove(last) ?? .65,
      extras: Map.unmodifiable(layers),
    );
  }

  final String look, overlay;
  final double strength,
      contrast,
      saturation,
      warmth,
      tint,
      shadows,
      highlights,
      overlayStrength;

  const PhotoStyle({
    this.paper = const Paper(),
    this.extras = const {},
    this.look = 'original',
    this.strength = 1,
    this.contrast = 0,
    this.saturation = 0,
    this.warmth = 0,
    this.tint = 0,
    this.shadows = 0,
    this.highlights = 0,
    this.overlay = 'none',
    this.overlayStrength = .65,
  });

  bool get _hasAdjustments =>
      contrast != 0 ||
      saturation != 0 ||
      warmth != 0 ||
      tint != 0 ||
      shadows != 0 ||
      highlights != 0;

  bool get isDefault =>
      paper.plain &&
      extras.isEmpty &&
      !_hasAdjustments &&
      (look == 'original' || strength == 0) &&
      (overlay == 'none' || overlayStrength == 0);

  PhotoStyle copyWith({
    Paper? paper,
    Map<String, double>? extras,
    String? look,
    double? strength,
    double? contrast,
    double? saturation,
    double? warmth,
    double? tint,
    double? shadows,
    double? highlights,
    String? overlay,
    double? overlayStrength,
  }) => PhotoStyle(
    paper: paper ?? this.paper,
    extras: extras ?? this.extras,
    look: look ?? this.look,
    strength: strength ?? this.strength,
    contrast: contrast ?? this.contrast,
    saturation: saturation ?? this.saturation,
    warmth: warmth ?? this.warmth,
    tint: tint ?? this.tint,
    shadows: shadows ?? this.shadows,
    highlights: highlights ?? this.highlights,
    overlay: overlay ?? this.overlay,
    overlayStrength: overlayStrength ?? this.overlayStrength,
  );

  Map<String, dynamic> toJson() => {
    if (!paper.plain) 'paper': paper.toJson(),
    if (extras.isNotEmpty) 'extras': extras,
    'look': look,
    'strength': strength,
    'contrast': contrast,
    'saturation': saturation,
    'warmth': warmth,
    'tint': tint,
    'shadows': shadows,
    'highlights': highlights,
    'overlay': overlay,
    'overlayStrength': overlayStrength,
  };

  factory PhotoStyle.fromJson(Object? data) {
    if (data is! Map) return const PhotoStyle();
    double value(String key, [double? unsignedDefault]) {
      final v = data[key];
      if (v is! num || !v.isFinite) return unsignedDefault ?? 0;
      return v.clamp(unsignedDefault == null ? -1.0 : 0.0, 1.0).toDouble();
    }

    final extras = data['extras'];
    return PhotoStyle(
      paper: Paper.fromJson(data['paper']),
      extras: Map.unmodifiable({
        if (extras is Map)
          for (final entry in extras.entries)
            if (entry.key != data['overlay'] &&
                photoOverlays.skip(1).any((o) => o.id == entry.key) &&
                entry.value is num &&
                (entry.value as num).isFinite)
              entry.key as String: (entry.value as num).clamp(0, 1).toDouble(),
      }),
      look: photoLooks.any((l) => l.id == data['look'])
          ? data['look']
          : 'original',
      strength: value('strength', 1),
      contrast: value('contrast'),
      saturation: value('saturation'),
      warmth: value('warmth'),
      tint: value('tint'),
      shadows: value('shadows'),
      highlights: value('highlights'),
      overlay: photoOverlays.any((o) => o.id == data['overlay'])
          ? data['overlay']
          : 'none',
      overlayStrength: value('overlayStrength', .65),
    );
  }
}

const _luma = [.2126, .7152, .0722];

/// Split tone is interpolated by luminance, so a dark skin tone and a bright
/// sky receive different color shifts. Saturation scales distance from grey.
List<double> _grade(double saturation, _Tone black, _Tone white) {
  final result = <double>[];
  void row(int channel, double low, double high) {
    final slope = 1 - saturation + (high - low) / 255;
    for (int i = 0; i < 3; i++) {
      result.add(_luma[i] * slope + (channel == i ? saturation : 0));
    }
    result.addAll([0, low]);
  }

  row(0, black.$1, white.$1);
  row(1, black.$2, white.$2);
  row(2, black.$3, white.$3);
  return result..addAll([0, 0, 0, 1, 0]);
}

// Fuse legacy exposure, look, and manual adjustments into one 4×5 transform.
List<double> _compose(List<double>? first, List<double> second) {
  if (first == null) return second;
  return List.generate(20, (index) {
    final row = index ~/ 5 * 5, col = index % 5;
    var value = col == 4 ? second[index] : 0.0;
    for (int k = 0; k < 4; k++) {
      value += second[row + k] * first[5 * k + col];
    }
    return value;
  });
}

List<double>? _matrix(PhotoStyle style, PhotoLook look, List<double>? base) {
  final amount = style.strength;
  if (look.id != 'original' && amount > 0) {
    _Tone scale(_Tone t) => (t.$1 * amount, t.$2 * amount, t.$3 * amount);
    base = _compose(
      base,
      _grade(
        1 + (look._saturation - 1) * amount,
        scale(look._black),
        scale(look._white),
      ),
    );
  }
  if (style._hasAdjustments) {
    final contrast = style.contrast * .55;
    final temp = style.warmth * 48, tint = style.tint * 32;
    _Tone shift(double v) => (v + temp + tint, v - tint, v - temp + tint);
    base = _compose(
      base,
      _grade(
        (1 + style.saturation) * (1 + contrast),
        shift(style.shadows * 76 - 127.5 * contrast),
        shift(style.highlights * 76 + 127.5 * contrast),
      ),
    );
  }
  return base;
}

/// Paint in local coordinates, independent of which slide is being exported.
/// The caller supplies the shape clip. srcATop on a private layer retains
/// even partially transparent cutout edges and untouched letterbox areas.
void drawStyledPhoto(
  Canvas canvas,
  Image image,
  Rect dest,
  Rect frame,
  PhotoStyle style, {
  List<double>? baseMatrix,
  bool preview = false,
}) {
  if (dest.isEmpty || frame.isEmpty || !frame.overlaps(dest)) return;
  final src = Rect.fromLTWH(
    0,
    0,
    image.width.toDouble(),
    image.height.toDouble(),
  );
  final look = photoLooks.firstWhere(
    (l) => l.id == style.look,
    orElse: () => photoLooks.first,
  );
  final matrix = _matrix(style, look, baseMatrix);
  final brush = Paint()
    ..filterQuality = preview ? FilterQuality.low : FilterQuality.medium;
  if (matrix != null) brush.colorFilter = ColorFilter.matrix(matrix);
  final flash =
      (look.id == 'flash' || look.id == 'night') && style.strength > 0;
  final soft = look.id == 'soft' && style.strength > 0;
  final stack = style.stack;
  final overlay = stack.values.any((v) => v > 0);
  final layered = flash || soft || overlay;
  if (layered) canvas.saveLayer(frame, Paint());
  canvas.drawImageRect(image, src, dest, brush);
  if (!layered) return;

  void glow(
    Offset center,
    double radius,
    Color color,
    double opacity, [
    double inner = 0,
  ]) {
    final gradient = Gradient.radial(
      center,
      radius,
      [color.withValues(alpha: opacity), color.withValues(alpha: 0)],
      [inner, 1],
    );
    canvas.drawRect(
      frame,
      Paint()
        ..blendMode = BlendMode.srcATop
        ..shader = gradient,
    );
    gradient.dispose();
  }

  void vignette(double amount) {
    final gradient = Gradient.radial(
      frame.center,
      frame.size.bottomRight(Offset.zero).distance / 2,
      [
        const Color(0x00110a1c),
        const Color(0xff110a1c).withValues(alpha: amount * .79),
      ],
      const [.32, 1],
    );
    canvas.drawRect(
      frame,
      Paint()
        ..blendMode = BlendMode.srcATop
        ..shader = gradient,
    );
    gradient.dispose();
  }

  final size = frame.shortestSide;
  if (look.id == 'night' && style.strength > 0) {
    vignette(style.strength);
    glow(
      frame.center - Offset(0, size * .12),
      size * .72,
      const Color(0xffeff6ff),
      .42 * style.strength,
      .12,
    );
  }
  if (flash && look.id != 'night') {
    vignette(.62 * style.strength);
    glow(
      frame.center,
      .65 * size,
      const Color(0xfffff7df),
      .24 * style.strength,
    );
  }

  final bloom = (soft ? style.strength * .46 : 0.0) + (stack['bloom'] ?? 0.0);
  if (bloom > 0) {
    // Bound the kernel to fit the renderer's padded 2x export tiles.
    final sigma = math.min(8.0, size * .012);
    canvas.drawImageRect(
      image,
      src,
      dest,
      brush
        ..blendMode = BlendMode.srcATop
        ..color = Color.fromRGBO(255, 255, 255, .53 * bloom)
        ..imageFilter = ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: TileMode.clamp,
        ),
    );
    canvas.drawRect(
      frame,
      Paint()
        ..blendMode = BlendMode.srcATop
        ..color = Color.fromRGBO(255, 249, 235, .15 * bloom),
    );
  }

  for (final layer in stack.entries) {
    final power = layer.value;
    if (power <= 0) continue;
    switch (layer.key) {
      case 'grain':
        _grain(canvas, frame, power);
      case 'dust':
        _dust(canvas, frame, power);
      case 'leak':
        glow(
          frame.centerLeft,
          size * .64,
          const Color(0xffff3901),
          .87 * power,
        );
        glow(
          Offset(frame.left, frame.top + frame.height * .67),
          size * .31,
          const Color(0xffffda78),
          .95 * power,
          .06,
        );
        glow(frame.topRight, size * .46, const Color(0xffff482a), .52 * power);
      case 'flare':
        final sun =
            frame.topLeft + Offset(.77 * frame.width, .17 * frame.height);
        glow(sun, size * .7, const Color(0xffffb96b), .65 * power);
        glow(sun, size * .24, const Color(0xfffffae8), power, .14);
        for (final (distance, radius, color) in const [
          (.51, .025, 0xffffda98),
          (.84, .058, 0xfffc8b67),
          (1.26, .099, 0xff65ecd9),
          (1.54, .04, 0xffefe9ac),
        ]) {
          glow(
            Offset.lerp(sun, frame.center, distance)!,
            size * radius,
            Color(color),
            .29 * power,
            .79,
          );
        }
      case 'vignette':
        vignette(power);
    }
  }
  canvas.restore();
}

// Build one small, seeded noise texture lazily. Every render reuses it at
// a scale relative to the frame, including thumbnails and panorama slices.
final _noise = _makeNoise();

Image _makeNoise() {
  const side = 192;
  final random = math.Random(8701);
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder);
  final batches = List.generate(6, (_) => <double>[]);
  for (int y = 0; y < side; y++) {
    for (int x = 0; x < side; x++) {
      batches[random.nextInt(batches.length)].addAll([x + .5, y + .5]);
    }
  }
  for (int i = 0; i < batches.length; i++) {
    final shade = i.isEven ? 0 : 255;
    canvas.drawRawPoints(
      PointMode.points,
      Float32List.fromList(batches[i]),
      Paint()
        ..isAntiAlias = false
        ..strokeWidth = 1
        ..color = Color.fromARGB(12 + i ~/ 2 * 22, shade, shade, shade),
    );
  }
  final picture = recorder.endRecording();
  final result = picture.toImageSync(side, side);
  picture.dispose();
  return result;
}

void _grain(Canvas canvas, Rect frame, double amount) {
  final scale = frame.shortestSide / 580;
  final shader = ImageShader(
    _noise,
    TileMode.repeated,
    TileMode.repeated,
    Float64List.fromList([
      scale,
      0,
      0,
      0,
      0,
      scale,
      0,
      0,
      0,
      0,
      1,
      0,
      frame.left,
      frame.top,
      0,
      1,
    ]),
    filterQuality: FilterQuality.low,
  );
  canvas.drawRect(
    frame,
    Paint()
      ..blendMode = BlendMode.srcATop
      ..color = Color.fromRGBO(255, 255, 255, amount)
      ..shader = shader,
  );
  shader.dispose();
}

void _dust(Canvas canvas, Rect frame, double amount) {
  final random = math.Random(1629);
  final paint = Paint()..blendMode = BlendMode.srcATop;
  final unit = frame.shortestSide / 1000;
  final count = (frame.longestSide / frame.shortestSide * 110).round().clamp(
    1,
    1500,
  );
  final fibers = Path();
  for (int i = 0; i < count; i++) {
    final x = frame.left + random.nextDouble() * frame.width;
    final y = frame.top + random.nextDouble() * frame.height;
    final radius = (.7 + random.nextDouble() * 2.4) * unit;
    paint.color = Color.fromRGBO(
      255,
      251,
      226,
      (.3 + random.nextDouble() * .7) * amount,
    );
    canvas.drawCircle(Offset(x, y), radius, paint);
    if (i % 19 == 0) {
      fibers.moveTo(x, y);
      fibers.relativeQuadraticBezierTo(
        radius * 7,
        -radius,
        radius * 8,
        -radius * 9,
      );
    }
  }
  canvas.drawPath(
    fibers,
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 * unit
      ..color = Color.fromRGBO(255, 251, 232, .64 * amount),
  );
}
