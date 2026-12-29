import 'photo_effects.dart';
import 'dart:ui';
import 'dart:math' as math;
import 'fold_settings.dart';
import 'scene.dart';
export 'fold_settings.dart';

Iterable<List<Rect>> _layouts(
  int count,
  double height,
  double gap,
  String layout,
) sync* {
  final area = Rect.fromLTWH(0, 0, 1080, height).deflate(gap);
  List<Rect> split(Rect r, bool vertical, double fraction) {
    final w = (r.width - gap) * fraction, h = (r.height - gap) * fraction;
    return vertical
        ? [
            Rect.fromLTWH(r.left, r.top, w, r.height),
            Rect.fromLTRB(r.left + w + gap, r.top, r.right, r.bottom),
          ]
        : [
            Rect.fromLTWH(r.left, r.top, r.width, h),
            Rect.fromLTRB(r.left, r.top + h + gap, r.right, r.bottom),
          ];
  }

  if (count == 1) {
    yield [area];
    return;
  }
  if (layout == 'strip') {
    final h = (area.height - gap * (count - 1)) / count;
    yield [
      for (int i = 0; i < count; i++)
        Rect.fromLTWH(area.left, area.top + (h + gap) * i, area.width, h),
    ];
    return;
  }
  if (layout == 'editorial') {
    final halves = split(area, false, .62);
    yield [
      halves.first,
      if (count == 2) halves.last else ...split(halves.last, true, .5),
    ];
    return;
  }
  for (final vertical in [true, false]) {
    for (final fraction in [.5, .4, .6]) {
      final halves = split(area, vertical, fraction);
      if (count == 2) {
        yield halves;
        continue;
      }
      yield [halves.first, ...split(halves.last, !vertical, .5)];
      yield [...split(halves.first, !vertical, .5), halves.last];
    }
    if (count == 3) {
      final parts = split(area, vertical, 1 / 3);
      yield [parts.first, ...split(parts.last, vertical, .5)];
    }
  }
}

typedef _Choice = ({double cost, List<Rect> frames});

/// Dynamic programming over prefixes avoids enumerating complete carousels.
/// Score each 1–3 photo group once, then reuse across slide counts.
Project compose(Project doc, FoldSettings rules, Map<String, double> aspects) {
  final ids = rules.order;
  final options = lengths(rules);
  final slides = options.reduce(
    (a, b) => (a - doc.slides).abs() <= (b - doc.slides).abs() ? a : b,
  );
  final best = List.generate(slides + 1, (_) => <int, _Choice>{});
  best[0][0] = (cost: 0, frames: []);
  final random = math.Random(rules.seed);
  for (int i = 0; i < ids.length; i++) {
    for (final end in groupEnds(rules, i)) {
      _Choice? choice;
      for (final layout in _layouts(
        end - i,
        doc.height,
        rules.gap,
        rules.layout,
      )) {
        double cost = rules.seed == 0 ? 0 : random.nextDouble() * .3;
        for (int k = 0; k < layout.length; k++) {
          final relative =
              layout[k].width / layout[k].height / aspects[ids[i + k]]!;
          cost += 1 - math.min(relative, 1 / relative);
          final safe = rules.focus[ids[i + k]];
          if (safe != null &&
              (safe.width > relative || safe.height > 1 / relative)) {
            cost += 1;
          }
        }
        if (choice == null || cost < choice.cost) {
          choice = (cost: cost, frames: layout);
        }
      }
      for (int page = 0; page < slides; page++) {
        final prev = best[page][i];
        if (prev == null) continue;
        final cost = prev.cost + choice!.cost;
        if (cost < (best[page + 1][end]?.cost ?? double.infinity)) {
          best[page + 1][end] = (cost: cost, frames: choice.frames);
        }
      }
    }
  }
  final previous = {for (final p in doc.layers) p.path: p};
  final pieces = <Piece>[];
  int end = ids.length;
  for (int page = slides; page > 0; page--) {
    final frames = best[page][end]!.frames;
    for (final rect in frames.reversed) {
      final id = ids[--end];
      final photo = Piece(
        kind: 'image',
        path: id,
        photoStyle: previous[id]?.photoStyle ?? const PhotoStyle(),
        exposure: previous[id]?.exposure ?? 0,
        x: rect.left + 1080 * (page - 1),
        y: rect.top,
        w: rect.width,
        h: rect.height,
      );
      pieces.add(_protect(photo, aspects[id]!, rules.focus[id]));
    }
  }
  return doc.edit(
    slides: slides,
    fold: rules,
    layers: pieces.reversed.toList(),
  );
}

Piece _protect(Piece photo, double aspect, Rect? region) {
  if (region == null) return photo;
  if (photo.photoStyle.paper.shaped) return photo.set(fit: true);
  final fraction = photo.w / photo.h / aspect;
  if (region.width > fraction || region.height > 1 / fraction) {
    return photo.set(fit: true);
  }
  double shift(double center, double visible) {
    if (visible >= 1) return 0;
    final start = (center - visible / 2).clamp(0.0, 1 - visible);
    return ((1 - visible) / 2 - start) / visible;
  }

  return photo.set(
    dx: shift(region.center.dx, fraction),
    dy: shift(region.center.dy, 1 / fraction),
  );
}
