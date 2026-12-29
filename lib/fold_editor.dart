import 'dart:io';
import 'package:share_plus/share_plus.dart' show SharePlus, ShareParams;
import 'handoff.dart';
import 'collections.dart';
import 'paper_studio.dart';
import 'effects_editor.dart';
import 'dart:typed_data';
import 'personal_style.dart';
import 'photo_insights.dart';
import 'story_tools.dart';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'drafts.dart';
import 'editor.dart';
import 'editor_motion.dart';
import 'motion.dart' show motionDuration, StudioEntrance;
import 'escape_mark.dart';
import 'export.dart';
import 'fold.dart';
import 'media.dart';
import 'preview.dart';
import 'scene.dart';
import 'studio_layout.dart';
import 'ui.dart';

class FoldEditor extends StatefulWidget {
  final Project project;
  final Drafts drafts;
  final List<XFile>? files;
  final ui.Image? sample;
  const FoldEditor(
    this.project,
    this.drafts, {
    super.key,
    this.files,
    this.sample,
  });
  @override
  State<FoldEditor> createState() => _FoldEditor();
}

class _FoldEditor extends State<FoldEditor> {
  late Project doc = widget.project;
  late final pool = MediaPool(widget.drafts.folder(doc.id));
  final aspects = <String, double>{};
  final undo = <Project>[], redo = <Project>[];
  Project? _lengthBeforeDrag;
  final strip = ScrollController();
  Future<void> pending = Future.value();
  String? selected, pairStart, error;
  bool loading = true, savingFailed = false, closing = false, copying = false;
  FoldSettings get rules => doc.fold!;
  Duration get motion =>
      studioMotion(context) ? const Duration(milliseconds: 230) : Duration.zero;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    strip.dispose();
    pool.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final fresh = doc.fold == null;
    final drafts = widget.drafts;
    final atlas = widget.sample;
    final files = widget.files;
    Directory? staged;
    try {
      if (fresh) {
        final n = atlas == null ? (files?.length ?? 0) : 12;
        if (n < 2 || n > 30) {
          throw const FormatException('Magic Fold needs 2–30 photos.');
        }
        if (await pool.dir.exists()) {
          if (await drafts.contains(doc.id)) {
            throw StateError('Draft already exists');
          }
          // A previous import may have been interrupted before committing.
          await pool.dir.delete(recursive: true);
        }
        final parent = await pool.dir.parent.create(recursive: true);
        staged = await parent.createTemp('.fold-import-${doc.id}-');
        final paths = <String>[];
        for (int i = 0; i < n; i++) {
          if (!mounted) return;
          final id = 'photo-$i.photo';
          final photo = File('${staged.path}/$id');
          if (atlas == null) {
            await files![i].saveTo(photo.path);
          } else {
            final w = atlas.width ~/ 4, h = atlas.height ~/ 3;
            final recorder = ui.PictureRecorder();
            final canvas = Canvas(recorder);
            canvas.drawImageRect(
              atlas,
              Rect.fromLTWH(
                (i % 4 * w).toDouble(),
                (i ~/ 4 * h).toDouble(),
                w.toDouble(),
                h.toDouble(),
              ).deflate(2),
              Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
              Paint(),
            );
            final pic = recorder.endRecording();
            final image = await pic.toImage(w, h);
            pic.dispose();
            try {
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await photo.writeAsBytes(bytes!.buffer.asUint8List());
            } finally {
              image.dispose();
            }
          }
          paths.add(id);
        }
        doc = doc.edit(
          fold: FoldSettings(order: paths, locked: true),
          bg: 0xff101010,
        );
      }
      for (final id in rules.order) {
        final file = staged == null
            ? pool.file(id)
            : File('${staged.path}/$id');
        final image = await decode(file, 480);
        if (!mounted) {
          image.dispose();
          return;
        }
        pool.images[id] = image;
        aspects[id] = image.width / image.height;
      }
      if (staged != null) {
        doc = compose(doc, rules, aspects);
        staged = await staged.rename(pool.dir.path);
        await drafts.finishPickedDraft(doc);
        staged = null;
      } else {
        for (final p in doc.layers) {
          await pool.ensure(p);
        }
      }
      if (mounted) {
        setState(() {
          loading = false;
          selected = rules.order.first;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          error = fresh
              ? 'Could not import photos. Check file access and free space.'
              : 'Photo unavailable. Your draft has been kept.';
        });
      }
    } finally {
      if (staged != null) {
        try {
          await staged.delete(recursive: true);
        } on FileSystemException {
          // A failed cleanup must not disable navigation.
        }
      }
    }
  }

  void save() {
    final current = doc;
    pending = pending.then((_) async {
      try {
        await widget.drafts.save(current);
        if (mounted && savingFailed) setState(() => savingFailed = false);
      } catch (_) {
        if (mounted) setState(() => savingFailed = true);
      }
    });
  }

  Future<void> leave() async {
    if (loading || closing || copying) return;
    _finishSlideDrag();
    setState(() => closing = true);
    if (error == null) {
      if (savingFailed) save();
      await pending;
      if (!mounted) return;
      if (savingFailed &&
          !await confirm(
            context,
            'Draft save failed',
            'Leave without saving recent changes?',
          )) {
        if (mounted) setState(() => closing = false);
        return;
      }
      try {
        final cover = pool.file('cover.png');
        await writeImage(await render(doc, pool.images, 0, 240), cover);
        await FileImage(cover).evict();
      } catch (_) {
        /* The saved project remains usable without a thumbnail. */
      }
    }
    if (mounted) Navigator.pop(context);
  }

  void showSelected() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !strip.hasClients || selected == null) return;
      final slide = doc.layers
          .firstWhere((p) => p.path == selected)
          .home(doc.slides);
      final pos = strip.position;
      final width = (pos.maxScrollExtent + pos.viewportDimension) / doc.slides;
      final target = ((slide + .5) * width - pos.viewportDimension / 2)
          .clamp(0.0, pos.maxScrollExtent)
          .toDouble();
      if (motion == Duration.zero) {
        strip.jumpTo(target);
      } else {
        strip.animateTo(target, duration: motion, curve: Curves.easeOut);
      }
    });
  }

  void _recordUndo(Project previous) {
    undo.add(previous);
    if (undo.length > 80) undo.removeAt(0);
    redo.clear();
  }

  void update(Project next, {bool record = true}) {
    _finishSlideDrag();
    if (record) _recordUndo(doc);
    setState(() {
      doc = next;
      pairStart = null;
    });
    save();
    showSelected();
  }

  void _previewSlideCount(int count) {
    if (doc.slides == count) return;
    final next = compose(doc.edit(slides: count), rules, aspects);
    if (_lengthBeforeDrag == null) {
      update(next);
      return;
    }
    setState(() {
      doc = next;
      pairStart = null;
    });
    showSelected();
  }

  void _finishSlideDrag() {
    final before = _lengthBeforeDrag;
    _lengthBeforeDrag = null;
    if (before == null) return;
    if (doc.slides == before.slides) {
      setState(() => doc = before);
      return;
    }
    setState(() => _recordUndo(before));
    save();
  }

  void reflow({FoldSettings? settings, int? slides, String? ratio, int? bg}) {
    update(
      compose(
        doc.edit(slides: slides, ratio: ratio, bg: bg),
        settings ?? rules,
        aspects,
      ),
    );
  }

  void choose(String id) {
    if (pairStart != null) {
      if (pairStart == id) {
        setState(() => pairStart = null);
        return;
      }
      if (rules.partner(id) != null || rules.cover == id) {
        message(context, 'Choose an unpaired photo outside the locked cover.');
        return;
      }
      reflow(settings: rules.pair(pairStart!, id));
    } else {
      setState(() => selected = id);
      showSelected();
    }
  }

  Future<void> copy({
    required bool freeform,
    Project? prepared,
    Set<String>? initial,
  }) async {
    var source = prepared ?? doc;
    String? name;
    if (prepared != null) {
      name = prepared.name;
    } else if (freeform) {
      if (!await confirm(
        context,
        'Open a freeform copy?',
        'Add text, effects and video in a separate draft. Your Magic Fold stays editable.',
      )) {
        return;
      }
    } else {
      final keep = await selectPhotos(
        context,
        rules.order,
        pool.images,
        initial: initial,
      );
      if (keep == null || !mounted) return;
      source = compose(doc, subset(rules, keep), aspects);
      // Slide labels may describe people or places excluded from this cut.
      if (keep.length < rules.order.length &&
          doc.canvasPaper.scraps.isNotEmpty) {
        if (!await confirm(
              context,
              'Leave slide stickers behind?',
              'This cut omits some photos. Only stickers attached to retained photos will be copied.',
            ) ||
            !mounted) {
          return;
        }
        source = source.edit(canvasPaper: doc.canvasPaper.attach([]));
      }
      name = await prompt(
        context,
        'Name alternate cut',
        value: '${doc.name} · Copy',
        limit: 70,
      );
      if (name == null) return;
    }
    if (!mounted) return;
    setState(() => copying = true);
    try {
      await pending;
      final copy = await widget.drafts.copyPhotos(
        source,
        freeform: freeform,
        name: name,
      );
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => freeform
              ? Editor(copy, widget.drafts)
              : FoldEditor(copy, widget.drafts),
        ),
      );
    } catch (_) {
      if (mounted) {
        message(context, 'Could not create a copy. Check available space.');
      }
    } finally {
      if (mounted) setState(() => copying = false);
    }
  }

  Future<void> focus(String id) async {
    final image = pool.images[id]!;
    Rect? safe = rules.focus[id];
    Offset? start;
    final apply = await sheet<bool>(context, 'Protect focus', [
      const Text(
        'Drag a box around what must stay visible, or tap to mark a detail.',
      ),
      const SizedBox(height: 12),
      StatefulBuilder(
        builder: (ctx, refresh) => Column(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * .48,
              ),
              child: AspectRatio(
                aspectRatio: aspects[id]!,
                child: LayoutBuilder(
                  builder: (ctx, box) {
                    Offset point(Offset p) => Offset(
                      (p.dx / box.maxWidth).clamp(0, 1),
                      (p.dy / box.maxHeight).clamp(0, 1),
                    );
                    return GestureDetector(
                      onPanStart: (e) => start = point(e.localPosition),
                      onPanUpdate: (e) {
                        final rect = Rect.fromPoints(
                          start!,
                          point(e.localPosition),
                        );
                        if (!rect.isEmpty) refresh(() => safe = rect);
                      },
                      onTapUp: (e) => refresh(
                        () => safe = Rect.fromCircle(
                          center: point(e.localPosition),
                          radius: .13,
                        ).intersect(const Rect.fromLTWH(0, 0, 1, 1)),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          RawImage(image: image, fit: BoxFit.fill),
                          if (safe != null)
                            Positioned.fromRect(
                              rect: Rect.fromLTWH(
                                safe!.left * box.maxWidth,
                                safe!.top * box.maxHeight,
                                safe!.width * box.maxWidth,
                                safe!.height * box.maxHeight,
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: .2),
                                  border: Border.all(color: accent, width: 3),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            Wrap(
              children: [
                TextButton(
                  onPressed: () => refresh(() => safe = null),
                  child: const Text('Clear'),
                ),
                TextButton(
                  onPressed: () =>
                      refresh(() => safe = const Rect.fromLTWH(0, 0, 1, 1)),
                  child: const Text('Keep full photo'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Apply'),
                ),
              ],
            ),
          ],
        ),
      ),
    ]);
    if (apply != true || !mounted) return;
    final next = {...rules.focus}..remove(id);
    if (safe != null) next[id] = safe!;
    reflow(settings: rules.edit(focus: next));
  }

  Future<void> check() async {
    setState(() => pairStart = null);
    final issues = doc.layers
        .where(
          (p) => !p.fit && ((p.w / p.h / aspects[p.path]!) - 1).abs() > .02,
        )
        .toList();
    final action = await sheet<({String? photo, bool preview})>(
      context,
      'Swipe check',
      [
        Text('${doc.slides} slides · ${issues.length} cropped photos'),
        const Text(
          'Swipe across the guides to inspect each cut. Tap a crop below to protect a detail.',
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: CustomPaint(
            size: Size(180 * 1080 / doc.height * doc.slides, 180),
            painter: Art(doc, images: pool.images, guide: true),
          ),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.view_carousel_outlined),
          label: const Text('Preview slides'),
          onPressed: () => Navigator.pop(context, (photo: null, preview: true)),
        ),
        for (final p in issues)
          ListTile(
            leading: RawImage(
              image: pool.images[p.path],
              width: 48,
              height: 48,
              fit: BoxFit.contain,
            ),
            title: Text(
              'Slide ${p.home(doc.slides) + 1} · Photo ${rules.order.indexOf(p.path) + 1}',
            ),
            subtitle: Text(
              rules.focus.containsKey(p.path)
                  ? 'Focus protected'
                  : 'Review crop',
            ),
            trailing: const Icon(Icons.crop_free),
            onTap: () =>
                Navigator.pop(context, (photo: p.path, preview: false)),
          ),
      ],
    );
    if (action == null || !mounted) return;
    if (action.preview) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => Preview(doc, pool)),
      );
    } else if (action.photo case final id?) {
      setState(() {
        pairStart = null;
        selected = id;
      });
      showSelected();
      await focus(id);
    }
  }

  Widget canvas(double height) {
    final scale = height / doc.height;
    return SizedBox(
      height: height,
      child: SingleChildScrollView(
        controller: strip,
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: doc.width * scale,
          height: height,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(child: ColoredBox(color: Color(doc.bg))),
              if (!doc.canvasPaper.plain)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(painter: _Background(doc, false)),
                  ),
                ),
              for (final p in doc.layers)
                AnimatedPositioned(
                  key: ValueKey(p.path),
                  duration: motion,
                  curve: Curves.easeOutCubic,
                  left: p.x * scale,
                  top: p.y * scale,
                  width: p.w * scale,
                  height: p.h * scale,
                  child: GestureDetector(
                    onTap: () => choose(p.path),
                    child: CustomPaint(
                      painter: _Photo(
                        p,
                        pool.images[p.path]!,
                        selected == p.path,
                        pool.images[p.photoStyle.paper.subject],
                      ),
                    ),
                  ),
                ),
              if (doc.canvasPaper.scraps.isNotEmpty)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(painter: _Background(doc, true)),
                  ),
                ),
              for (int i = 1; i < doc.slides; i++)
                Positioned(
                  left: 1080 * i * scale - .5,
                  top: 0,
                  bottom: 0,
                  width: 1,
                  child: const ColoredBox(color: Colors.white54),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget thumbnails() => SizedBox(
    height: 68,
    child: ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      scrollDirection: Axis.horizontal,
      itemCount: rules.order.length,
      separatorBuilder: (_, _) => const SizedBox(width: 6),
      itemBuilder: (_, i) {
        final id = rules.order[i];
        final icon = rules.cover == id
            ? Icons.lock
            : rules.partner(id) != null
            ? Icons.link
            : rules.focus.containsKey(id)
            ? Icons.center_focus_strong
            : null;
        return Semantics(
          button: true,
          selected: id == selected,
          label: 'Photo ${i + 1}',
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => choose(id),
            child: AnimatedContainer(
              duration: motionDuration(context, 160),
              width: 58,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  width: 2,
                  color: selected == id
                      ? Theme.of(context).colorScheme.primary
                      : Colors.transparent,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RawImage(image: pool.images[id], fit: BoxFit.cover),
                    if (icon != null)
                      Align(
                        alignment: Alignment.bottomRight,
                        child: ColoredBox(
                          color: Colors.black87,
                          child: Icon(icon, size: 18, color: Colors.white),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
  Future<void> handoff() async {
    if (!await confirm(
          context,
          'Share an editable copy?',
          'Includes full original photos and any embedded metadata such as location. Recipients can import the .rollfold file from Home and send their edits back as a new copy.',
        ) ||
        !mounted) {
      return;
    }
    final box = context.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    setState(() => copying = true);
    try {
      final file = await Handoff.prepareShare(doc, pool);
      if (mounted) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: 'application/octet-stream')],
            sharePositionOrigin: origin,
          ),
        );
      }
    } on FormatException catch (e) {
      if (mounted) message(context, e.message);
    } catch (_) {
      if (mounted) {
        message(context, 'Could not share. Check storage and try again.');
      }
    } finally {
      if (mounted) setState(() => copying = false);
    }
  }

  Future<void> more() async {
    setState(() => pairStart = null);
    final result = await sheet<({String? action, String? photo})>(
      context,
      'Story tools',
      [
        MomentPhotoFan(
          photos: [for (final id in rules.order) pool.images[id]],
          selected: rules.order.indexOf(selected ?? ''),
          onPhoto: (index) =>
              Navigator.pop(context, (action: null, photo: rules.order[index])),
        ),
        for (final entry in const [
          ('Share editable copy', Icons.ios_share),
          ('Alternate cut', Icons.copy),
          ('Swipe reveal', Icons.compare),
          ('Memory map', Icons.route_outlined),
          ('Personal styles', Icons.palette_outlined),
          ('Similar photos', Icons.filter_none),
          ('Group by moment', Icons.history),
          ('Rename', Icons.drive_file_rename_outline),
        ])
          ListTile(
            leading: Icon(entry.$2),
            title: Text(entry.$1),
            onTap: () =>
                Navigator.pop(context, (action: entry.$1, photo: null)),
          ),
      ],
    );
    if (!mounted || result == null) return;
    if (result.photo case final photo?) {
      choose(photo);
      return;
    }
    final action = result.action;
    if (action == null) return;
    switch (action) {
      case 'Share editable copy':
        await handoff();
      case 'Alternate cut':
        await copy(freeform: false);
      case 'Swipe reveal':
        final pair = await revealCopy(context, doc, pool.images);
        if (pair != null && mounted) await copy(freeform: true, prepared: pair);
      case 'Memory map':
        final route = await routeCopy(context, doc);
        if (route != null && mounted) {
          await copy(freeform: true, prepared: route);
        }
      case 'Rename':
        final name = await prompt(
          context,
          'Story name',
          value: doc.name,
          limit: 70,
        );
        if (name != null && mounted) update(doc.edit(name: name));
      default:
        await insights(action);
    }
  }

  Future<void> insights(String action) async {
    setState(() => copying = true);
    try {
      if (action == 'Group by moment') {
        final times = <String, DateTime>{};
        for (final id in rules.order) {
          final stamp = await captureTime(pool.file(id));
          if (stamp != null) times[id] = stamp;
        }
        if (!mounted) return;
        if (times.length < 2) {
          message(context, 'Need at least two JPEGs with capture dates.');
          return;
        }
        final groups = moments(rules, times);
        final apply = await sheet<bool>(context, 'Group by moment', [
          const Text(
            'A gap over 90 minutes starts a new moment. Undated photos go last. Cover and pairs stay together.',
          ),
          for (final group in groups) ...[
            Text(
              group
                      .map((id) => times[id])
                      .nonNulls
                      .firstOrNull
                      ?.toString()
                      .substring(0, 16) ??
                  'Undated',
            ),
            rail([
              for (final id in group)
                RawImage(
                  image: pool.images[id],
                  fit: BoxFit.cover,
                  width: 60,
                  height: 60,
                ),
            ]),
          ],
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Use this order'),
          ),
        ]);
        if (mounted && apply == true) {
          reflow(
            settings: rules.edit(
              order: [
                if (rules.locked) rules.order.first,
                ...groups.expand((g) => g),
              ],
            ),
          );
        }
        return;
      }
      final samples = <String, Uint8List>{};
      for (final id in rules.order) {
        samples[id] = await sampleImage(pool.images[id]!);
      }
      if (!mounted) return;
      if (action == 'Personal styles') {
        final result = await styleSheet(
          context,
          widget.drafts,
          doc,
          selected: selected,
          aspects: aspects,
          suggestions: samples.values.map(averageColor).take(6).toList(),
        );
        if (mounted && result != null) update(result);
      } else {
        final hits = similarPhotos(samples);
        if (hits.isEmpty) {
          message(context, 'No similar photos found.');
          return;
        }
        final review = await sheet<bool>(context, 'Possible duplicates', [
          const Text(
            'Compare these pairs. Choose what to keep in a separate cut. Your originals stay here.',
          ),
          for (final pair in hits)
            Row(
              children: [
                for (final id in [pair.$1, pair.$2])
                  Expanded(
                    child: Column(
                      children: [
                        RawImage(
                          image: pool.images[id],
                          fit: BoxFit.contain,
                          height: 130,
                        ),
                        Text('Photo ${rules.order.indexOf(id) + 1}'),
                      ],
                    ),
                  ),
              ],
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Choose photos'),
          ),
        ]);
        if (mounted && review == true) {
          await copy(freeform: false, initial: rules.order.toSet());
        }
      }
    } catch (_) {
      if (mounted) {
        message(
          context,
          'Could not load this tool. Check storage and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => copying = false);
    }
  }

  Piece get current => doc.layers.firstWhere((p) => p.path == selected);

  Future<void> packs() async {
    setState(() => copying = true);
    try {
      final dates = <String, DateTime>{};
      for (final id in rules.order) {
        final date = await captureTime(pool.file(id));
        if (date != null) dates[id] = date;
      }
      if (!mounted) return;
      final result = await chooseCollection(
        context,
        doc,
        aspects,
        pool.images,
        dates,
      );
      if (mounted && result != null) update(result);
    } finally {
      if (mounted) setState(() => copying = false);
    }
  }

  Future<void> studio(int tab) async {
    final target = current;
    String? generated;
    bool dismissed = false;
    Future<void> discard(String key) async {
      pool.images.remove(key)?.dispose();
      try {
        await pool.file(key).delete();
      } on FileSystemException {
        // Project deletion also removes unused derivatives.
      }
    }

    Future<String> separate() async {
      if (generated != null) return generated!;
      final key = (await pool.cutout(target)).path;
      generated = key;
      if (dismissed) await discard(key);
      return key;
    }

    final edit = await Navigator.push<StudioEdit>(
      context,
      MaterialPageRoute(
        builder: (_) => PaperStudio(
          project: doc,
          photo: target,
          images: pool.images,
          tab: tab,
          location: () => placeLabel(pool.file(target.path)),
          cutout: separate,
        ),
      ),
    );
    dismissed = true;
    if (generated != null && generated != edit?.paper.subject) {
      await discard(generated!);
    }
    if (!mounted || edit == null) return;
    final base = doc.edit(
      canvasPaper: edit.canvasPaper,
      layers: [
        for (final p in doc.layers)
          if (p.path == target.path || edit.all)
            p.set(
              photoStyle: p.photoStyle.copyWith(
                paper: p.path == target.path
                    ? edit.paper
                    : edit.paper.onPhoto(p.photoStyle.paper),
              ),
            )
          else
            p,
      ],
    );
    update(compose(base, rules, aspects));
  }

  Future<void> effects() async {
    final target = current;
    final edit = await Navigator.push<EffectEdit>(
      context,
      MaterialPageRoute(
        builder: (_) => EffectsEditor(
          photo: target,
          image: pool.images[target.path]!,
          subject: pool.images[target.photoStyle.paper.subject],
          multiplePhotos: true,
        ),
      ),
    );
    if (!mounted || edit == null) return;
    final base = doc.edit(
      layers: [
        for (final p in doc.layers)
          if (p.path == target.path)
            edit.photo
          else if (edit.allPhotos)
            p.set(
              exposure: edit.photo.exposure,
              photoStyle: edit.photo.photoStyle.copyWith(
                paper: edit.copyPaper
                    ? edit.photo.photoStyle.paper.onPhoto(p.photoStyle.paper)
                    : p.photoStyle.paper,
              ),
            )
          else
            p,
      ],
    );
    update(compose(base, rules, aspects));
  }

  Widget controls() {
    final options = lengths(rules);
    final id = selected!;
    final paired = rules.partner(id) != null;
    final cover = rules.cover == id;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Text('${doc.slides} slides', style: StudioType.heading),
              ),
              if (widget.sample != null)
                for (final n in [5, 8])
                  TextButton(
                    onPressed: options.contains(n)
                        ? () => reflow(slides: n)
                        : null,
                    child: Text('$n'),
                  ),
              PopupMenuButton<String>(
                tooltip: 'Aspect ratio',
                onSelected: (r) => reflow(ratio: r),
                itemBuilder: (_) => [
                  for (final r in heights.keys)
                    PopupMenuItem(value: r, child: Text(r)),
                ],
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(doc.ratio, style: StudioType.label),
                      const Icon(Icons.expand_more, size: 18),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (options.length > 1)
          Slider(
            key: const ValueKey('fold-slide-count'),
            value: options.indexOf(doc.slides).toDouble(),
            max: (options.length - 1).toDouble(),
            divisions: options.length - 1,
            semanticFormatterCallback: (v) => '${options[v.round()]} slides',
            onChangeStart: (_) => _lengthBeforeDrag = doc,
            onChanged: (v) => _previewSlideCount(options[v.round()]),
            onChangeEnd: (_) => _finishSlideDrag(),
          )
        else
          const Text('Unlock cover or unpair photos to change length.'),
        thumbnails(),
        rail([
          tool(
            Icons.layers_outlined,
            'Paper Studio',
            () => studio(0),
            active: !current.photoStyle.paper.plain,
          ),
          tool(Icons.auto_awesome_outlined, 'Effects', effects),
          tool(Icons.sticky_note_2_outlined, 'Stickers', () => studio(2)),
          tool(
            Icons.photo_size_select_actual_outlined,
            'Frames',
            () => studio(1),
          ),
          tool(Icons.content_cut, 'Cutout', () => studio(3)),
        ]),
        if (pairStart != null)
          TextButton(
            onPressed: () => setState(() => pairStart = null),
            child: const Text('Pick a second photo  ·  Cancel'),
          ),
        rail([
          tool(
            Icons.shuffle,
            'Smart shuffle',
            rules.groups.length - (rules.locked ? 1 : 0) > 1
                ? () => reflow(settings: rules.shuffle())
                : null,
          ),
          tool(
            cover ? Icons.lock_open : Icons.lock_outline,
            cover ? 'Unlock cover' : 'Lock cover',
            paired ? null : () => reflow(settings: rules.pin(id)),
            active: cover,
          ),
          tool(
            Icons.link,
            paired ? 'Unpair' : 'Keep together',
            cover
                ? null
                : () {
                    if (paired) {
                      reflow(settings: rules.unpair(id));
                    } else {
                      setState(() => pairStart = pairStart == null ? id : null);
                    }
                  },
            active: paired || pairStart != null,
          ),
          tool(
            Icons.crop_free,
            'Protect focus',
            () => focus(id),
            active: rules.focus.containsKey(id),
          ),
        ]),
        rail([
          tool(Icons.collections_outlined, 'Collections', packs),
          tool(Icons.view_carousel_outlined, 'Swipe check', check),
          tool(
            Icons.edit_outlined,
            'Freeform copy',
            () => copy(freeform: true),
          ),
          tool(Icons.more_horiz, 'More', more),
          tool(
            Icons.palette_outlined,
            'Brand kit',
            () => insights('Personal styles'),
          ),
        ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) leave();
    },
    child: Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: leave),
        titleSpacing: 0,
        title: Text(
          'Magic Fold',
          style: MediaQuery.sizeOf(context).width < 430
              ? StudioType.body
              : StudioType.heading,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: loading || error != null || closing || copying
            ? null
            : [
                IconButton(
                  tooltip: 'Undo',
                  onPressed: undo.isEmpty
                      ? null
                      : () {
                          redo.add(doc);
                          update(undo.removeLast(), record: false);
                        },
                  icon: const Icon(Icons.undo),
                ),
                IconButton(
                  tooltip: 'Redo',
                  onPressed: redo.isEmpty
                      ? null
                      : () {
                          undo.add(doc);
                          update(redo.removeLast(), record: false);
                        },
                  icon: const Icon(Icons.redo),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Preview(doc, pool, export: true),
                    ),
                  ),
                  child: const Text('Export'),
                ),
                const SizedBox(width: 8),
              ],
      ),
      body: SafeArea(
        child: loading || closing || copying
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CustomPaint(
                      size: Size.square(96),
                      painter: EscapeMarkPainter(progress: 1),
                    ),
                    const SizedBox(width: 96, child: StudioProgress()),
                  ],
                ),
              )
            : error != null
            ? Center(child: Text(error!))
            : StudioWorkspace(
                stage: Column(
                  children: [
                    if (savingFailed)
                      TextButton(
                        onPressed: save,
                        child: const Text('Save failed. Tap to retry.'),
                      ),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        '${doc.name}  ·  ${rules.order.length} photos',
                        style: StudioType.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) => Center(
                          child: canvas(
                            math.min(
                              box.maxHeight,
                              box.maxWidth * .85 * doc.height / 1080,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
                controls: StudioEntrance(child: controls()),
              ),
      ),
    ),
  );
}

class _Background extends CustomPainter {
  final Project doc;
  final bool foreground;
  _Background(this.doc, this.foreground);
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.height / doc.height);
    drawCanvasPaper(
      c,
      doc,
      Rect.fromLTWH(0, 0, doc.width, doc.height),
      foreground: foreground,
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_Background old) =>
      old.doc != doc || old.foreground != foreground;
}

class _Photo extends CustomPainter {
  final ui.Image? subject;
  final Piece photo;
  final ui.Image image;
  final bool selected;
  _Photo(this.photo, this.image, this.selected, this.subject);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / photo.w, size.height / photo.h);
    drawPiece(
      canvas,
      photo.set(x: 0, y: 0),
      image,
      subject: subject,
      preview: true,
    );
    canvas.restore();
    if (selected) {
      canvas.drawRect(
        (Offset.zero & size).deflate(1),
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_Photo old) =>
      old.photo != photo || old.image != image || old.selected != selected;
}
