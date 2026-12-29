import 'dart:math' as math;
import 'dart:ui';
import 'paper.dart';

const _black = Color(0xff241c16), _white = Color(0xfffffdf5);
Paint _ink(Color color, [double alpha = 1]) =>
    Paint()..color = color.withValues(alpha: alpha.clamp(0, 1));

void _gradient(Canvas c, Path shape, Offset a, Offset b, List<Color> colors) {
  final shader = Gradient.linear(
    a,
    b,
    colors,
    List.generate(colors.length, (i) => i / (colors.length - 1)),
  );
  c.drawPath(shape, Paint()..shader = shader);
  shader.dispose();
}

/// Texture coordinates are local to the uncut print, independent of export tile.
void drawStock(Canvas c, Rect r, Paper paper, int seed) {
  // The collage backdrop is part of that mode. It does not set the paper's
  // selected stock, so returning to Original also removes the backdrop.
  final m = paper.material == 'none' && paper.mode == 'collage'
      ? 'recycled'
      : paper.material;
  final t = paper.strength;
  if (m == 'none' || t == 0) return;
  final random = math.Random(seed);
  final unit = r.shortestSide * paper.scale;
  final color = switch (m) {
    'kraft' => const Color(0xffbd8547),
    'vintage' => const Color(0xffefc983),
    'news' => const Color(0xffcdccc2),
    'recycled' => const Color(0xffb9ae92),
    _ => _white,
  };
  c.save();
  c.clipRect(r);
  c.drawRect(
    r,
    _ink(
      Color.lerp(color, Color(paper.color), .24)!,
      t * (m == 'matte' ? .14 : .29),
    ),
  );
  if (m == 'graph' || m == 'notebook') {
    final pen = _ink(const Color(0xff306da9), .52 * t)
      ..strokeWidth = unit * .002;
    for (double y = r.top; y < r.bottom; y += unit * .055) {
      c.drawLine(Offset(r.left, y), Offset(r.right, y), pen);
    }
    if (m == 'graph') {
      for (double x = r.left; x < r.right; x += unit * .055) {
        c.drawLine(Offset(x, r.top), Offset(x, r.bottom), pen);
      }
    } else {
      final x = r.left + unit * .12;
      c.drawLine(
        Offset(x, r.top),
        Offset(x, r.bottom),
        pen..color = const Color(0xffbb3534).withValues(alpha: t * .8),
      );
    }
  }
  if (m == 'news') {
    final ink = _ink(_black, t * .57);
    for (double x = r.left; x < r.right; x += unit * .27) {
      for (double y = r.top; y < r.bottom; y += unit * .39) {
        c.drawRect(Rect.fromLTWH(x, y, unit * .23, unit * .022), ink);
        for (int i = 0; i < 17; i++) {
          for (double xx = x; xx < x + unit * .219;) {
            final w = (.012 + random.nextDouble() * .038) * unit;
            c.drawRect(
              Rect.fromLTWH(xx, y + (.038 + i * .019) * unit, w, unit * .006),
              ink,
            );
            xx += w + unit * .006;
          }
        }
      }
    }
  }
  if (m == 'folded' || m == 'crumpled') {
    final cols = m == 'folded' ? 2 : (r.width / unit * 7).ceil(),
        rows = m == 'folded' ? 3 : (r.height / unit * 7).ceil();
    Offset point(int x, int y) => Offset(
      r.left +
          r.width *
              (x +
                  (x == 0 || x == cols || m == 'folded'
                      ? 0
                      : random.nextDouble() * .8 - .4)) /
              cols,
      r.top +
          r.height *
              (y +
                  (y == 0 || y == rows || m == 'folded'
                      ? 0
                      : random.nextDouble() * .8 - .4)) /
              rows,
    );
    final grid = List.generate(
      rows + 1,
      (y) => List.generate(cols + 1, (x) => point(x, y)),
    );
    void crease(Offset a, Offset b) {
      final v = b - a;
      final strength = m == 'folded' ? t : t * (.2 + random.nextDouble() * .38);
      final d =
          Offset(v.dy, -v.dx) /
          v.distance *
          unit *
          (m == 'folded' ? .07 : .014 + random.nextDouble() * .026);
      _gradient(c, Path()..addPolygon([a, b, b + d, a + d], true), a, a + d, [
        _black.withValues(alpha: .41 * strength),
        const Color(0x00241c16),
      ]);
      _gradient(c, Path()..addPolygon([a, b, b - d, a - d], true), a, a - d, [
        _white.withValues(alpha: .52 * strength),
        const Color(0x00fffdf5),
      ]);
    }

    for (int y = 0; y < rows; y++) {
      for (int x = 0; x < cols; x++) {
        final a = grid[y][x], b = grid[y + 1][x + 1];
        if (x > 0) crease(a, grid[y + 1][x]);
        if (y > 0) crease(a, grid[y][x + 1]);
        if (m == 'crumpled') {
          if (random.nextBool()) {
            crease(a, b);
          } else {
            crease(grid[y + 1][x], grid[y][x + 1]);
          }
        }
      }
    }
  }
  if (m == 'vintage') {
    final shader = Gradient.radial(r.center, r.longestSide * .68, [
      const Color(0x0061341b),
      const Color(0xff61341b).withValues(alpha: .74 * t),
    ]);
    c.drawRect(r, Paint()..shader = shader);
    shader.dispose();
  }
  final fiber = m == 'recycled' || m == 'kraft';
  for (final light in [true, false]) {
    final lines = <Offset>[];
    for (int i = 0; i < (fiber ? 820 : 520); i++) {
      final a = Offset(
        r.left + random.nextDouble() * r.width,
        r.top + random.nextDouble() * r.height,
      );
      lines.add(a);
      lines.add(
        a +
            Offset(random.nextDouble() - .5, random.nextDouble() - .5) *
                unit *
                (fiber ? .022 : .009),
      );
    }
    c.drawPoints(
      PointMode.lines,
      lines,
      _ink(light ? _white : _black, t * (fiber ? .34 : .24))
        ..strokeWidth = unit * (fiber ? .0024 : .0017),
    );
  }
  c.restore();
}

Path _edge(Rect r, Paper p, int seed) {
  final random = math.Random(seed);
  final path = Path();
  final inset = (.005 + p.roughness * .025) * r.shortestSide;
  final corners = [
    for (final v in [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft])
      v +
          Offset(
            (p.sides & (v.dx == r.left ? 8 : 2)) != 0 && p.edge != 'none'
                ? (v.dx == r.left ? inset : -inset)
                : 0,
            (p.sides & (v.dy == r.top ? 1 : 4)) != 0 && p.edge != 'none'
                ? (v.dy == r.top ? inset : -inset)
                : 0,
          ),
  ];
  path.moveTo(corners.first.dx, corners.first.dy);
  for (int side = 0; side < 4; side++) {
    final a = corners[side], b = corners[(side + 1) % 4], v = b - a;
    if (p.edge != 'none' && p.sides & (1 << side) != 0) {
      final normal = Offset(-v.dy, v.dx) / v.distance;
      final n = p.edge == 'cut'
          ? 7
          : (v.distance / r.shortestSide * 170).ceil();
      double walk = .5;
      for (int i = 1; i < n; i++) {
        walk = (walk * .8 + random.nextDouble() * .2);
        final depth =
            (.009 + .07 * p.roughness) *
            (p.edge == 'ripped' ? 1.55 : 1) *
            r.shortestSide;
        final pos =
            a +
            v * (i / n) +
            normal *
                depth *
                math.min(
                  1.0,
                  math.min(i, n - i) * v.distance / n / depth * .88,
                ) *
                ((walk - .28) * 1.32 + .35 * random.nextDouble()).clamp(0, 1);
        path.lineTo(pos.dx, pos.dy);
      }
    }
    path.lineTo(b.dx, b.dy);
  }
  return path..close();
}

void _caption(
  Canvas c,
  Rect r,
  String label,
  Color color, {
  String font = 'Anton',
  double spacing = 0,
  double outline = 0,
  Color backing = _white,
}) {
  if (label.isEmpty) return;
  final builder =
      ParagraphBuilder(
          ParagraphStyle(
            fontFamily: font,
            fontSize: r.height * .72,
            maxLines: 1,
            textAlign: TextAlign.center,
          ),
        )
        ..pushStyle(
          TextStyle(
            color: color,
            letterSpacing: spacing * r.height / 100,
            shadows: [
              if (outline > 0)
                for (int i = 0; i < 12; i++)
                  Shadow(
                    color: backing,
                    offset: Offset.fromDirection(
                      math.pi * i / 6,
                      r.height * outline * .043,
                    ),
                  ),
            ],
          ),
        )
        ..addText(label);
  final para = builder.build()
    ..layout(const ParagraphConstraints(width: 100000));
  final w = para.maxIntrinsicWidth + 2;
  para.layout(ParagraphConstraints(width: w));
  c.save();
  c.translate(r.center.dx, r.center.dy);
  final scale = math.min(1.0, r.width / w);
  c.scale(scale);
  c.drawParagraph(para, Offset(-w / 2, -para.height / 2));
  c.restore();
  para.dispose();
}

({Rect outer, Rect base, Rect inner, Rect frame, double border}) printGeometry(
  Rect rect,
  Paper p,
  bool fit,
) {
  final u = rect.shortestSide;
  final r = rect.deflate(p.shadow > 0 ? u * .056 : 0);
  final border = p.edge == 'none' ? 0.0 : (.005 + p.backing * .045) * u;
  final base = r.deflate(border);
  final pad = u * (.026 + p.width * .07);
  final inner = switch (p.frame) {
    'instant' => Rect.fromLTRB(
      base.left + pad,
      base.top + pad,
      base.right - pad,
      base.bottom - pad - u * .125,
    ),
    'film' => base.deflate(u * .085),
    'booth' => Rect.fromLTRB(
      base.left + u * .038,
      base.top + u * .09,
      base.right - u * .038,
      base.bottom - u * .09,
    ),
    'none' => base,
    _ => base.deflate(pad),
  };
  final safe = fit
      ? math.max(p.edge != 'none' ? u * .125 : 0.0, p.corner ? u * .10 : 0.0)
      : 0.0;
  return (
    outer: r,
    base: base,
    inner: inner,
    frame: inner.deflate(safe),
    border: border,
  );
}

void drawPrint(
  Canvas c,
  Rect rect,
  Paper p,
  int seed,
  bool fit,
  void Function(Rect) photo,
) {
  if (p.plain) {
    photo(rect);
    return;
  }
  final u = rect.shortestSide;
  final layout = printGeometry(rect, p, fit);
  final r = layout.outer,
      base = layout.base,
      inner = layout.inner,
      border = layout.border;
  final outer = _edge(r, p, seed);
  if (p.shadow > 0) {
    c.drawPath(
      outer.shift(Offset.fromDirection(p.direction * 2 * math.pi, u * .024)),
      _ink(_black, p.shadow * .82)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.min(8, u * .015)),
    );
  }
  c.save();
  c.clipPath(outer);
  if (p.shaped) {
    c.drawRect(
      r,
      _ink(p.edge == 'burnt' ? const Color(0xff59341f) : Color(p.color)),
    );
  }
  if (p.edge == 'burnt') {
    c.drawPath(
      outer,
      _ink(_black)
        ..style = PaintingStyle.stroke
        ..strokeWidth = border * 1.2,
    );
  }
  c.save();
  if (p.edge != 'none') c.clipPath(_edge(base, p, seed + 31));
  final film = p.frame == 'film' || p.frame == 'booth';
  if (p.frame != 'none') {
    c.drawRect(base, _ink(film ? _black : Color(p.color)));
  }
  if (film) {
    for (final y in [base.top + u * .041, base.bottom - u * .041]) {
      for (
        double x = base.left + u * .045;
        x < base.right - u * .03;
        x += u * .093
      ) {
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(x, y),
              width: u * .051,
              height: u * .034,
            ),
            Radius.circular(u * .006),
          ),
          _ink(Color(p.color)),
        );
      }
    }
    if (p.frame == 'film') {
      c.save();
      c.translate(base.left, base.bottom);
      c.rotate(-math.pi / 2);
      _caption(
        c,
        Rect.fromLTWH(0, 0, base.height, u * .064),
        '400   •   RF     ▸     ${seed % 36 + 1}A',
        const Color(0xffeda44b),
      );
      c.restore();
    }
  }
  if (p.frame == 'stamp') {
    for (final start in [base.topLeft, base.bottomRight]) {
      final dx = start == base.topLeft ? 1 : -1;
      for (double x = u * .025; x < base.width; x += u * .051) {
        c.drawCircle(start + Offset(dx * x, 0), u * .014, _ink(_black, .45));
      }
      for (double y = u * .025; y < base.height; y += u * .051) {
        c.drawCircle(start + Offset(0, dx * y), u * .014, _ink(_black, .45));
      }
    }
  }
  c.save();
  c.clipRect(inner);
  photo(layout.frame);
  c.restore();
  if (p.frame == 'magazine') {
    _caption(
      c,
      Rect.fromLTWH(inner.left, inner.top, inner.width, u * .225),
      'JOURNAL',
      Color(p.color),
      font: 'DMSerifDisplay',
      spacing: -3,
    );
  }
  drawStock(c, base, p, seed);
  c.restore();
  if (p.corner) {
    final a = r.bottomRight - Offset(u * .18, 0),
        b = r.bottomRight - Offset(0, u * .18),
        d = r.bottomRight - Offset(u * .18, u * .18);
    c.drawPath(
      Path()..addPolygon([a, b, r.bottomRight], true),
      _ink(_black, .55),
    );
    _gradient(c, Path()..addPolygon([a, b, d], true), d, r.bottomRight, [
      Color(p.color),
      _white,
      const Color(0xff96836a),
    ]);
  }
  c.restore();
}

void drawScrap(Canvas c, Rect area, Scrap s) {
  final w = area.shortestSide * s.size;
  final h =
      w *
      switch (s.kind) {
        'washi' || 'masking' || 'clear' => .24,
        'note' || 'stamp' || 'letter' || 'number' => 1.0,
        'badge' => .78,
        _ => .43,
      };
  final box = Rect.fromCenter(center: Offset.zero, width: w, height: h);
  final color = Color(s.color), ink = Color(s.ink);
  c.save();
  c.translate(area.left + area.width * s.x, area.top + area.height * s.y);
  c.rotate(s.angle);
  if (s.opacity < 1) {
    c.saveLayer(
      box.inflate(w * .1),
      Paint()..color = _white.withValues(alpha: s.opacity),
    );
  }
  switch (s.kind) {
    case 'clip':
      final path = Path()
        ..moveTo(-.21 * w, -.2 * h)
        ..lineTo(.26 * w, -.2 * h)
        ..arcToPoint(Offset(.26 * w, .26 * h), radius: Radius.circular(h * .23))
        ..lineTo(-.29 * w, .26 * h)
        ..arcToPoint(
          Offset(-.29 * w, -.38 * h),
          radius: Radius.circular(h * .32),
        )
        ..lineTo(.38 * w, -.38 * h);
      final brush = _ink(_black, .6)
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * .049;
      c.drawPath(path.shift(Offset(0, w * .018)), brush);
      c.drawPath(path, brush..color = color);
      c.drawPath(
        path,
        brush
          ..color = _white
          ..strokeWidth = w * .012,
      );
    case 'gems':
      for (int i = -2; i <= 2; i++) {
        final r = w * (.11 - i.abs() * .018),
            o = Offset(i * w * .19, i * i * h * .056);
        c.drawCircle(o, r, _ink(ink));
        for (int j = 0; j < 8; j++) {
          c.drawPath(
            Path()..addPolygon([
              o,
              o + Offset.fromDirection(j * math.pi / 4, r),
              o + Offset.fromDirection((j + 1) * math.pi / 4, r),
            ], true),
            _ink(Color.lerp(color, _white, (j * 3 % 8) / 8)!),
          );
        }
        c.drawCircle(o - Offset(r * .3, r * .3), r * .28, _ink(_white));
      }
    case 'writing' || 'type':
      _caption(
        c,
        box,
        s.text,
        ink,
        font: s.font,
        spacing: s.spacing,
        outline: s.outline,
        backing: color,
      );
    default:
      final path = switch (s.kind) {
        'washi' || 'clear' || 'masking' => _edge(
          box,
          const Paper(edge: 'torn', sides: 10, roughness: 1),
          72,
        ),
        'label' ||
        'letter' ||
        'number' => _edge(box, const Paper(edge: 'torn', roughness: .75), 14),
        'badge' => Path()..addOval(box),
        'place' =>
          Path()
            ..addRRect(RRect.fromRectAndRadius(box, Radius.circular(h / 2))),
        _ => Path()..addRect(box),
      };
      if (s.kind != 'clear') {
        c.drawPath(
          path.shift(Offset(w * .007, w * .02)),
          _ink(_black, .31)
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              math.min(6, w * .016),
            ),
        );
      }
      c.save();
      c.clipPath(path);
      c.drawRect(
        box,
        _ink(
          color,
          s.kind == 'clear'
              ? .27
              : s.kind == 'masking'
              ? .8
              : .96,
        ),
      );
      if (s.kind == 'washi') {
        for (double x = box.left; x < w; x += h * .5) {
          c.drawLine(
            Offset(x, box.top),
            Offset(x - h, box.bottom),
            _ink(ink, .53)..strokeWidth = h * .16,
          );
        }
      } else if (s.kind == 'clear' || s.kind == 'masking') {
        _gradient(c, path, box.topCenter, box.bottomCenter, [
          const Color(0x66ffffff),
          const Color(0x05ffffff),
          const Color(0x33ffffff),
        ]);
        for (int i = 0; i < 9; i++) {
          c.drawLine(
            Offset(box.left, h * (i / 9 - .5)),
            Offset(box.right, h * (i / 9 - .5)),
            _ink(_white, .22)..strokeWidth = w * .003,
          );
        }
      } else if (s.kind == 'note') {
        c.drawRect(
          Rect.fromLTWH(box.left, box.top, w, h * .17),
          _ink(_black, .1),
        );
      } else if (s.kind == 'stamp' || s.kind == 'badge') {
        final pen = _ink(ink)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * .012;
        if (s.kind == 'stamp') {
          c.drawRect(box.deflate(w * .084), pen);
          for (int i = 0; i < 4; i++) {
            c.rotate(math.pi / 2);
            for (int j = 0; j < 12; j++) {
              c.drawCircle(
                Offset(w * (j / 12 - .46), box.top),
                w * .025,
                _ink(ink),
              );
            }
          }
        } else {
          c.drawOval(box.deflate(w * .04), pen);
        }
      } else if (s.kind == 'place') {
        c.drawCircle(Offset(-.335 * w, 0), w * .064, _ink(ink));
        c.drawCircle(Offset(-.335 * w, 0), w * .023, _ink(color));
      }
      drawStock(
        c,
        box,
        Paper(material: s.material, strength: s.strength, scale: s.scale),
        17,
      );
      if (s.text.isNotEmpty) {
        final r = s.kind == 'place'
            ? Rect.fromLTWH(-w * .23, -h * .35, w * .61, h * .7)
            : box.deflate(w * .081);
        _caption(
          c,
          r,
          s.text,
          ink,
          font: s.font,
          spacing: s.spacing,
          outline: s.outline,
          backing: _white,
        );
      }
      c.restore();
  }
  if (s.opacity < 1) c.restore();
  c.restore();
}
