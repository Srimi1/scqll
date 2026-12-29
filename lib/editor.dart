import 'personal_style.dart';
import 'refine.dart';
import 'dart:math' as math;
import 'dart:io' show FileSystemException;
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'scene.dart';
import 'catalog.dart';
import 'drafts.dart';
import 'ui.dart';
import 'media.dart';
import 'picker_recovery.dart';
import 'export.dart';
import 'fonts.dart';
import 'online.dart';
import 'preview.dart';
import 'effects_editor.dart';
import 'hair_color.dart';
import 'editor_motion.dart';
import 'motion.dart';
import 'ai_composer.dart';
import 'ai_layout.dart';
import 'chatgpt.dart';
import 'image_edit.dart';

class Editor extends StatefulWidget {
  final Project project;
  final Drafts drafts;
  final String? mode;
  final RecoveredMedia? recovered;
  final EditIdea? aiIdea;
  const Editor(
    this.project,
    this.drafts, {
    super.key,
    this.mode,
    this.recovered,
    this.aiIdea,
  });
  @override
  State<Editor> createState() => _Editor();
}

class _Editor extends State<Editor> {
  late Project doc = widget.project;
  late EditIdea? _aiIdea = widget.aiIdea;
  late final pool = MediaPool(widget.drafts.folder(doc.id));
  final undo = <Project>[], redo = <Project>[];
  int? selected;
  Piece? get current => selected == null ? null : doc.layers[selected!];
  bool busy = true, ink = false, crop = false, closing = false;
  int page = 0;
  double zoom = 1, unit = 1;
  Offset camera = Offset.zero;
  Size area = Size.zero;
  List<Offset> stroke = [];
  Future<void> pending = Future.value();
  String? error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      init();
    });
  }

  Future<void> init() async {
    try {
      for (final l in doc.layers) {
        try {
          await pool.ensure(l);
        } on Object {
          error = 'Media missing. Replace affected layers before export.';
        }
      }
      if (!mounted) return;
      setState(() => busy = false);
      if (widget.recovered case final recovered?) {
        final destination = recovered.pick;
        jump(destination.page.clamp(0, doc.slides - 1));
        await run(() => applyPicked(destination, recovered.files));
        return;
      }
      if (widget.mode == 'Panorama') {
        await pick(span: true);
      }
      if (widget.mode == 'Grid') await grids();
      if (widget.mode == 'Template') await pick(fill: true);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error =
              'A source file could not be loaded. Replace missing media before exporting.';
        });
      }
    }
  }

  @override
  void dispose() {
    pool.dispose();
    super.dispose();
  }

  void save() {
    final snapshot = doc;
    final drafts = widget.drafts;
    pending = pending.then((_) async {
      try {
        await drafts.save(snapshot);
        if (mounted && error?.startsWith('Draft save failed') == true) {
          setState(() => error = null);
        }
      } catch (_) {
        if (mounted) {
          setState(() => error = 'Draft save failed. Check device storage.');
        }
      }
    });
  }

  Future<void> leave() async {
    if (busy || closing || ModalRoute.of(context)?.isCurrent != true) return;
    final snapshot = doc;
    final shouldSave =
        snapshot.layers.isNotEmpty || undo.isNotEmpty || redo.isNotEmpty;
    setState(() => closing = true);
    await pending;
    if (!mounted) return;
    try {
      if (shouldSave) await widget.drafts.save(snapshot);
    } catch (_) {
      if (!mounted) return;
      final discard = await confirm(
        context,
        'Draft save failed',
        'Leave without saving?',
      );
      if (!mounted) return;
      if (!discard) {
        setState(() => closing = false);
        return;
      }
    }
    if (mounted && snapshot.layers.isNotEmpty) {
      try {
        await pool.dir.create(recursive: true);
        if (!mounted) return;
        final cover = pool.file('cover.png');
        await writeImage(await render(snapshot, pool.images, 0, 240), cover);
        await FileImage(cover).evict();
      } catch (_) {
        // The cover is a convenience. The draft is stored independently.
      }
    }
    if (!mounted) return;
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    } else {
      setState(() => closing = false);
    }
  }

  void commit(
    Project next, {
    Project? before,
    int? select,
    bool saved = false,
  }) {
    if (closing) return;
    if (saved && error?.startsWith('Draft save failed') == true) error = null;
    if (error?.startsWith('Media missing') == true &&
        !next.layers.any(
          (p) => p.path.isNotEmpty && !pool.images.containsKey(p.path),
        )) {
      error = null;
    }
    undo.add(before ?? doc);
    if (undo.length > 80) undo.removeAt(0);
    redo.clear();
    setState(() {
      doc = next;
      selected = select;
      crop = false;
      page = page.clamp(0, doc.slides - 1);
    });
    if (!saved) save();
  }

  void history(List<Project> source, List<Project> target) {
    if (source.isEmpty) return;
    target.add(doc);
    setState(() {
      doc = source.removeLast();
      selected = null;
      crop = false;
      page = page.clamp(0, doc.slides - 1);
    });
    save();
  }

  void change(Piece p) {
    if (selected == null) return;
    final list = doc.layers.toList()..[selected!] = p;
    commit(doc.edit(layers: list), select: selected);
  }

  void add(Piece p) {
    commit(doc.edit(layers: [...doc.layers, p]), select: doc.layers.length);
  }

  Piece centered(Piece p) =>
      p.set(x: page * 1080 + (1080 - p.w) / 2, y: (doc.height - p.h) / 2);
  Future<void> run(Future<void> Function() action) async {
    if (!mounted || busy || closing) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        message(
          context,
          e is StateError
              ? e.message
              : 'Could not complete the action. Check access and storage.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pick({
    bool span = false,
    bool fill = false,
    bool replace = false,
  }) async {
    await run(() async {
      await pending;
      if (!mounted) return;
      final pick = MediaPick(
        doc,
        replace
            ? MediaPickMode.replace
            : span
            ? MediaPickMode.span
            : fill
            ? MediaPickMode.fill
            : MediaPickMode.add,
        page: page,
        layer: replace ? selected : null,
      );
      final files = await pick.select(widget.drafts);
      if (files.isEmpty || !mounted) return;
      await applyPicked(pick, files);
    });
  }

  Future<void> applyPicked(MediaPick pick, List<XFile> files) async {
    final list = doc.layers.toList();
    final mode = pick.mode;
    final replacement = pick.layer;
    if (mode == MediaPickMode.replace &&
        (files.length != 1 ||
            replacement == null ||
            replacement < 0 ||
            replacement >= list.length ||
            list[replacement].locked)) {
      throw StateError('That layer is unavailable. Select another layer.');
    }

    final places = [
      for (int i = 0; i < list.length; i++)
        if (list[i].kind == 'slot' && !list[i].locked) i,
    ];
    final slots = [
      for (int i = 0; i < files.length; i++)
        if (mode == MediaPickMode.replace)
          replacement
        else if (mode == MediaPickMode.fill && i < places.length)
          places[i]
        else
          null,
    ];
    final span = mode == MediaPickMode.span;
    final start = pick.page.clamp(0, doc.slides - 1);
    final additions = await pool.addBatch([
      for (int i = 0; i < files.length; i++)
        (
          files[i],
          slots[i] != null
              ? list[slots[i]!]
              : Piece(
                  kind: 'slot',
                  x: span
                      ? 0
                      : 1080.0 * ((start + i) % doc.slides) +
                            54 +
                            (i ~/ doc.slides) * 16,
                  y: span ? 0 : doc.height * .1 + (i ~/ doc.slides) * 16,
                  w: span ? doc.width : 972,
                  h: span ? doc.height : doc.height * .8,
                ),
        ),
    ]);
    var committed = false;
    try {
      if (!mounted) return;
      int? last;
      for (int i = 0; i < additions.length; i++) {
        final slot = slots[i];
        if (slot == null) {
          last = list.length;
          list.add(additions[i]);
        } else {
          last = slot;
          list[slot] = additions[i];
        }
      }
      final next = doc.edit(layers: list);
      final drafts = widget.drafts;
      await pending;
      await drafts.finishPickedDraft(next);
      committed = true;
      if (mounted) {
        commit(next, select: additions.length == 1 ? last : null, saved: true);
      }
    } finally {
      if (!committed) {
        for (final piece in additions) {
          try {
            await pool.discard(piece);
          } catch (_) {
            // Preserve the original import error if cleanup also fails.
          }
        }
      }
    }
  }

  Future<void> grids() async {
    final i = await choose(
      'Grid layouts',
      50,
      (n) => SlideThumb(doc.edit(slides: 1, layers: grid(n, doc.height))),
    );
    if (i == null || !mounted) return;
    final newGrid = grid(i, doc.height);
    final existing = doc.layers
        .where(
          (l) =>
              !l.locked &&
              l.home(doc.slides) == page &&
              ['image', 'video'].contains(l.kind),
        )
        .toList();
    final list = doc.layers
        .where(
          (l) =>
              !(!l.locked &&
                  l.home(doc.slides) == page &&
                  (l.kind == 'slot' ||
                      existing.take(newGrid.length).contains(l))),
        )
        .toList();
    for (int k = 0; k < newGrid.length; k++) {
      final cell = newGrid[k].set(x: newGrid[k].x + page * 1080);
      list.add(
        k < existing.length
            ? existing[k].set(
                x: cell.x,
                y: cell.y,
                w: cell.w,
                h: cell.h,
                angle: 0,
                zoom: 1,
                dx: 0,
                dy: 0,
              )
            : cell,
      );
    }
    commit(doc.edit(layers: list));
  }

  Future<int?> choose(
    String title,
    int count,
    Widget Function(int) draw, {
    int cols = 4,
  }) => sheet<int>(context, title, [
    SizedBox(
      height: MediaQuery.sizeOf(context).height * .44,
      child: GridView.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
        ),
        itemCount: count,
        itemBuilder: (ctx, i) => InkWell(
          onTap: () => Navigator.pop(ctx, i),
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(child: draw(i)),
          ),
        ),
      ),
    ),
  ]);
  Future<void> text([Piece? p]) async {
    final value = await prompt(context, 'Text', value: p?.text ?? '');
    if (value == null || !mounted) return;
    if (p != null) {
      change(p.set(text: value, group: isAiCaption(p) ? '' : p.group));
    } else {
      add(
        centered(
          Piece(
            kind: 'text',
            x: 0,
            y: 0,
            w: 810,
            h: 230,
            text: value,
            font: 'SpaceGrotesk',
            color: Color(doc.bg).computeLuminance() < .18
                ? palette[1]
                : palette[0],
          ),
        ),
      );
    }
  }

  Future<void> photoEffects({int? index}) async {
    final photos = [
      for (var i = 0; i < doc.layers.length; i++)
        if (doc.layers[i].kind == 'image' && !doc.layers[i].locked) i,
    ];
    if (photos.isEmpty) return;
    if (index == null && photos.length > 1) {
      final choice = await choose(
        'Choose a photo',
        photos.length,
        (i) => Semantics(
          label: 'Photo ${i + 1}',
          child: RawImage(
            image: pool.images[doc.layers[photos[i]].path],
            fit: BoxFit.cover,
          ),
        ),
      );
      if (!mounted || choice == null) return;
      index = photos[choice];
    }
    final target = index ?? photos.first;
    final photo = doc.layers[target];
    final image = pool.images[photo.path];
    if (image == null) {
      message(context, 'Photo is still loading.');
      return;
    }
    final edit = await Navigator.push<EffectEdit>(
      context,
      MaterialPageRoute(
        builder: (_) => EffectsEditor(
          photo: photo,
          image: image,
          subject: pool.images[photo.photoStyle.paper.subject],
          multiplePhotos: photos.length > 1,
        ),
      ),
    );
    if (!mounted || edit == null) return;
    commit(
      doc.edit(
        layers: [
          for (var i = 0; i < doc.layers.length; i++)
            if (i == target)
              edit.photo
            else if (edit.allPhotos &&
                doc.layers[i].kind == 'image' &&
                !doc.layers[i].locked)
              doc.layers[i].set(
                photoStyle: edit.photo.photoStyle.copyWith(
                  paper: edit.copyPaper
                      ? edit.photo.photoStyle.paper.onPhoto(
                          doc.layers[i].photoStyle.paper,
                        )
                      : doc.layers[i].photoStyle.paper,
                ),
                exposure: edit.photo.exposure,
                filter: edit.photo.filter,
              )
            else
              doc.layers[i],
        ],
      ),
      select: target,
    );
  }

  Future<void> designs(bool frames) async {
    Piece item(int i) => frames ? frame(i) : sticker(i);
    final n = await choose(
      frames ? 'Frames' : 'Stickers',
      frames ? 30 : 200,
      (i) => SlideThumb(
        Project.blank(1, '1:1').edit(
          bg: 0xff747577,
          layers: [item(i).set(x: 100, y: 100, w: 880, h: 880)],
        ),
      ),
    );
    if (n != null && mounted) add(centered(item(n)));
  }

  Future<void> colors({bool background = false}) async {
    final n = await choose(
      background ? 'Colors & gradients' : 'Color',
      palette.length + (background ? 40 : 0),
      (i) => DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: i < palette.length ? Color(palette[i]) : null,
          gradient: i < palette.length
              ? null
              : LinearGradient(
                  colors: [
                    Color(gradients[i - palette.length].$1),
                    Color(gradients[i - palette.length].$2),
                  ],
                ),
        ),
        child: const SizedBox.expand(),
      ),
    );
    if (n == null || !mounted) return;
    if (!background) {
      change(current!.set(color: palette[n]));
      return;
    }
    final (a, b) = n < palette.length
        ? (palette[n], 0)
        : gradients[n - palette.length];
    commit(doc.edit(bg: a, end: b));
  }

  Future<void> adjust(Piece p) async {
    final original = doc;
    final index = selected!;
    var temp = p;
    final duration = pool.durations[p.path] ?? 0;
    void update(Piece next) {
      temp = next;
      setState(
        () => doc = doc.edit(layers: doc.layers.toList()..[index] = temp),
      );
    }

    await sheet<void>(context, 'Adjust', [
      StatefulBuilder(
        builder: (ctx, refresh) {
          Widget slider(
            String name,
            double value,
            double min,
            double max,
            Piece Function(double) apply,
          ) => Row(
            children: [
              SizedBox(width: 78, child: Text(name)),
              Expanded(
                child: Slider(
                  value: value.clamp(min, max),
                  min: min,
                  max: max,
                  onChanged: (n) => refresh(() => update(apply(n))),
                ),
              ),
              Text(value.toStringAsFixed(1)),
            ],
          );
          return Column(
            children: [
              slider(
                'Opacity',
                temp.opacity,
                0,
                1,
                (v) => temp.set(opacity: v),
              ),
              slider(
                'Rotate',
                temp.angle,
                -math.pi,
                math.pi,
                (v) => temp.set(angle: v),
              ),
              if (p.kind != 'video')
                slider(
                  'Corners',
                  temp.radius,
                  0,
                  400,
                  (v) => temp.set(radius: v),
                ),
              if (p.kind == 'image')
                slider(
                  'Exposure',
                  temp.exposure,
                  -1,
                  1,
                  (v) => temp.set(exposure: v),
                ),
              if (p.kind == 'video' && duration > .1) ...[
                slider('Volume', temp.volume, 0, 1, (v) => temp.set(volume: v)),
                slider(
                  'Start (s)',
                  temp.start,
                  0,
                  temp.stop - .05,
                  (v) => temp.set(start: v),
                ),
                slider(
                  'End (s)',
                  temp.stop,
                  temp.start + .05,
                  duration,
                  (v) => temp.set(stop: v),
                ),
                SwitchListTile(
                  title: const Text('Loop shorter clips'),
                  value: temp.loop,
                  onChanged: (v) => refresh(() => update(temp.set(loop: v))),
                ),
              ],
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done'),
              ),
            ],
          );
        },
      ),
    ]);
    if (mounted && temp != p) commit(doc, before: original, select: index);
  }

  Future<void> layers() async {
    final group = <int>{};
    await sheet<void>(context, 'Layers', [
      StatefulBuilder(
        builder: (ctx, refresh) => Column(
          children: [
            for (int i = doc.layers.length - 1; i >= 0; i--)
              ListTile(
                leading: Checkbox(
                  value: group.contains(i),
                  onChanged: (val) => refresh(() {
                    if (val!) {
                      group.add(i);
                    } else {
                      group.remove(i);
                    }
                  }),
                ),
                title: Text(
                  doc.layers[i].text.isEmpty
                      ? '${doc.layers[i].kind}  ${i + 1}'
                      : doc.layers[i].text,
                  maxLines: 1,
                ),
                subtitle: doc.layers[i].group != ''
                    ? const Text('Grouped')
                    : null,
                onTap: () {
                  jump(doc.layers[i].home(doc.slides));
                  setState(() => selected = i);
                  Navigator.pop(ctx);
                },
                trailing: IconButton(
                  icon: Icon(
                    doc.layers[i].locked ? Icons.lock : Icons.lock_open,
                  ),
                  onPressed: () {
                    setState(() => selected = i);
                    change(current!.set(locked: !current!.locked));
                    refresh(() {});
                  },
                ),
              ),
            FilledButton(
              onPressed: group.isEmpty
                  ? null
                  : () {
                      final id = group.length > 1 ? uniqueName() : '';
                      commit(
                        doc.edit(
                          layers: [
                            for (int i = 0; i < doc.layers.length; i++)
                              group.contains(i)
                                  ? doc.layers[i].set(group: id)
                                  : doc.layers[i],
                          ],
                        ),
                      );
                      Navigator.pop(ctx);
                    },
              child: Text(
                group.length > 1 ? 'Group selected' : 'Ungroup selected',
              ),
            ),
          ],
        ),
      ),
    ]);
  }

  Project? base;
  Piece? original;
  Offset origin = Offset.zero, initialCamera = Offset.zero;
  double initialZoom = 1;
  bool resize = false;
  int? hit(Offset point) {
    for (int i = doc.layers.length - 1; i >= 0; i--) {
      if (!doc.layers[i].locked && doc.layers[i].contains(point)) return i;
    }
    return null;
  }

  Offset local(Offset point) => (point - camera) / unit;
  void jump(int i) {
    setState(() {
      page = i;
      selected = null;
      crop = false;
      zoom = 1;
      camera = Offset.zero;
    });
  }

  void begin(ScaleStartDetails d) {
    base = doc;
    initialZoom = zoom;
    initialCamera = camera;
    origin = d.localFocalPoint;
    final pt = local(origin);
    if (ink) {
      stroke = [pt];
      return;
    }
    final prev = current;
    resize =
        prev != null &&
        !prev.locked &&
        (pt -
                    (prev.box.center +
                        Offset.fromDirection(
                          prev.angle + math.atan2(prev.h, prev.w),
                          prev.box.size.bottomRight(Offset.zero).distance / 2,
                        )))
                .distance <
            22 / unit;
    if (!resize && !crop) selected = hit(pt);
    original = current;
  }

  void move(ScaleUpdateDetails d) {
    final p = original;
    final delta = d.localFocalPoint - origin;
    if (ink) {
      setState(() => stroke = [...stroke, local(d.localFocalPoint)]);
      return;
    }
    if (p == null) {
      final newZoom = (initialZoom * d.scale).clamp(.3, 4.0);
      final next =
          d.localFocalPoint -
          (origin - initialCamera) * (newZoom / initialZoom);
      final scale = unit * newZoom / zoom;
      setState(() {
        zoom = newZoom;
        camera = Offset(
          next.dx.clamp(-doc.width * scale + 40, area.width - 40),
          next.dy.clamp(-doc.height * scale + 40, area.height - 40),
        );
        page = ((area.width / 2 - camera.dx) / scale / 1080).floor().clamp(
          0,
          doc.slides - 1,
        );
      });
      return;
    }
    if (p.locked) return;
    final v = delta / unit;
    final list = base!.layers.toList();
    if (crop) {
      list[selected!] = p.set(
        zoom: (p.zoom * d.scale).clamp(1, 8),
        dx: (p.dx + v.dx / p.w).clamp(-1, 1),
        dy: (p.dy + v.dy / p.h).clamp(-1, 1),
      );
    } else {
      final center = p.box.center;
      final k =
          (resize
                  ? (local(d.localFocalPoint) - center).distance /
                        math.max(1, (local(origin) - center).distance)
                  : d.scale)
              .clamp(
                20 / math.min(p.w, p.h),
                math.max(
                  20 / math.min(p.w, p.h),
                  doc.width * 2 / math.max(p.w, p.h),
                ),
              );
      final a = resize ? 0.0 : d.rotation;
      var target = resize ? center : center + v;
      if (!resize && d.scale == 1 && p.group.isEmpty) {
        double snap(double n, double size, Iterable<double> guides) {
          for (final guide in guides) {
            for (final edge in [0.0, -size / 2, size / 2]) {
              if ((n + edge - guide).abs() < 5 / unit) return guide - edge;
            }
          }
          return n;
        }

        final others = base!.layers.where((l) => l != p);
        target = Offset(
          snap(target.dx, p.w, [
            for (int j = 0; j <= 2 * doc.slides; j++) j * 540.0,
            ...others.expand((o) => [o.box.left, o.box.right]),
          ]),
          snap(target.dy, p.h, [
            0,
            doc.height / 2,
            doc.height,
            ...others.expand((o) => [o.box.top, o.box.bottom]),
          ]),
        );
      }
      for (int i = 0; i < list.length; i++) {
        final l = list[i];
        if (i != selected &&
            (l.locked || p.group.isEmpty || l.group != p.group)) {
          continue;
        }
        final diff = l.box.center - center;
        final at =
            target +
            Offset.fromDirection(diff.direction + a, diff.distance * k);
        list[i] = l.set(
          x: at.dx - l.w * k / 2,
          y: at.dy - l.h * k / 2,
          w: l.w * k,
          h: l.h * k,
          angle: l.angle + a,
        );
      }
    }
    setState(() => doc = base!.edit(layers: list));
  }

  void end(ScaleEndDetails d) {
    if (ink && stroke.length > 1) {
      final bounds = stroke
          .map((o) => Rect.fromCircle(center: o, radius: 5))
          .reduce((a, b) => a.expandToInclude(b));
      add(
        Piece(
          kind: 'ink',
          x: bounds.left,
          y: bounds.top,
          w: bounds.width,
          h: bounds.height,
          points: [
            for (final pt in stroke) ...[
              (pt.dx - bounds.left) / bounds.width,
              (pt.dy - bounds.top) / bounds.height,
            ],
          ],
        ),
      );
      setState(() => stroke = []);
      return;
    }
    if (base != null && base != doc) {
      final wasCrop = crop;
      commit(doc, before: base, select: selected);
      crop = wasCrop;
    }
  }

  Future<void> preview({bool export = false}) async {
    if (doc.layers.isEmpty) {
      message(context, 'Add media or text first.');
      return;
    }
    if (doc.layers.any(
      (p) => p.path.isNotEmpty && !pool.images.containsKey(p.path),
    )) {
      message(context, 'Replace missing files first.');
      return;
    }
    if (doc.layers.any((p) => p.kind == 'slot') &&
        !await confirm(
          context,
          'Empty placeholders',
          'Unfilled slots will be omitted. Continue?',
        )) {
      return;
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => Preview(doc, pool, export: export)),
    );
  }

  Future<void> more() async {
    final result = await sheet<String>(context, 'Project', [
      for (final s in [
        if (_canRevise) 'Ask AI',
        if (_aiIdea != null) 'Suggested background edit',
        'Rename',
        'Change format',
        'Swipe preview',
        'Personal styles',
        'Publish layout',
        'Remove slide',
      ])
        ListTile(title: Text(s), onTap: () => Navigator.pop(context, s)),
    ]);
    if (!mounted) return;
    switch (result) {
      case 'Ask AI':
        await run(() async {
          final next = await Navigator.push<AiDraft>(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  AiComposer(widget.drafts, project: doc, pool: pool),
            ),
          );
          if (next != null && mounted) {
            _aiIdea = next.idea;
            commit(next.project);
          }
        });
      case 'Suggested background edit':
        final idea = _aiIdea;
        final index = doc.layers.indexWhere(
          (p) => p.kind == 'image' && p.path == idea?.asset,
        );
        if (idea != null && index >= 0) await _editImage(index, idea: idea);
      case 'Rename':
        final s = await prompt(
          context,
          'Project name',
          value: doc.name,
          limit: 70,
        );
        if (s != null) commit(doc.edit(name: s));
      case 'Change format':
        final ratio = await sheet<String>(context, 'Slide format', [
          for (final item in heights.keys)
            ListTile(
              title: Text(item),
              onTap: () => Navigator.pop(context, item),
            ),
        ]);
        if (ratio != null) {
          final shift = (heights[ratio]! - doc.height) / 2;
          commit(
            doc.edit(
              ratio: ratio,
              layers: [for (final p in doc.layers) p.set(y: p.y + shift)],
            ),
          );
          jump(page);
        }
      case 'Swipe preview':
        await preview();
      case 'Remove slide':
        if (doc.slides == 1) {
          message(context, 'Keep at least one slide.');
          return;
        }
        if (await confirm(
          context,
          'Remove slide ${page + 1}?',
          'Layers centered on this slide will be removed.',
        )) {
          commit(doc.removeSlide(page));
          jump(page);
        }
      case 'Personal styles':
        final next = await styleSheet(context, widget.drafts, doc);
        if (next != null && mounted) commit(next);
      case 'Publish layout':
        if (await confirm(
          context,
          'Submit for community review?',
          'Layout geometry, text and title will be uploaded to your server. Photos and clips become empty slots.',
        )) {
          await run(() async {
            await Server.instance.submit(doc);
            if (mounted) message(context, 'Sent for review');
          });
        }
    }
  }

  bool get _canRevise {
    if (!aiModeEnabled ||
        doc.ratio != '4:5' ||
        doc.layers.any((p) => p.kind == 'video')) {
      return false;
    }
    final count = doc.layers.where((p) => p.kind == 'image').length;
    if (doc.layers.any((p) => p.locked)) {
      if (doc.layers.any((p) => p.locked && p.home(doc.slides) != 0) ||
          doc.layers.any(
            (p) => p.bounds.left < 1080 && p.bounds.right > 1080,
          )) {
        return false;
      }
      final cover = doc.layers
          .where((p) => p.kind == 'image' && p.home(doc.slides) == 0)
          .length;
      if (cover == 0 || cover > 3) return false;
    }
    return count > 0 && count <= 20;
  }

  Future<void> _editImage(int index, {EditIdea? idea}) => run(() async {
    final source = doc.layers[index];
    if (source.locked) throw StateError('Unlock this photo before editing it.');
    final result = await generativeImageEdit(
      context,
      pool,
      source,
      direction: idea?.prompt,
    );
    if (result == null || !mounted) return;
    final pieces = doc.layers.toList()..[index] = result;
    final next = doc.edit(layers: pieces);
    try {
      await pending;
      await widget.drafts.save(next);
    } on Object {
      await pool.discard(result);
      rethrow;
    }
    if (!mounted) return;
    if (_aiIdea?.asset == source.path) _aiIdea = null;
    commit(next, select: index, saved: true);
    try {
      await pool.file('image-edit-pending.json').delete();
    } on FileSystemException {
      // The saved draft is usable even if the receipt requires manual cleanup.
    }
  });

  List<Widget> controls() {
    final p = current;
    if (ink) {
      return [
        tool(
          Icons.done,
          'Done',
          () => setState(() => ink = false),
          active: true,
        ),
        tool(
          Icons.undo,
          'Undo',
          undo.isEmpty ? null : () => history(undo, redo),
        ),
      ];
    }
    if (crop && p != null) {
      return [
        tool(
          Icons.check,
          'Done',
          () => setState(() => crop = false),
          active: true,
        ),
        const Text('Pinch and drag inside the frame'),
      ];
    }
    if (p == null) {
      return [
        tool(
          Icons.add_photo_alternate_outlined,
          'Media',
          () => pick(fill: doc.layers.any((l) => l.kind == 'slot')),
        ),
        if (doc.layers.any((l) => l.kind == 'image' && !l.locked))
          tool(Icons.auto_fix_high, 'Effects', () => photoEffects()),
        tool(Icons.grid_view, 'Grid', grids),
        tool(Icons.title, 'Text', text),
        tool(Icons.auto_awesome, 'Stickers', () => designs(false)),
        tool(Icons.photo_size_select_large, 'Frames', () => designs(true)),
        tool(Icons.palette_outlined, 'Canvas', () => colors(background: true)),
        tool(Icons.gesture, 'Draw', () => setState(() => ink = true)),
        tool(Icons.layers_outlined, 'Layers', layers),
      ];
    }
    if (p.locked) {
      return [
        tool(Icons.lock_open, 'Unlock', () => change(p.set(locked: false))),
      ];
    }
    return [
      tool(
        Icons.check,
        'Done',
        () => setState(() => selected = null),
        active: true,
      ),
      if (p.kind == 'image')
        tool(
          Icons.auto_fix_high,
          'Effects',
          () => photoEffects(index: selected),
        ),
      if (['image', 'video', 'slot'].contains(p.kind))
        tool(
          Icons.photo_library_outlined,
          p.kind == 'slot' ? 'Fill' : 'Replace',
          () => pick(replace: true),
        ),
      if (p.kind == 'slot')
        tool(Icons.collections, 'Fill all', () => pick(fill: true)),
      if (p.kind == 'text') ...[
        tool(Icons.edit, 'Text', () => text(p)),
        tool(Icons.font_download_outlined, 'Font', () async {
          final i = await choose(
            'Typefaces',
            fonts.length,
            (n) => Text(
              fonts[n],
              style: StudioType.body.copyWith(fontFamily: fonts[n]),
            ),
            cols: 2,
          );
          if (i != null) change(p.set(font: fonts[i]));
        }),
      ],
      if (p.kind == 'image') ...[
        if (aiModeEnabled)
          tool(
            Icons.auto_fix_high,
            'Generate edit',
            () => _editImage(selected!),
          ),
        tool(Icons.crop, 'Crop', () => setState(() => crop = true)),
        tool(
          Icons.color_lens_outlined,
          'Hair Color',
          () => run(() async {
            final tinted = await colorHair(context, pool, p);
            if (mounted && tinted != null) change(tinted);
          }),
        ),
        tool(
          Icons.content_cut,
          'Cutout',
          () => run(() async {
            final cut = await refine(context, pool, p);
            if (mounted && cut != null) change(cut);
          }),
        ),
        tool(
          Icons.auto_awesome,
          'Online AI',
          () => run(() async {
            final result = await remoteEffect(context, pool, p);
            if (result != null && mounted) change(result);
          }),
        ),
        tool(
          Icons.circle_outlined,
          'Mask',
          () => change(p.set(shape: p.shape == 'circle' ? '' : 'circle')),
        ),
      ],
      if (p.path.isNotEmpty)
        tool(
          Icons.fit_screen,
          p.fit ? 'Fill' : 'Fit',
          () => change(p.set(fit: !p.fit, zoom: 1, dx: 0, dy: 0)),
        )
      else
        tool(Icons.palette, 'Color', colors),
      tool(Icons.tune, p.kind == 'video' ? 'Trim' : 'Adjust', () => adjust(p)),
      tool(
        Icons.copy,
        'Copy',
        () => add(p.set(x: p.x + 35, y: p.y + 35, group: '')),
      ),
      tool(Icons.flip_to_front, 'Front', () {
        final items = doc.layers.toList()
          ..removeAt(selected!)
          ..add(p);
        commit(doc.edit(layers: items), select: items.length - 1);
      }),
      tool(Icons.flip_to_back, 'Back', () {
        final items = doc.layers.toList()
          ..removeAt(selected!)
          ..insert(0, p);
        commit(doc.edit(layers: items), select: 0);
      }),
      tool(Icons.layers, 'Layers', layers),
      tool(
        Icons.delete_outline,
        'Delete',
        () =>
            commit(doc.edit(layers: doc.layers.toList()..removeAt(selected!))),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (closing) {
      return const PopScope(
        canPop: false,
        child: Scaffold(body: Center(child: Text('Saving draft…'))),
      );
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, result) {
        if (!done) leave();
      },
      child: AbsorbPointer(
        absorbing: busy,
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: 'Save and close',
              onPressed: leave,
              icon: const Icon(Icons.arrow_back),
            ),
            titleSpacing: 0,
            title: Text(
              doc.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: StudioType.body,
            ),
            actions: [
              if (MediaQuery.sizeOf(context).width >= 500) ...[
                IconButton(
                  tooltip: 'Undo',
                  onPressed: undo.isEmpty ? null : () => history(undo, redo),
                  icon: const Icon(Icons.undo),
                ),
                IconButton(
                  tooltip: 'Redo',
                  onPressed: redo.isEmpty ? null : () => history(redo, undo),
                  icon: const Icon(Icons.redo),
                ),
              ],
              FilledButton(
                onPressed: () => preview(export: true),
                child: const Text('Export'),
              ),
              IconButton(
                tooltip: 'Project',
                onPressed: more,
                icon: const Icon(Icons.more_horiz),
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (error != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                SizedBox(
                  height: 2,
                  child: busy ? const StudioProgress() : null,
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton.icon(
                      onPressed: layers,
                      icon: const Icon(Icons.layers_outlined),
                      label: Text('${doc.layers.length}'),
                    ),
                    if (MediaQuery.sizeOf(context).width < 500)
                      IconButton(
                        tooltip: 'Undo',
                        onPressed: undo.isEmpty
                            ? null
                            : () => history(undo, redo),
                        icon: const Icon(Icons.undo),
                      ),
                    Expanded(
                      child: TextButton(
                        onPressed: () => jump(page),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${(zoom * 100).round()}%  ·  ${doc.ratio}',
                          ),
                        ),
                      ),
                    ),
                    if (MediaQuery.sizeOf(context).width < 500)
                      IconButton(
                        tooltip: 'Redo',
                        onPressed: redo.isEmpty
                            ? null
                            : () => history(redo, undo),
                        icon: const Icon(Icons.redo),
                      ),
                    if (MediaQuery.sizeOf(context).width < 370 ||
                        MediaQuery.textScalerOf(context).scale(13) > 18)
                      IconButton(
                        tooltip: 'Preview',
                        onPressed: preview,
                        icon: const Icon(Icons.play_circle_outline),
                      )
                    else
                      TextButton.icon(
                        onPressed: preview,
                        icon: const Icon(Icons.play_circle_outline),
                        label: const Text('Preview'),
                      ),
                  ],
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (ctx, constraints) {
                      final newSize = constraints.biggest;
                      if (area != newSize) {
                        area = newSize;
                        camera = Offset.zero;
                      }
                      unit =
                          math
                              .min(
                                (area.width - 48) / 1080,
                                (area.height - 30) / doc.height,
                              )
                              .clamp(.01, 3) *
                          zoom;
                      if (camera == Offset.zero) {
                        camera = Offset(
                          (area.width - 1080 * unit) / 2 - page * 1080 * unit,
                          (area.height - doc.height * unit) / 2,
                        );
                      }
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) {
                          if (ink) return;
                          final pt = local(d.localPosition);
                          setState(() {
                            selected = hit(pt);
                            crop = false;
                            page = (pt.dx / 1080).floor().clamp(
                              0,
                              doc.slides - 1,
                            );
                          });
                        },
                        onDoubleTapDown: (d) {
                          final index = hit(local(d.localPosition));
                          if (index == null) return;
                          setState(() => selected = index);
                          if (current!.kind == 'image') {
                            setState(() => crop = true);
                          }
                          if (current!.kind == 'slot') pick(replace: true);
                          if (current!.kind == 'text') text(current);
                        },
                        onScaleStart: begin,
                        onScaleUpdate: move,
                        onScaleEnd: end,
                        child: Stack(
                          clipBehavior: Clip.hardEdge,
                          children: [
                            Positioned(
                              left: camera.dx,
                              top: camera.dy,
                              width: doc.width * unit,
                              height: doc.height * unit,
                              child: CustomPaint(
                                painter: Art(
                                  doc,
                                  guide: true,
                                  images: pool.images,
                                  selection: current,
                                  stroke: stroke,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 16,
                  ),
                  child: Text(
                    ink
                        ? 'Draw on the canvas'
                        : current == null
                        ? 'Pinch to zoom  ·  Tap a layer to edit'
                        : 'Drag to move  ·  Pinch to scale  ·  Twist to rotate',
                    style: StudioType.label.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 64,
                        child: ReorderableListView.builder(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          proxyDecorator: (card, _, animation) =>
                              liftDraggedSlide(context, card, animation),
                          itemCount: doc.slides,
                          onReorderItem: (a, b) {
                            commit(doc.moveSlide(a, b));
                            jump(b);
                          },
                          itemBuilder: (_, i) => Semantics(
                            key: ValueKey(i),
                            selected: page == i,
                            label: 'Slide ${i + 1}',
                            button: true,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => jump(i),
                              child: AnimatedContainer(
                                duration: motionDuration(context, 160),
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    width: 2,
                                    color: i == page
                                        ? Theme.of(context).colorScheme.primary
                                        : Theme.of(
                                            context,
                                          ).colorScheme.outlineVariant,
                                  ),
                                ),
                                child: SlideThumb(
                                  doc,
                                  slide: i,
                                  images: pool.images,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Add slide',
                      icon: const Icon(Icons.add),
                      onPressed: doc.slides == 20
                          ? null
                          : () {
                              commit(doc.edit(slides: doc.slides + 1));
                              jump(doc.slides - 1);
                            },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  child: SizedBox(
                    width: double.infinity,
                    child: StudioEntrance(
                      key: ValueKey((current?.kind, ink, crop)),
                      child: rail(controls()),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
