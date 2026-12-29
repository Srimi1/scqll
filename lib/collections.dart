import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'fold.dart';
import 'paper.dart';
import 'photo_insights.dart';
import 'scene.dart';
import 'ui.dart';

const collections = {
  'scrap': 'Scrapbook',
  'trip': 'Trip journal',
  'magazine': 'Magazine',
  'booth': 'Photo booth',
  'film': 'Film roll',
  'vintage': 'Vintage',
  'birthday': 'Birthday',
  'recap': 'Year recap',
};

const months = [
  'JAN',
  'FEB',
  'MAR',
  'APR',
  'MAY',
  'JUN',
  'JUL',
  'AUG',
  'SEP',
  'OCT',
  'NOV',
  'DEC',
];

Future<DateTime?> _pickMonth(BuildContext context, DateTime initial) {
  int year = initial.year;
  return sheet<DateTime>(context, 'Assign a month', [
    StatefulBuilder(
      builder: (ctx, refresh) => Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Previous year',
                onPressed: year <= 1900 ? null : () => refresh(() => year--),
                icon: const Icon(Icons.chevron_left),
              ),
              Text('$year', style: StudioType.heading),
              IconButton(
                tooltip: 'Next year',
                onPressed: year >= 9999 ? null : () => refresh(() => year++),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Wrap(
            children: [
              for (int i = 0; i < 12; i++)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, DateTime(year, i + 1)),
                  child: Text(months[i]),
                ),
            ],
          ),
        ],
      ),
    ),
  ]);
}

Project applyCollection(
  Project doc,
  Map<String, double> aspects,
  String key,
  Map<String, DateTime> dates, {
  String? title,
  Map<String, DateTime>? recapDates,
}) {
  final old = doc.fold!;
  final recap = key == 'recap';
  final overrides = recapDates ?? old.recapDates;
  final dated = {...dates, ...overrides};
  final order = recap && dated.isNotEmpty
      ? <String>[
          if (old.locked) old.order.first,
          ...moments(old, dated).expand((g) => g),
        ]
      : old.order;
  final rules = old.edit(
    order: order,
    recapDates: recap ? overrides : null,
    gap: switch (key) {
      'booth' => 8,
      'magazine' => 16,
      _ => 32,
    },
    layout: switch (key) {
      'booth' => 'strip',
      'magazine' => 'editorial',
      _ => 'auto',
    },
  );
  final layers = {for (final p in doc.layers) p.path: p};
  Piece decorate(int i) {
    final p = layers[order[i]]!;
    final old = p.photoStyle.paper;
    final date = dated[p.path];
    final label = recap && date != null
        ? '${months[date.month - 1]} ${date.year}'
        : i == 0
        ? (title ?? collections[key]!)
        : '${i + 1}'.padLeft(2, '0');
    final tape = Scrap(
      i.isEven ? 'washi' : 'masking',
      origin: 'pack',
      angle: i.isEven ? -.16 : .14,
      x: i.isEven ? .34 : .7,
      y: .08,
      size: .36,
      color: i.isEven ? 0xfff6b67e : 0xffeee3c3,
    );
    final caption = Scrap(
      key == 'trip' && i == 0 ? 'place' : 'label',
      origin: 'pack',
      text: label,
      size: i == 0 ? .66 : .38,
      x: i == 0 ? .5 : .29,
      y: .82,
      material: 'recycled',
      color: 0xfffff8e9,
    );
    final paper = switch (key) {
      'booth' => const Paper(frame: 'booth', material: 'matte'),
      'film' => const Paper(frame: 'film', material: 'matte'),
      'magazine' => Paper(
        frame: i == 0 ? 'magazine' : 'mat',
        edge: i % 3 == 1 ? 'cut' : 'none',
        material: 'matte',
        width: .12,
      ),
      'vintage' => Paper(
        material: 'vintage',
        edge: i.isEven ? 'burnt' : 'ripped',
        frame: 'stamp',
        shadow: .7,
      ),
      'birthday' => Paper(
        material: 'folded',
        frame: 'instant',
        shadow: .7,
        color: i.isEven ? 0xfffedce7 : 0xfffff8e9,
      ),
      'trip' => Paper(
        material: i.isEven ? 'recycled' : 'notebook',
        edge: 'ripped',
        shadow: .65,
        corner: i.isOdd,
      ),
      'recap' => const Paper(frame: 'instant', shadow: .7, material: 'matte'),
      _ => Paper(
        material: i.isEven ? 'kraft' : 'crumpled',
        edge: 'torn',
        shadow: .8,
        frame: i % 3 == 0 ? 'instant' : 'none',
        roughness: .82,
      ),
    };
    final scraps = [
      if (['trip', 'scrap', 'birthday'].contains(key) &&
          !old.scraps.any(
            (s) =>
                s.origin != 'pack' &&
                ['washi', 'clear', 'masking'].contains(s.kind),
          ))
        tape,
      if (recap ||
          i == 0 && ['trip', 'birthday', 'scrap'].contains(key) ||
          key == 'trip' && i % 3 == 0)
        caption,
      if (key == 'birthday' && i.isOdd)
        const Scrap('gems', origin: 'pack', x: .68, y: .83, size: .35),
      for (final s in old.scraps)
        if (s.origin != 'pack') s,
    ];
    final look = switch (key) {
      'booth' => 'night',
      'magazine' => 'chrome',
      'vintage' => 'sepia',
      'film' => 'retro',
      _ => 'instant',
    };
    var style = p.photoStyle.copyWith(
      look: look,
      strength: .65,
      paper: paper.onPhoto(old).attach(scraps),
    );
    if (['film', 'booth', 'vintage'].contains(key)) {
      style = style.withOverlay('grain', .42);
    }
    return p.set(photoStyle: style);
  }

  final background = switch (key) {
    'booth' || 'film' => 0xff161617,
    'magazine' => 0xfff8f6ee,
    'birthday' => 0xffca465d,
    _ => 0xffe8dccc,
  };
  final base = doc.edit(
    layers: [for (int i = 0; i < order.length; i++) decorate(i)],
    bg: background,
    end: 0,
    canvasPaper: doc.canvasPaper.edit({
      'material': switch (key) {
        'scrap' => 'graph',
        'vintage' => 'news',
        'trip' => 'kraft',
        _ => 'none',
      },
    }),
    slides: key == 'booth' ? lengths(rules).first : doc.slides,
    ratio: key == 'booth' ? '9:16' : doc.ratio,
  );
  return compose(base, rules, aspects);
}

Future<Project?> chooseCollection(
  BuildContext context,
  Project doc,
  Map<String, double> aspects,
  Map<String, ui.Image> images,
  Map<String, DateTime> dates,
) {
  String selected = 'scrap';
  String? title;
  final overrides = {...doc.fold!.recapDates};
  return sheet<Project>(context, 'Collections', [
    StatefulBuilder(
      builder: (ctx, refresh) {
        final adjusted = {...dates, ...overrides};
        final result = applyCollection(
          doc,
          aspects,
          selected,
          dates,
          title: title,
          recapDates: overrides,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            rail([
              for (final entry in collections.entries)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: entry.key == selected,
                  onSelected: (_) => refresh(() {
                    selected = entry.key;
                    title = null;
                  }),
                ),
            ]),
            const SizedBox(height: 14),
            SizedBox(
              height: 240,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: result.slides,
                itemBuilder: (_, index) => AspectRatio(
                  aspectRatio: 1080 / result.height,
                  child: CustomPaint(
                    painter: Art(result, images: images, slide: index),
                  ),
                ),
              ),
            ),
            if (selected == 'recap') ...[
              Text(
                '${adjusted.length} of ${doc.layers.length} dated. Tap a photo to assign its month. Undated groups follow dated ones. Cover and pairs stay together.',
              ),
              rail([
                for (final id in doc.fold!.order)
                  TextButton(
                    onPressed: () async {
                      final date = await _pickMonth(
                        ctx,
                        adjusted[id] ??
                            adjusted.values.firstOrNull ??
                            DateTime.now(),
                      );
                      if (date != null && ctx.mounted) {
                        refresh(() => overrides[id] = date);
                      }
                    },
                    child: Column(
                      children: [
                        RawImage(
                          image: images[id],
                          width: 52,
                          height: 54,
                          fit: BoxFit.cover,
                        ),
                        Text(
                          adjusted[id] == null
                              ? 'Month'
                              : months[adjusted[id]!.month - 1],
                        ),
                      ],
                    ),
                  ),
              ]),
            ],
            if (['trip', 'birthday', 'scrap'].contains(selected))
              TextButton(
                onPressed: () async {
                  final value = await prompt(
                    ctx,
                    selected == 'trip' ? 'Destination' : 'Cover label',
                    value: title ?? collections[selected]!,
                    limit: 40,
                  );
                  if (value != null && ctx.mounted) {
                    refresh(() => title = value);
                  }
                },
                child: Text('Edit cover · ${title ?? collections[selected]}'),
              ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'Replaces paper, looks and collection labels. Keeps your own stickers, cutouts and pairs.',
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, result),
              child: const Text('Apply collection'),
            ),
          ],
        );
      },
    ),
  ]);
}
