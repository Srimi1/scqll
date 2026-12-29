import 'package:flutter/services.dart' show MethodChannel;
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'fonts.dart';
import 'motion.dart';
import 'paper.dart';
import 'paper_art.dart';
import 'scene.dart';
import 'ui.dart';

typedef StudioEdit = ({Paper paper, Paper canvasPaper, bool all});

class PaperStudio extends StatefulWidget {
  final Piece photo;
  final Map<String, ui.Image> images;
  final Project? project;
  final int tab;
  final Future<String?> Function()? location;
  final Future<String> Function()? cutout;
  const PaperStudio({
    super.key,
    required this.photo,
    required this.images,
    this.project,
    this.tab = 0,
    this.location,
    this.cutout,
  });
  @override
  State<PaperStudio> createState() => _Studio();
}

class _Studio extends State<PaperStudio> {
  late Paper print = widget.photo.photoStyle.paper;
  late Paper canvasPaper = widget.project?.canvasPaper ?? const Paper();
  late int tab = widget.tab;
  bool canvas = false, all = false, before = false, busy = false;
  int? selection;
  int get page => widget.photo.home(widget.project?.slides ?? 1);
  Paper get paper => canvas ? canvasPaper : print;
  Scrap? get item => selection == null ? null : paper.scraps[selection!];
  ColorScheme get scheme => Theme.of(context).colorScheme;
  bool get protected =>
      widget.project?.fold?.focus.containsKey(widget.photo.path) ?? false;
  @override
  void initState() {
    super.initState();
    if (print.scraps.isNotEmpty) selection = print.scraps.length - 1;
  }

  void change(Paper value) {
    setState(() {
      before = false;
      if (canvas) {
        canvasPaper = value;
      } else {
        print = value;
      }
    });
  }

  void set(Map<String, dynamic> patch) => change(paper.edit(patch));
  void replace(Scrap? value) {
    final list = paper.scraps.toList();
    if (value == null) {
      list.removeAt(selection!);
      selection = null;
    } else {
      list[selection!] = value;
    }
    change(paper.attach(list));
  }

  void tweak(Map<String, dynamic> patch) => replace(item!.edit(patch));
  void add(Scrap value) {
    selection = paper.scraps.length;
    change(
      paper.attach([
        ...paper.scraps,
        value.edit({'page': page}),
      ]),
    );
  }

  void scope(bool value) {
    setState(() {
      canvas = value;
      selection = null;
      before = false;
      for (int i = 0; i < paper.scraps.length; i++) {
        if (!canvas || visible(paper.scraps[i])) selection = i;
      }
    });
  }

  bool visible(Scrap s) => s.slide(widget.project!.slides) == page;
  Scrap positioned(Scrap s) {
    if (!s.sourceAnchor) return s;
    final photo = edited(print);
    final rect = Rect.fromLTWH(0, 0, photo.w, photo.h);
    final frame = printGeometry(rect, print, photo.fit).frame;
    var dest = photoDestination(photo, widget.images[photo.path]!, frame);
    if (['split', 'collage'].contains(print.mode)) {
      dest = dest.shift(
        Offset(frame.width * print.offsetX, frame.height * print.offsetY),
      );
    }
    return s.edit({
      'sourceAnchor': false,
      'x': (dest.left + s.x * dest.width) / photo.w,
      'y': (dest.top + s.y * dest.height) / photo.h,
      'size': s.size * dest.shortestSide / rect.shortestSide,
    });
  }

  void transfer() {
    final old = positioned(item!);
    replace(null);
    scope(!canvas);
    final p = widget.photo;
    final doc = widget.project!;
    final left = p.x - page * 1080;
    final factor = math.min(p.w, p.h) / math.min(1080.0, doc.height);
    add(
      old.edit({
        'x': canvas ? (left + old.x * p.w) / 1080 : (old.x * 1080 - left) / p.w,
        'y': canvas
            ? (p.y + old.y * p.h) / doc.height
            : (old.y * doc.height - p.y) / p.h,
        'size': canvas ? old.size * factor : old.size / factor,
      }),
    );
  }

  Piece edited(Paper value) {
    final p = widget.photo;
    final styled = p.set(photoStyle: p.photoStyle.copyWith(paper: value));
    return protected && value.shaped
        ? styled.set(fit: true, dx: 0, dy: 0)
        : styled;
  }

  Widget preview() {
    final doc = widget.project;
    final photo = edited(before ? const Paper() : print);
    final project = canvas
        ? doc!.edit(
            canvasPaper: before ? const Paper() : canvasPaper,
            layers: [
              for (final p in doc.layers) p.path == photo.path ? photo : p,
            ],
          )
        : null;
    final ratio = project == null ? photo.w / photo.h : 1080 / project.height;
    return Center(
      child: AspectRatio(
        aspectRatio: ratio,
        child: LayoutBuilder(
          builder: (context, b) {
            return GestureDetector(
              key: const ValueKey('paper-preview'),
              onPanUpdate: before || item == null || tab != 2
                  ? null
                  : (d) {
                      final active = positioned(item!);
                      replace(
                        active.edit({
                          'x': active.x + d.delta.dx / b.maxWidth,
                          'y': active.y + d.delta.dy / b.maxHeight,
                        }),
                      );
                    },
              onTapUp: tab != 2
                  ? null
                  : (e) {
                      final pt = e.localPosition;
                      double distance = double.infinity;
                      for (int i = 0; i < paper.scraps.length; i++) {
                        final s = positioned(paper.scraps[i]);
                        if (canvas && !visible(s)) continue;
                        final delta =
                            (pt - Offset(b.maxWidth * s.x, b.maxHeight * s.y))
                                .distance;
                        if (delta < distance) {
                          selection = i;
                          distance = delta;
                        }
                      }
                      setState(() {});
                    },
              child: ColoredBox(
                color: Color(doc?.bg ?? 0xff373737),
                child: CustomPaint(
                  painter: _Proof(
                    photo,
                    widget.images,
                    project: project,
                    page: page,
                  ),
                  size: Size.infinite,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget dial(
    String label,
    double value,
    ValueChanged<double> onChange, {
    double min = 0,
    double max = 1,
  }) => Row(
    children: [
      SizedBox(width: 100, child: Text(label, style: StudioType.label)),
      Expanded(
        child: Slider(
          key: ValueKey(label),
          min: min,
          max: max,
          value: value.clamp(min, max),
          onChanged: onChange,
        ),
      ),
      Text(switch (label) {
        'Rotation' => '${(value * 180 / math.pi).round()}°',
        'Direction' => '${(value * 360).round()}°',
        _ => '${(value * 100).round()}',
      }, style: StudioType.label),
    ],
  );
  Widget colors(int current, ValueChanged<int> change) => rail([
    for (final col in paperColors)
      IconButton(
        tooltip: 'Color #${col.toRadixString(16).substring(2)}',
        onPressed: () => change(col),
        icon: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: Color(col),
            shape: BoxShape.circle,
            border: Border.all(
              width: 2,
              color: col == current ? scheme.primary : scheme.outlineVariant,
            ),
          ),
        ),
      ),
  ]);

  Widget samples(
    Map<String, String> list,
    String? current,
    ValueChanged<String> choose, {
    String? keyName,
  }) => rail([
    for (final entry in list.entries)
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Semantics(
          selected: current == entry.key,
          button: true,
          child: InkWell(
            onTap: () => choose(entry.key),
            child: Column(
              children: [
                AnimatedContainer(
                  duration: motionDuration(context, 160),
                  width: 82,
                  height: 64,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: current == entry.key
                          ? scheme.primary
                          : scheme.surfaceContainerHigh,
                      width: 2,
                    ),
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: keyName == null
                      ? CustomPaint(painter: _StickerPreview(sample(entry.key)))
                      : CustomPaint(
                          painter: _Proof(
                            edited(
                              Paper.fromJson({
                                keyName: entry.key,
                                'strength': .95,
                                'shadow': keyName == 'edge' ? .6 : 0,
                              }),
                            ).set(w: 640, h: 480, dx: 0, dy: 0, fit: false),
                            widget.images,
                          ),
                        ),
                ),
                const SizedBox(height: 4),
                Text(
                  entry.value,
                  style: StudioType.label.copyWith(
                    color: current == entry.key
                        ? scheme.primary
                        : scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
  ]);

  List<Widget> stock() => [
    samples(
      materials,
      paper.material,
      (v) => set({'material': v}),
      keyName: 'material',
    ),
    if (paper.material != 'none') ...[
      dial('Intensity', paper.strength, (v) => set({'strength': v})),
      dial('Scale', paper.scale, (v) => set({'scale': v}), min: .5, max: 2),
    ],
    if (!canvas) ...[
      const SizedBox(height: 14),
      samples(
        edges,
        paper.edge,
        (v) => set({'edge': v, 'sides': paper.sides == 0 ? 15 : paper.sides}),
        keyName: 'edge',
      ),
      if (paper.edge != 'none') ...[
        rail([
          for (int i = 0; i < 4; i++)
            FilterChip(
              label: Text(['Top', 'Right', 'Bottom', 'Left'][i]),
              selected: paper.sides & (1 << i) != 0,
              onSelected: (_) => set({'sides': paper.sides ^ (1 << i)}),
            ),
        ]),
        dial('Roughness', paper.roughness, (v) => set({'roughness': v})),
        dial('Backing', paper.backing, (v) => set({'backing': v})),
      ],
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Fold corner'),
        value: paper.corner,
        onChanged: (v) => set({'corner': v}),
      ),
      ...light(),
    ],
    const Text('Paper color'),
    colors(paper.color, (v) => set({'color': v})),
  ];

  List<Widget> light() => [
    dial('Shadow', paper.shadow, (v) => set({'shadow': v})),
    if (paper.shadow > 0)
      dial('Direction', paper.direction, (v) => set({'direction': v})),
  ];

  Scrap sample(String key) => Scrap(
    key,
    color: switch (key) {
      'washi' => 0xfff29b85,
      'clip' || 'clear' || 'masking' => 0xfffff8e9,
      'stamp' || 'gems' => 0xffa6cbec,
      _ => 0xfff4df8d,
    },
    text: switch (key) {
      'note' => 'remember',
      'label' => 'good days',
      'writing' => 'love this',
      'type' => 'STORY',
      'place' => 'Here',
      'stamp' => 'AIR MAIL',
      'letter' => 'A',
      'number' => '01',
      'badge' => 'RF',
      _ => '',
    },
    font: switch (key) {
      'letter' || 'number' || 'type' || 'stamp' => 'Anton',
      'place' || 'badge' => 'Manrope',
      _ => 'Caveat',
    },
    y: switch (key) {
      'washi' || 'masking' || 'clear' || 'clip' => .1,
      _ => .72,
    },
    size: switch (key) {
      'letter' || 'number' || 'clip' || 'gems' => .27,
      'writing' || 'type' => .7,
      _ => .45,
    },
    angle: key == 'clip' ? 1.13 : -.1,
  );
  Future<Scrap> placeGems(Scrap value) async {
    // Detect on the uncropped photo. Anchor to source coordinates across reflows.
    final source = widget.images[widget.photo.path]!;
    final rec = ui.PictureRecorder();
    final w = math.max(2, source.width ~/ 2 * 2);
    final h = source.height;
    Canvas(rec).drawImageRect(
      source,
      Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint(),
    );
    final pic = rec.endRecording();
    try {
      final bitmap = await pic.toImage(w, h);
      try {
        final data = await bitmap.toByteData(format: ui.ImageByteFormat.png);
        final point = await const MethodChannel(
          'rollfold/portrait',
        ).invokeListMethod<double>('face', data!.buffer.asUint8List());
        if (point != null && point.length == 3) {
          return value.edit({
            'sourceAnchor': true,
            'x': point[0],
            'y': point[1],
            'size': point[2],
            'color': 0xffa6cbec,
          });
        }
      } finally {
        bitmap.dispose();
      }
    } catch (_) {
      // The manual sticker is available on devices without a detector.
    } finally {
      pic.dispose();
    }
    if (mounted) {
      message(context, 'No clear face found. Drag the gems into position.');
    }
    return value;
  }

  Future<void> insert(String kind) async {
    if (busy) return;
    var value = sample(kind);
    if (kind == 'gems' && !canvas) {
      setState(() => busy = true);
      value = await placeGems(value);
      if (!mounted) return;
      setState(() => busy = false);
    }
    if (value.text.isNotEmpty) {
      String? suggested;
      if (kind == 'place') suggested = await widget.location?.call();
      if (!mounted) return;
      final text = await prompt(
        context,
        stickers[kind]!,
        value: kind == 'place' ? suggested ?? '' : value.text,
        limit: 80,
      );
      if (text == null || !mounted) return;
      value = value.edit({'text': text});
    }
    add(value);
  }

  Future<void> rename() async {
    final text = await prompt(
      context,
      'Edit lettering',
      value: item!.text,
      limit: 80,
    );
    if (text != null && mounted) tweak({'text': text});
  }

  List<Widget> scraps() {
    final active = item;
    return [
      samples(stickers, active?.kind, insert),
      if (busy) const StudioProgress(),
      const SizedBox(height: 8),
      if (active == null)
        const Text('Pick a sticker, then drag it on the preview.'),
      rail([
        for (int i = 0; i < paper.scraps.length; i++)
          if (!canvas || visible(paper.scraps[i]))
            ChoiceChip(
              label: Text('${i + 1} · ${stickers[paper.scraps[i].kind]}'),
              selected: i == selection,
              onSelected: (_) => setState(() => selection = i),
            ),
      ]),
      if (active != null) ...[
        rail([
          if (active.text.isNotEmpty)
            TextButton(onPressed: rename, child: const Text('Edit text')),
          IconButton(
            tooltip: 'Duplicate sticker',
            onPressed: () =>
                add(active.edit({'x': active.x + .05, 'y': active.y + .05})),
            icon: const Icon(Icons.copy),
          ),
          IconButton(
            tooltip: 'Delete sticker',
            onPressed: () => replace(null),
            icon: const Icon(Icons.delete_outline),
          ),
          if (widget.project != null)
            TextButton(
              onPressed: transfer,
              child: Text(canvas ? 'Attach to photo' : 'Pin to slide'),
            ),
        ]),
        const Text('Drag on preview to move', style: StudioType.label),
        dial(
          'Size',
          active.size,
          (v) => tweak({'size': v}),
          min: .08,
          max: 1.5,
        ),
        dial(
          'Rotation',
          active.angle,
          (v) => tweak({'angle': v}),
          min: -3.15,
          max: 3.15,
        ),
        dial('Opacity', active.opacity, (v) => tweak({'opacity': v})),
        colors(active.color, (v) => tweak({'color': v})),
        if (active.text.isNotEmpty) ...[
          DropdownButton<String>(
            isExpanded: true,
            value: active.font,
            items: [
              for (final f in fonts)
                DropdownMenuItem(
                  value: f,
                  child: Text(f, style: TextStyle(fontFamily: f)),
                ),
            ],
            onChanged: (v) => tweak({'font': v}),
          ),
          colors(active.ink, (v) => tweak({'ink': v})),
          dial(
            'Tracking',
            active.spacing / 100,
            (v) => tweak({'spacing': v * 100}),
            min: -.05,
            max: .24,
          ),
          dial('Outline', active.outline, (v) => tweak({'outline': v})),
          if (!['writing', 'type'].contains(active.kind))
            samples(
              materials,
              active.material,
              (v) => tweak({'material': v}),
              keyName: 'material',
            ),
          if (active.material != 'none') ...[
            dial('Texture', active.strength, (v) => tweak({'strength': v})),
            dial(
              'Scale',
              active.scale,
              (v) => tweak({'scale': v}),
              min: .5,
              max: 2,
            ),
          ],
        ],
      ],
    ];
  }

  Future<void> separate(String mode) async {
    if (mode == 'none') {
      set({'mode': 'none', 'subject': ''});
      return;
    }
    setState(() => busy = true);
    try {
      final id = print.subject.isEmpty ? await widget.cutout!() : print.subject;
      if (!mounted) return;
      set({
        'subject': id,
        'mode': mode,
        'offsetX': mode == 'split' ? .06 : 0,
        'offsetY': 0,
      });
    } catch (e) {
      if (mounted) {
        message(context, 'Could not isolate subject. Try a clearer photo.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<Widget> layers() => [
    const Text(
      'Separate a subject on this device. Your original stays intact.',
    ),
    Wrap(
      spacing: 6,
      children: [
        for (final e in const {
          'none': 'Original',
          'collage': 'Paper collage',
          'split': 'Split layers',
          'blur': 'Motion blur',
        }.entries)
          ChoiceChip(
            label: Text(e.value),
            selected: print.mode == e.key,
            onSelected: busy ? null : (_) => separate(e.key),
          ),
      ],
    ),
    if (busy) const StudioProgress(),
    if (print.mode != 'none') ...[
      dial(
        print.mode == 'blur' ? 'Blur' : 'Outline',
        print.depth,
        (v) => set({'depth': v}),
      ),
      if (print.mode != 'blur') ...[
        dial(
          'Horizontal',
          print.offsetX,
          (v) => set({'offsetX': v}),
          min: -.5,
          max: .5,
        ),
        dial(
          'Vertical',
          print.offsetY,
          (v) => set({'offsetY': v}),
          min: -.5,
          max: .5,
        ),
        colors(print.color, (v) => set({'color': v})),
      ],
    ],
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        tooltip: 'Cancel studio',
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.close),
      ),
      title: const Text('Paper Studio', style: StudioType.body),
      actions: [
        FilledButton(
          onPressed: busy
              ? null
              : () => Navigator.pop<StudioEdit>(context, (
                  paper: print,
                  canvasPaper: canvasPaper,
                  all: all,
                )),
          child: const Text('Apply'),
        ),
        const SizedBox(width: 10),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            flex: 5,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: preview(),
            ),
          ),
          rail([
            if (widget.project != null && (tab == 0 || tab == 2)) ...[
              ChoiceChip(
                label: const Text('Photo'),
                selected: !canvas,
                onSelected: (_) => scope(false),
              ),
              ChoiceChip(
                label: Text('Slide ${page + 1}'),
                selected: canvas,
                onSelected: (_) => scope(true),
              ),
            ],
            IconButton(
              tooltip: before ? 'Show edits' : 'Show original',
              onPressed: () => setState(() => before = !before),
              icon: Icon(
                Icons.compare_outlined,
                color: before ? scheme.primary : null,
              ),
            ),
            TextButton(
              onPressed: () {
                if (tab == 2) {
                  selection = null;
                  change(
                    paper.attach([
                      if (canvas)
                        for (final s in paper.scraps)
                          if (!visible(s)) s,
                    ]),
                  );
                } else if (tab == 1) {
                  set({'frame': 'none'});
                } else if (tab == 3) {
                  separate('none');
                } else {
                  change(
                    Paper(
                      frame: paper.frame,
                      subject: paper.subject,
                      mode: paper.mode,
                      scraps: paper.scraps,
                      depth: paper.depth,
                      offsetX: paper.offsetX,
                      offsetY: paper.offsetY,
                    ),
                  );
                }
              },
              child: const Text('Reset'),
            ),
          ]),
          DefaultTabController(
            length: widget.cutout == null ? 3 : 4,
            initialIndex: tab,
            animationDuration: motionDuration(context, 310),
            child: IgnorePointer(
              ignoring: busy,
              child: TabBar(
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                indicatorAnimation: studioMotion(context)
                    ? TabIndicatorAnimation.elastic
                    : TabIndicatorAnimation.linear,
                onTap: (index) {
                  if (canvas && (index == 1 || index == 3)) scope(false);
                  setState(() {
                    tab = index;
                    before = false;
                  });
                },
                tabs: [
                  for (final label in [
                    'Paper',
                    'Frames',
                    'Stickers',
                    if (widget.cutout != null) 'Cutout',
                  ])
                    Tab(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            flex: 6,
            child: ListView(
              key: ValueKey((tab, canvas)),
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
              children: [
                if (tab == 0) ...stock(),
                if (tab == 1) ...[
                  samples(
                    frames,
                    print.frame,
                    (v) => set({'frame': v}),
                    keyName: 'frame',
                  ),
                  colors(print.color, (v) => set({'color': v})),
                  if ([
                    'instant',
                    'mat',
                    'magazine',
                    'stamp',
                  ].contains(print.frame))
                    dial('Border', print.width, (v) => set({'width': v})),
                  ...light(),
                ],
                if (tab == 2) ...scraps(),
                if (tab == 3) ...layers(),
                if (canvas && tab == 0)
                  const Text('Texture covers the background of every slide.'),
                if (widget.project != null && !canvas && tab < 2)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Apply paper and frame to all'),
                    subtitle: const Text(
                      'Keep individual stickers and cutouts',
                    ),
                    value: all,
                    onChanged: (v) => setState(() => all = v),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _Proof extends CustomPainter {
  final Piece photo;
  final Map<String, ui.Image> images;
  final Project? project;
  final int page;
  _Proof(this.photo, this.images, {this.project, this.page = 0});
  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) return;
    c.save();
    c.clipRect(Offset.zero & size);
    if (project != null) {
      final rect = Rect.fromLTWH(page * 1080.0, 0, 1080, project!.height);
      c.scale(size.width / 1080);
      c.translate(-rect.left, 0);
      paintScene(c, project!, images, rect, preview: true);
    } else {
      c.scale(size.width / photo.w, size.height / photo.h);
      drawPiece(
        c,
        photo.set(x: 0, y: 0, angle: 0),
        images[photo.path],
        subject: images[photo.photoStyle.paper.subject],
        preview: true,
      );
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_Proof old) =>
      old.photo != photo || old.project != project;
}

class _StickerPreview extends CustomPainter {
  final Scrap sample;
  _StickerPreview(this.sample);
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 800, size.height / 600);
    drawScrap(
      c,
      const Rect.fromLTWH(0, 0, 800, 600),
      sample.edit({
        'x': .5,
        'y': .5,
        'size':
            ['stamp', 'note', 'number', 'letter', 'clip'].contains(sample.kind)
            ? .75
            : 1.05,
      }),
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_StickerPreview old) => sample.kind != old.sample.kind;
}
