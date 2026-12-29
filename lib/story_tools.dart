import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'fold.dart';
import 'scene.dart';
import 'ui.dart';

FoldSettings subset(FoldSettings source, Set<String> keep) {
  final ids = source.order.where(keep.contains).toList();
  return source.edit(
    order: ids,
    locked: keep.contains(source.cover),
    pairs: source.pairs
        .where((id) => keep.contains(id) && keep.contains(source.partner(id)))
        .toSet(),
    focus: {
      for (final id in ids)
        if (source.focus.containsKey(id)) id: source.focus[id]!,
    },
  );
}

Future<Set<String>?> selectPhotos(
  BuildContext context,
  List<String> order,
  Map<String, ui.Image> images, {
  bool reveal = false,
  Set<String>? initial,
}) async {
  final selected = initial ?? (reveal ? <String>{} : order.toSet());
  return sheet<Set<String>>(
    context,
    reveal ? 'Swipe reveal' : 'Alternate cut',
    [
      Text(
        reveal
            ? 'Select before and after photos, in that order.'
            : 'Only checked photos will be copied. Keep at least two.',
      ),
      const SizedBox(height: 12),
      StatefulBuilder(
        builder: (ctx, refresh) => Column(
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final id in order)
                  Semantics(
                    label: 'Photo ${order.indexOf(id) + 1}',
                    selected: selected.contains(id),
                    child: GestureDetector(
                      onTap: () => refresh(() {
                        if (!selected.remove(id) &&
                            (!reveal || selected.length < 2)) {
                          selected.add(id);
                        }
                      }),
                      child: SizedBox.square(
                        dimension: 72,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            RawImage(image: images[id], fit: BoxFit.cover),
                            if (selected.contains(id))
                              Align(
                                alignment: Alignment.topRight,
                                child: CircleAvatar(
                                  radius: 13,
                                  backgroundColor: accent,
                                  child: Text(
                                    '${selected.toList().indexOf(id) + 1}',
                                    style: const TextStyle(
                                      color: studioBackground,
                                    ),
                                  ),
                                ),
                              )
                            else
                              const ColoredBox(color: Colors.black54),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: selected.length < 2
                  ? null
                  : () => Navigator.pop(ctx, selected),
              child: Text(
                reveal ? 'Align photos' : 'Use ${selected.length} photos',
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

/// The selected photos are the only private content carried into this copy.
Project revealLayout(
  Project source,
  Piece before,
  Piece after, {
  double? blend,
}) => Project(
  source.id,
  'Swipe reveal',
  blend == null ? 2 : 1,
  source.ratio,
  [before, blend == null ? after.set(x: 1080) : after.set(opacity: blend)],
  bg: source.bg,
  end: source.end,
  canvasPaper: source.canvasPaper.attach([]),
);

Future<Project?> revealCopy(
  BuildContext context,
  Project source,
  Map<String, ui.Image> images,
) async {
  final selected = await selectPhotos(
    context,
    source.fold!.order,
    images,
    reveal: true,
  );
  if (selected == null || !context.mounted) return null;
  final photos = [
    for (final id in selected)
      Piece(kind: 'image', path: id, x: 0, y: 0, w: 1080, h: source.height),
  ];
  int active = 1;
  double opacity = .5;
  return sheet<Project>(context, 'Align before and after', [
    const Text(
      'Drag either photo to align details. Fade between them to compare. Each photo exports as a full slide.',
    ),
    StatefulBuilder(
      builder: (ctx, refresh) {
        final p = photos[active];
        final image = images[p.path]!;
        final ratio = image.width / image.height * p.h / p.w;
        final xLimit = ((ratio > 1 ? ratio : 1) * p.zoom - 1) / 2;
        final yLimit = ((ratio < 1 ? 1 / ratio : 1) * p.zoom - 1) / 2;
        return Column(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * .4,
              ),
              child: AspectRatio(
                aspectRatio: 1080 / source.height,
                child: LayoutBuilder(
                  builder: (_, box) => GestureDetector(
                    onPanUpdate: (e) => refresh(() {
                      photos[active] = p.set(
                        dx: (photos[active].dx + e.delta.dx / box.maxWidth)
                            .clamp(-xLimit, xLimit)
                            .toDouble(),
                        dy: (photos[active].dy + e.delta.dy / box.maxHeight)
                            .clamp(-yLimit, yLimit)
                            .toDouble(),
                      );
                    }),
                    child: SlideThumb(
                      revealLayout(
                        source,
                        photos.first,
                        photos.last,
                        blend: opacity,
                      ),
                      images: images,
                    ),
                  ),
                ),
              ),
            ),
            Wrap(
              children: [
                for (int i = 0; i < 2; i++)
                  ChoiceChip(
                    label: Text(i == 0 ? 'Before' : 'After'),
                    selected: active == i,
                    onSelected: (_) => refresh(() => active = i),
                  ),
              ],
            ),
            Row(
              children: [
                const Text('Zoom'),
                Expanded(
                  child: Slider(
                    min: 1,
                    max: 4,
                    value: p.zoom,
                    onChanged: (v) => refresh(
                      () => photos[active] = p.set(zoom: v, dx: 0, dy: 0),
                    ),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                const Text('Fade'),
                Expanded(
                  child: Slider(
                    value: opacity,
                    onChanged: (v) => refresh(() => opacity = v),
                  ),
                ),
              ],
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                ctx,
                revealLayout(source, photos.first, photos.last),
              ),
              child: const Text('Create freeform copy'),
            ),
          ],
        );
      },
    ),
  ]);
}

/// Schematic itinerary. Each label and marker stays editable in freeform.
Project itinerary(Project source, List<String> stops) {
  if (stops.length < 2 || stops.length > 6 || source.slides == 20) {
    throw ArgumentError('Route requires 2–6 stops and a spare slide.');
  }
  final h = source.height;
  final points = [
    for (int i = 0; i < stops.length; i++)
      Offset(i.isEven ? .14 : .24, .25 + .62 * i / (stops.length - 1)),
  ];
  final ink = Color(source.bg).computeLuminance() > .45
      ? 0xff101010
      : 0xfff6f2ea;
  return source.edit(
    name: 'Trip · ${stops.first}',
    slides: source.slides + 1,
    canvasPaper: source.canvasPaper.attach([
      for (final sticker in source.canvasPaper.scraps)
        sticker.edit({'page': sticker.slide(source.slides) + 1}),
    ]),
    layers: [
      for (final p in source.layers) p.set(x: p.x + 1080),
      Piece(
        kind: 'text',
        text: 'THE ROUTE',
        font: 'SpaceGrotesk',
        color: ink,
        x: 60,
        y: h * .04,
        w: 960,
        h: h * .1,
      ),
      Piece(
        kind: 'ink',
        x: 0,
        y: 0,
        w: 1080,
        h: h,
        color: ink,
        points: [
          for (final pt in points) ...[pt.dx, pt.dy],
        ],
      ),
      for (int i = 0; i < points.length; i++) ...[
        Piece(
          kind: 'sticker',
          shape: 'circle',
          x: 1080 * points[i].dx - 20,
          y: h * points[i].dy - 20,
          w: 40,
          h: 40,
          color: 0xffff6045,
        ),
        Piece(
          kind: 'text',
          text: stops[i],
          x: 340,
          y: h * (points[i].dy - .042),
          w: 660,
          h: h * .084,
          color: ink,
        ),
      ],
    ],
  );
}

Future<Project?> routeCopy(BuildContext context, Project source) async {
  if (source.slides == 20) {
    message(context, 'Shorten your layout to 19 slides to add a route cover.');
    return null;
  }
  final input = await prompt(
    context,
    'Trip stops in order, separated by commas',
    limit: 180,
  );
  if (input == null) return null;
  final stops = input
      .split(RegExp('[,\n]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  if (stops.length < 2 || stops.length > 6) {
    if (context.mounted) {
      message(context, 'Enter 2–6 stops for your route cover.');
    }
    return null;
  }
  return itinerary(source, stops);
}
