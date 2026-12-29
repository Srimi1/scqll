import 'paper.dart';
import 'paper_art.dart';
import 'fold_settings.dart';
import 'photo_effects.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';

const heights = {
  '4:5': 1350,
  '1:1': 1080,
  '3:4': 1440,
  '9:16': 1920,
  '16:9': 608,
};
const palette = [
  0xff17171c,
  0xfffff8e9,
  0xffff795e,
  0xffb3a4ff,
  0xffd9fb63,
  0xff77d1d4,
  0xffee9ab5,
  0xff486bda,
  0xff8d442c,
  0xfff8bf4c,
  0xff24735e,
  0xffded8cd,
];
typedef Json = Map<String, dynamic>;

class Project {
  final Paper canvasPaper;
  final FoldSettings? fold;
  final String id, name, ratio;
  final int slides, bg, end;
  final List<Piece> layers;
  double get height => heights[ratio]!.toDouble();
  double get width => 1080.0 * slides;
  Project(
    this.id,
    this.name,
    this.slides,
    this.ratio,
    List<Piece> layers, {
    this.canvasPaper = const Paper(),
    this.fold,
    this.bg = 0xfffff8e9,
    this.end = 0,
  }) : layers = List.unmodifiable(layers) {
    if (slides < 1 || slides > 20 || !heights.containsKey(ratio)) {
      throw const FormatException('Unsupported canvas');
    }
  }
  factory Project.blank(int slides, String ratio) => Project(
    DateTime.now().microsecondsSinceEpoch.toString(),
    'Untitled',
    slides,
    ratio,
    [],
  );
  Project edit({
    Paper? canvasPaper,
    FoldSettings? fold,
    String? name,
    int? slides,
    String? ratio,
    List<Piece>? layers,
    int? bg,
    int? end,
  }) => Project(
    id,
    name ?? this.name,
    slides ?? this.slides,
    ratio ?? this.ratio,
    layers ?? this.layers,
    canvasPaper: canvasPaper ?? this.canvasPaper,
    fold: fold ?? this.fold,
    bg: bg ?? this.bg,
    end: end ?? this.end,
  );
  Json toJson() => {
    'version': 1,
    if (!canvasPaper.plain) 'canvasPaper': canvasPaper.toJson(),
    if (fold != null) 'fold': fold!.toJson(),
    'id': id,
    'name': name,
    'slides': slides,
    'ratio': ratio,
    'bg': bg,
    'end': end,
    'layers': layers.map((p) => p.toJson()).toList(),
  };
  factory Project.fromJson(Json j) {
    if (j['version'] != 1) {
      throw const FormatException('Unsupported project version');
    }
    final doc = Project(
      j['id'],
      j['name'],
      j['slides'],
      j['ratio'],
      (j['layers'] as List).map((x) => Piece.fromJson(x)).toList(),
      canvasPaper: Paper.fromJson(j['canvasPaper']),
      fold: j['fold'] == null ? null : FoldSettings.fromJson(j['fold']),
      bg: j['bg'],
      end: j['end'],
    );
    final rules = doc.fold;
    if (rules != null) {
      if (!lengths(rules).contains(doc.slides) ||
          doc.layers.length != rules.order.length) {
        throw const FormatException('Invalid photo count');
      }
      for (int i = 0; i < doc.layers.length; i++) {
        final piece = doc.layers[i];
        if (piece.kind != 'image' ||
            piece.path != rules.order[i] ||
            piece.path.isEmpty ||
            piece.path.contains('/') ||
            piece.path.contains('..')) {
          throw const FormatException('Invalid photo reference');
        }
      }
    }
    return doc;
  }
  Project moveSlide(int from, int to) {
    final order = List.generate(slides, (i) => i);
    order.insert(to, order.removeAt(from));
    return edit(
      canvasPaper: canvasPaper.attach([
        for (final s in canvasPaper.scraps)
          s.edit({'page': order.indexOf(s.slide(slides))}),
      ]),
      layers: [
        for (final p in layers)
          p.set(
            x: p.x + 1080 * (order.indexOf(p.home(slides)) - p.home(slides)),
          ),
      ],
    );
  }

  Project removeSlide(int index) {
    if (slides == 1) return this;
    return edit(
      slides: slides - 1,
      canvasPaper: canvasPaper.attach([
        for (final s in canvasPaper.scraps)
          if (s.slide(slides) != index)
            s.edit({
              'page': s.slide(slides) - (s.slide(slides) > index ? 1 : 0),
            }),
      ]),
      layers: [
        for (final p in layers)
          if (p.home(slides) != index)
            p.set(x: p.x - (p.home(slides) > index ? 1080 : 0)),
      ],
    );
  }
}

class Piece {
  final String kind, path, text, font, shape, group;
  final double x,
      y,
      w,
      h,
      angle,
      opacity,
      radius,
      zoom,
      dx,
      dy,
      volume,
      start,
      stop,
      exposure;
  final int color, filter;
  final PhotoStyle photoStyle;
  final bool locked, fit, loop;
  final List<double> points;
  const Piece({
    required this.kind,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.path = '',
    this.text = '',
    this.font = 'Manrope',
    this.shape = '',
    this.group = '',
    this.angle = 0,
    this.opacity = 1,
    this.radius = 0,
    this.zoom = 1,
    this.dx = 0,
    this.dy = 0,
    this.color = 0xff17171c,
    this.filter = 0,
    this.photoStyle = const PhotoStyle(),
    this.locked = false,
    this.fit = false,
    this.points = const [],
    this.volume = 1,
    this.start = 0,
    this.stop = 0,
    this.loop = true,
    this.exposure = 0,
  });
  Rect get box => Rect.fromLTWH(x, y, w, h);
  int home(int n) => (box.center.dx / 1080).floor().clamp(0, n - 1);
  Rect get bounds {
    final a = angle.abs(), c = math.cos(a).abs(), s = math.sin(a).abs();
    return Rect.fromCenter(
      center: box.center,
      width: w * c + h * s,
      height: w * s + h * c,
    );
  }

  bool contains(Offset pt) {
    final d = pt - box.center;
    return (d.dx * math.cos(angle) + d.dy * math.sin(angle)).abs() <= w / 2 &&
        (d.dy * math.cos(angle) - d.dx * math.sin(angle)).abs() <= h / 2;
  }

  Json toJson() => {
    'kind': kind,
    'x': x,
    'y': y,
    'w': w,
    'h': h,
    'angle': angle,
    'opacity': opacity,
    'radius': radius,
    'path': path,
    'text': text,
    'font': font,
    'shape': shape,
    'group': group,
    'zoom': zoom,
    'dx': dx,
    'dy': dy,
    'color': color,
    'filter': filter,
    if (kind == 'image' || !photoStyle.isDefault)
      'photoStyle': photoStyle.toJson(),
    'locked': locked,
    'fit': fit,
    'points': points,
    'volume': volume,
    'start': start,
    'stop': stop,
    'loop': loop,
    'exposure': exposure,
  };
  factory Piece.fromJson(Json j) {
    double n(String key, [double v = 0]) => (j[key] as num?)?.toDouble() ?? v;
    return Piece(
      kind: j['kind'],
      x: n('x'),
      y: n('y'),
      w: n('w'),
      h: n('h'),
      angle: n('angle'),
      opacity: n('opacity', 1),
      radius: n('radius'),
      path: j['path'] ?? '',
      text: j['text'] ?? '',
      font: j['font'] ?? 'Manrope',
      shape: j['shape'] ?? '',
      group: j['group'] ?? '',
      zoom: n('zoom', 1),
      dx: n('dx'),
      dy: n('dy'),
      color: n('color', 0xff17171c).toInt(),
      filter: j['filter'] ?? 0,
      photoStyle: PhotoStyle.fromJson(j['photoStyle']),
      locked: j['locked'] ?? false,
      fit: j['fit'] ?? false,
      points: List.unmodifiable(
        (j['points'] as List? ?? []).map((v) => (v as num).toDouble()),
      ),
      volume: n('volume', 1),
      start: n('start'),
      stop: n('stop'),
      loop: j['loop'] ?? true,
      exposure: n('exposure'),
    );
  }
  Piece set({
    String? kind,
    String? path,
    String? text,
    String? font,
    String? shape,
    String? group,
    double? x,
    double? y,
    double? w,
    double? h,
    double? angle,
    double? opacity,
    double? radius,
    double? zoom,
    double? dx,
    double? dy,
    double? volume,
    double? start,
    double? stop,
    double? exposure,
    int? color,
    int? filter,
    PhotoStyle? photoStyle,
    bool? locked,
    bool? fit,
    bool? loop,
  }) => Piece(
    kind: kind ?? this.kind,
    path: path ?? this.path,
    text: text ?? this.text,
    font: font ?? this.font,
    shape: shape ?? this.shape,
    group: group ?? this.group,
    x: x ?? this.x,
    y: y ?? this.y,
    w: w ?? this.w,
    h: h ?? this.h,
    angle: angle ?? this.angle,
    opacity: opacity ?? this.opacity,
    radius: radius ?? this.radius,
    zoom: zoom ?? this.zoom,
    dx: dx ?? this.dx,
    dy: dy ?? this.dy,
    color: color ?? this.color,
    filter: filter ?? this.filter,
    photoStyle: photoStyle ?? this.photoStyle,
    locked: locked ?? this.locked,
    fit: fit ?? this.fit,
    points: points,
    volume: volume ?? this.volume,
    start: start ?? this.start,
    stop: stop ?? this.stop,
    loop: loop ?? this.loop,
    exposure: exposure ?? this.exposure,
  );
}

List<double> tone(int i, double exposure) {
  final c = 1 + (i % 5 - 2) * .11,
      s = 1 - (i ~/ 5) * .25,
      b = 128 * (1 - c) + exposure * 100;
  final r = (1 - s) * .213 * c, g = (1 - s) * .715 * c, a = (1 - s) * .072 * c;
  final warmth = i % 5 * 5 - 10;
  return [
    r + s * c,
    g,
    a,
    0,
    b + warmth,
    r,
    g + s * c,
    a,
    0,
    b,
    r,
    g,
    a + s * c,
    0,
    b - warmth,
    0,
    0,
    0,
    1,
    0,
  ];
}

void _drawSample(Canvas canvas, Piece piece, Rect frame, ui.Image? atlas) {
  canvas.clipRect(frame);
  if (atlas == null) {
    canvas.drawRect(frame, Paint()..color = Color(piece.color));
    return;
  }
  final width = atlas.width / 4, height = atlas.height / 3;
  final cell = Rect.fromLTWH(
    piece.filter % 4 * width,
    piece.filter ~/ 4 * height,
    width,
    height,
  ).deflate(2);
  final crop = applyBoxFit(BoxFit.cover, cell.size, frame.size).source;
  canvas.drawImageRect(
    atlas,
    Alignment.center.inscribe(crop, cell),
    frame,
    // Bilinear sampling avoids mip levels that blend neighboring cells.
    Paint()..filterQuality = FilterQuality.low,
  );
}

Rect photoDestination(Piece p, ui.Image image, Rect frame) {
  final scale =
      (p.fit
          ? math.min(frame.width / image.width, frame.height / image.height)
          : math.max(frame.width / image.width, frame.height / image.height)) *
      p.zoom;
  final dest = Rect.fromCenter(
    center: frame.center + Offset(p.dx * frame.width, p.dy * frame.height),
    width: image.width * scale,
    height: image.height * scale,
  );
  return dest;
}

void drawPiece(
  Canvas canvas,
  Piece p,
  ui.Image? image, {
  ui.Image? subject,
  bool preview = false,
}) {
  canvas.save();
  canvas.translate(p.box.center.dx, p.box.center.dy);
  canvas.rotate(p.angle);
  canvas.translate(-p.w / 2, -p.h / 2);
  final rect = Rect.fromLTWH(0, 0, p.w, p.h);
  final paint = Paint()..color = Color(p.color);
  if (p.opacity < 1) {
    canvas.saveLayer(
      rect,
      Paint()..color = Colors.white.withValues(alpha: p.opacity),
    );
  }
  if (p.shape == 'circle') {
    canvas.clipPath(Path()..addOval(rect));
  } else if (p.radius > 0) {
    canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(p.radius)));
  }
  switch (p.kind) {
    case 'image':
    case 'video':
      canvas.clipRect(rect);
      if (image != null) {
        final paper = p.photoStyle.paper;
        late Rect anchor;
        drawPrint(
          canvas,
          rect,
          paper,
          paper.seed == 0 ? paperSeed(p.path) : paper.seed,
          p.fit,
          (frame) {
            final dest = photoDestination(p, image, frame);
            anchor = dest;
            final plate = p.filter == 0
                ? 2
                : p.filter == 2
                ? 0
                : p.filter;
            void draw(ui.Image source, Rect target) => drawStyledPhoto(
              canvas,
              source,
              target,
              frame,
              p.photoStyle,
              baseMatrix: p.filter == 0 && p.exposure == 0
                  ? null
                  : tone(plate, p.exposure),
              preview: preview,
            );
            if (subject == null || paper.mode == 'none') {
              draw(image, dest);
              return;
            }
            if (paper.mode == 'blur') {
              canvas.saveLayer(
                frame,
                Paint()
                  ..imageFilter = ui.ImageFilter.blur(
                    sigmaX: math.min(9, paper.depth * 24),
                    sigmaY: .2,
                    tileMode: TileMode.clamp,
                  ),
              );
              draw(image, dest);
              canvas.restore();
            } else if (paper.mode == 'split') {
              draw(image, dest);
            } else {
              canvas.drawRect(frame, Paint()..color = Color(paper.color));
            }
            final target = paper.mode == 'blur'
                ? dest
                : dest.shift(
                    Offset(
                      frame.width * paper.offsetX,
                      frame.height * paper.offsetY,
                    ),
                  );
            if (paper.mode != 'blur') {
              final src = Rect.fromLTWH(
                0,
                0,
                subject.width.toDouble(),
                subject.height.toDouble(),
              );
              final radius = frame.shortestSide * .035 * paper.depth;
              final pen = Paint()
                ..colorFilter = const ui.ColorFilter.mode(
                  Color(0x6b201510),
                  BlendMode.srcIn,
                );
              canvas.drawImageRect(
                subject,
                src,
                target.shift(Offset(radius, radius * 1.6)),
                pen,
              );
              pen.colorFilter = const ui.ColorFilter.mode(
                Color(0xfffffdf4),
                BlendMode.srcIn,
              );
              if (radius > 0) {
                for (int i = 0; i < 12; i++) {
                  canvas.drawImageRect(
                    subject,
                    src,
                    target.shift(Offset.fromDirection(i * math.pi / 6, radius)),
                    pen,
                  );
                }
              }
            }
            anchor = target;
            draw(subject, target);
          },
        );
        for (final item in paper.scraps) {
          drawScrap(canvas, item.sourceAnchor ? anchor : rect, item);
        }
      }
    case 'sample':
      if (preview) _drawSample(canvas, p, rect, image);
    case 'slot':
      canvas.clipRect(rect);
      canvas.drawRect(rect, paint);
      final r = math.min(p.w, p.h) * .09;
      canvas.drawCircle(
        rect.center,
        r,
        Paint()..color = const Color(0x55ffffff),
      );
      for (final delta in [Offset(r * .48, 0), Offset(0, r * .48)]) {
        canvas.drawLine(
          rect.center - delta,
          rect.center + delta,
          Paint()
            ..color = const Color(0xff333333)
            ..strokeWidth = r * .09,
        );
      }
    case 'ink':
      if (p.points.length >= 4) {
        final line = Path()..moveTo(p.w * p.points[0], p.h * p.points[1]);
        for (var j = 2; j < p.points.length; j += 2) {
          line.lineTo(p.w * p.points[j], p.h * p.points[j + 1]);
        }
        canvas.drawPath(
          line,
          paint
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 10,
        );
      }
    case 'text':
      final layout = TextPainter(
        text: TextSpan(
          text: p.text,
          style: TextStyle(
            color: Color(p.color),
            fontFamily: p.font,
            fontSize: 120,
            height: 1.22,
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      )..layout();
      final scale = math.min(
        p.w / math.max(1, layout.width),
        p.h / layout.height,
      );
      canvas.translate(
        (p.w - layout.width * scale) / 2,
        (p.h - layout.height * scale) / 2,
      );
      canvas.scale(scale);
      layout.paint(canvas, Offset.zero);
      layout.dispose();
    case 'sticker':
      if (p.shape.startsWith('star')) {
        final n = (int.tryParse(p.shape.substring(4)) ?? 5).clamp(3, 24);
        final path = Path();
        for (int i = 0; i < n * 2; i++) {
          final a = math.pi * i / n - math.pi / 2, f = i.isEven ? 0.5 : 0.29;
          final x = p.w * (.5 + math.cos(a) * f),
              y = p.h * (.5 + math.sin(a) * f);
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        canvas.drawPath(path..close(), paint);
      } else if (p.shape == 'ring' || p.shape == 'circle') {
        if (p.shape == 'ring') {
          paint.style = PaintingStyle.stroke;
          paint.strokeWidth = p.w * .07;
        }
        canvas.drawOval(
          p.shape == 'ring' ? rect.deflate(p.w * .04) : rect,
          paint,
        );
      } else if (p.shape == 'frame') {
        canvas.drawRect(
          rect.deflate(p.w * .025),
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = p.w * .05,
        );
      } else {
        canvas.drawPath(Path()..addRect(rect), paint);
      }
  }
  if (p.opacity < 1) canvas.restore();
  canvas.restore();
}

void drawCanvasPaper(
  Canvas c,
  Project doc,
  Rect viewport, {
  required bool foreground,
}) {
  final paper = doc.canvasPaper;
  if (paper.plain) return;
  Rect slide(int index) => Rect.fromLTWH(index * 1080.0, 0, 1080, doc.height);
  if (foreground) {
    // A pinned strip may straddle both sides of a swipe boundary.
    for (final item in paper.scraps) {
      final rect = slide(item.slide(doc.slides));
      if (rect
          .inflate(rect.shortestSide * item.size * 1.1 + 24)
          .overlaps(viewport)) {
        drawScrap(c, rect, item);
      }
    }
    return;
  }
  for (int i = 0; i < doc.slides; i++) {
    final rect = slide(i);
    if (rect.overlaps(viewport)) drawStock(c, rect, paper, i + 19);
  }
}

void paintScene(
  Canvas c,
  Project doc,
  Map<String, ui.Image> images,
  Rect viewport, {
  bool background = true,
  bool slots = true,
  bool preview = false,
  ui.Image? samples,
}) {
  if (background) {
    final bg = Paint()..color = Color(doc.bg);
    if (doc.end != 0) {
      bg.shader = ui.Gradient.linear(
        Offset.zero,
        Offset(doc.width, doc.height),
        [Color(doc.bg), Color(doc.end)],
      );
    }
    c.drawRect(Rect.fromLTWH(0, 0, doc.width, doc.height), bg);
    drawCanvasPaper(c, doc, viewport, foreground: false);
  }
  for (final p in doc.layers) {
    if (p.bounds.inflate(12).overlaps(viewport) &&
        (slots || p.kind != 'slot')) {
      drawPiece(
        c,
        p,
        p.kind == 'sample' ? samples : images[p.path],
        subject: images[p.photoStyle.paper.subject],
        preview: preview,
      );
    }
  }
  drawCanvasPaper(c, doc, viewport, foreground: true);
}

Future<ui.Image> render(
  Project doc,
  Map<String, ui.Image> images,
  int index,
  int width, {
  int count = 1,
  bool background = true,
}) async {
  final scale = width / 1080, h = (doc.height * scale).round();
  final bounds = Rect.fromLTWH(index * 1080.0, 0, count * 1080.0, doc.height);
  const pad = 64;
  final recording = ui.PictureRecorder();
  final c = Canvas(recording)
    ..translate(pad - index * width.toDouble(), pad.toDouble())
    ..scale(scale);
  paintScene(
    c,
    doc,
    images,
    bounds.inflate(pad / scale),
    background: background,
    slots: false,
  );
  final picture = recording.endRecording();
  final full = await picture.toImage(count * width + 2 * pad, h + 2 * pad);
  picture.dispose();
  final cropped = ui.PictureRecorder();
  Canvas(
    cropped,
  ).drawImage(full, Offset(-pad.toDouble(), -pad.toDouble()), Paint());
  final tile = cropped.endRecording();
  final result = await tile.toImage(count * width, h);
  tile.dispose();
  full.dispose();
  return result;
}
