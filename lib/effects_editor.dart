import 'package:flutter/foundation.dart' show mapEquals;
import 'paper_studio.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';

import 'photo_effects.dart';
import 'scene.dart';
import 'ui.dart';
import 'motion.dart';

typedef EffectEdit = ({Piece photo, bool allPhotos, bool copyPaper});

class EffectsEditor extends StatefulWidget {
  final Piece photo;
  final ui.Image image;
  final ui.Image? subject;
  final bool multiplePhotos;
  const EffectsEditor({
    super.key,
    required this.photo,
    required this.image,
    this.subject,
    required this.multiplePhotos,
  });

  @override
  State<EffectsEditor> createState() => _EffectsEditorState();
}

class _EffectsEditorState extends State<EffectsEditor> {
  late PhotoStyle style = widget.photo.photoStyle;
  late double exposure = widget.photo.exposure;
  late int filter = widget.photo.filter;
  bool before = false;
  bool allPhotos = false;

  Piece get edited =>
      widget.photo.set(photoStyle: style, exposure: exposure, filter: filter);

  PhotoStyle lookStyle(String id) => style.copyWith(look: id, strength: 1);

  PhotoStyle overlayStyle(String id) =>
      style.withOverlay(id, style.stack[id] ?? .65);
  void edit(VoidCallback action) => setState(() {
    before = false;
    action();
  });

  Widget adjustment(
    String name,
    double value,
    ValueChanged<double> change, {
    bool signed = true,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      children: [
        SizedBox(width: 99, child: Text(name)),
        Expanded(
          child: Slider(
            key: ValueKey(name),
            min: signed ? -1 : 0,
            value: value.clamp(signed ? -1 : 0, 1),
            semanticFormatterCallback: (v) => '$name ${(v * 100).round()}',
            onChanged: (v) => edit(() => change(v)),
          ),
        ),
        SizedBox(
          width: 36,
          child: Text('${(value * 100).round()}', textAlign: TextAlign.end),
        ),
      ],
    ),
  );

  Widget swatch(String label, Piece photo, bool selected, VoidCallback onTap) =>
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: SizedBox(
          width: 92,
          child: Semantics(
            selected: selected,
            button: true,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(8),
              child: Column(
                children: [
                  AnimatedContainer(
                    duration: motionDuration(context, 160),
                    height: 58,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: CustomPaint(
                      size: const Size(double.infinity, 58),
                      painter: _EffectPreview(
                        photo.set(
                          w: 720,
                          h: 480,
                          fit: false,
                          dx: 0,
                          dy: 0,
                          zoom: 1,
                        ),
                        widget.image,
                        widget.subject,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: StudioType.label.copyWith(
                      color: selected
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget options({required bool overlay}) => ListView(
    padding: const EdgeInsets.only(top: 8),
    children: [
      if (!overlay && filter != 0)
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Text('Previous filter active. Choose a look to replace it.'),
        ),
      SizedBox(
        height: 71 + MediaQuery.textScalerOf(context).scale(13) * 2.6,
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          scrollDirection: Axis.horizontal,
          children: [
            if (overlay)
              for (final item in photoOverlays)
                swatch(
                  item.name,
                  edited.set(photoStyle: overlayStyle(item.id)),
                  item.id == "none"
                      ? style.stack.isEmpty
                      : style.stack.containsKey(item.id),
                  () => edit(
                    () => style = style.stack.containsKey(item.id)
                        ? style.withOverlay(item.id, null)
                        : overlayStyle(item.id),
                  ),
                )
            else
              for (final look in photoLooks)
                swatch(
                  look.name,
                  edited.set(filter: 0, photoStyle: lookStyle(look.id)),
                  filter == 0 && style.look == look.id,
                  () => edit(() {
                    style = lookStyle(look.id);
                    filter = 0;
                  }),
                ),
          ],
        ),
      ),
      if (!overlay && style.look != 'original')
        adjustment(
          'Look strength',
          style.strength,
          (v) => style = style.copyWith(strength: v),
          signed: false,
        ),
      if (overlay) ...[
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text('Tap to stack effects. Tap again to remove.'),
        ),
        for (final item in photoOverlays.where(
          (o) => style.stack.containsKey(o.id),
        ))
          adjustment(
            '${item.name} %',
            style.stack[item.id]!,
            (v) => style = style.withOverlay(item.id, v),
            signed: false,
          ),
      ],
    ],
  );

  Widget adjustments() => ListView(
    children: [
      adjustment('Exposure', exposure, (v) => exposure = v),
      adjustment(
        'Contrast',
        style.contrast,
        (v) => style = style.copyWith(contrast: v),
      ),
      adjustment(
        'Highlights',
        style.highlights,
        (v) => style = style.copyWith(highlights: v),
      ),
      adjustment(
        'Shadows',
        style.shadows,
        (v) => style = style.copyWith(shadows: v),
      ),
      adjustment(
        'Saturation',
        style.saturation,
        (v) => style = style.copyWith(saturation: v),
      ),
      adjustment(
        'Warmth',
        style.warmth,
        (v) => style = style.copyWith(warmth: v),
      ),
      adjustment('Tint', style.tint, (v) => style = style.copyWith(tint: v)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final shown = before
        ? edited.set(filter: 0, exposure: 0, photoStyle: const PhotoStyle())
        : edited;
    return DefaultTabController(
      length: 3,
      animationDuration: motionDuration(context),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Photo effects', style: StudioType.body),
          leading: IconButton(
            tooltip: 'Cancel effects',
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.pop(context),
          ),
          actions: [
            TextButton(
              onPressed: () => edit(() {
                style = PhotoStyle(paper: style.paper);
                filter = 0;
                exposure = 0;
              }),
              child: const Text('Reset'),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                onPressed: () => Navigator.pop<EffectEdit>(context, (
                  photo: edited,
                  allPhotos: allPhotos,
                  copyPaper: !mapEquals(
                    style.paper.reusable.toJson()..remove('scraps'),
                    widget.photo.photoStyle.paper.reusable.toJson()
                      ..remove('scraps'),
                  ),
                )),
                child: const Text('Apply'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _EffectPreview(
                      shown,
                      widget.image,
                      widget.subject,
                    ),
                  ),
                ),
              ),
              rail([
                TextButton.icon(
                  icon: const Icon(Icons.layers_outlined),
                  label: const Text('Paper'),
                  onPressed: () async {
                    final result = await Navigator.push<StudioEdit>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PaperStudio(
                          photo: edited,
                          images: {
                            widget.photo.path: widget.image,
                            if (widget.subject != null)
                              style.paper.subject: widget.subject!,
                          },
                        ),
                      ),
                    );
                    if (mounted && result != null) {
                      edit(() => style = style.copyWith(paper: result.paper));
                    }
                  },
                ),
                TextButton.icon(
                  onPressed: () => setState(() => before = !before),
                  icon: const Icon(Icons.compare_outlined),
                  label: Text(before ? 'Show after' : 'Show before'),
                ),
              ]),
              TabBar(
                indicatorAnimation: studioMotion(context)
                    ? TabIndicatorAnimation.elastic
                    : TabIndicatorAnimation.linear,
                tabs: const [
                  Tab(text: 'Looks'),
                  Tab(text: 'Adjust'),
                  Tab(text: 'Overlays'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    options(overlay: false),
                    adjustments(),
                    options(overlay: true),
                  ],
                ),
              ),
              if (widget.multiplePhotos)
                SwitchListTile(
                  title: const Text('Apply to all photos'),
                  value: allPhotos,
                  onChanged: (value) => setState(() => allPhotos = value),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EffectPreview extends CustomPainter {
  final Piece photo;
  final ui.Image image;
  final ui.Image? subject;
  _EffectPreview(this.photo, this.image, this.subject);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final scale = math.min(size.width / photo.w, size.height / photo.h);
    canvas.translate(
      (size.width - photo.w * scale) / 2,
      (size.height - photo.h * scale) / 2,
    );
    canvas.scale(scale);
    drawPiece(
      canvas,
      photo.set(x: 0, y: 0, angle: 0),
      image,
      subject: subject,
      preview: true,
    );
  }

  @override
  bool shouldRepaint(_EffectPreview oldDelegate) =>
      oldDelegate.photo != photo || oldDelegate.image != image;
}
