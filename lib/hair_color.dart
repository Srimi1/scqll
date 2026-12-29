import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'export.dart';
import 'media.dart';
import 'scene.dart';

/// The selection and recoloring stay on device. Only Apply creates an asset.
Future<Piece?> colorHair(
  BuildContext context,
  MediaPool pool,
  Piece source,
) async {
  await pool.ensure(source);
  if (!context.mounted || pool.closed) return null;
  final edit = await Navigator.push<_Tint>(
    context,
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _HairEditor(pool.images[source.path]!),
    ),
  );
  if (edit == null || !context.mounted || pool.closed) return null;

  final created = <String>[];
  Future<String> recolor(String path) async {
    final original = await decode(pool.file(path), 2160);
    try {
      final key = '${uniqueName()}.png';
      created.add(key);
      final recorder = ui.PictureRecorder();
      _HairPainter(original, edit).paint(
        Canvas(recorder),
        Size(original.width.toDouble(), original.height.toDouble()),
      );
      final picture = recorder.endRecording();
      try {
        await writeImage(
          await picture.toImage(original.width, original.height),
          pool.file(key),
        );
        return key;
      } finally {
        picture.dispose();
      }
    } finally {
      original.dispose();
    }
  }

  var applied = false;
  try {
    final key = await recolor(source.path);
    final paper = source.photoStyle.paper;
    final subject = paper.subject.isEmpty ? '' : await recolor(paper.subject);
    final colored = source.set(
      path: key,
      photoStyle: source.photoStyle.copyWith(
        paper: paper.edit({'subject': subject}),
      ),
    );
    await pool.ensure(colored);
    if (!context.mounted || pool.closed) return null;
    applied = true;
    return colored;
  } finally {
    if (!applied) {
      for (final key in created) {
        await pool.removeAsset(key);
      }
    }
  }
}

const _shades = {
  'Auburn': Color(0xffb04428),
  'Honey': Color(0xffdea448),
  'Rose': Color(0xffd14e84),
  'Plum': Color(0xff823eaa),
  'Ocean': Color(0xff286fac),
  'Silver': Color(0xffb8bcc5),
};

// Paths and diameters are in fractions of the image width on both axes.
typedef _Stroke = ({Path path, double diameter, bool erase});
typedef _Tint = ({List<_Stroke> strokes, Color color, double strength});

class _HairEditor extends StatefulWidget {
  const _HairEditor(this.image);
  final ui.Image image;

  @override
  State<_HairEditor> createState() => _HairEditorState();
}

class _HairEditorState extends State<_HairEditor> {
  final _strokes = <_Stroke>[];
  Color _color = _shades.values.first;
  double _diameter = 30, _strength = .75;
  bool _erase = false;
  int? _pointer;
  Offset? _cursor;

  _Tint get _edit => (strokes: _strokes, color: _color, strength: _strength);

  void _finish(PointerEvent e) {
    if (e.pointer != _pointer) return;
    setState(() {
      _pointer = null;
      _cursor = null;
    });
  }

  Widget _canvas() => Center(
    child: AspectRatio(
      aspectRatio: widget.image.width / widget.image.height,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          return Listener(
            key: const ValueKey('hair-color-canvas'),
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              if (_pointer != null || width <= 0) return;
              final p = e.localPosition / width;
              setState(() {
                _pointer = e.pointer;
                _cursor = e.localPosition;
                // A round-capped zero-length line also paints a single tap.
                _strokes.add((
                  path: Path()
                    ..moveTo(p.dx, p.dy)
                    ..lineTo(p.dx, p.dy),
                  diameter: _diameter / width,
                  erase: _erase,
                ));
              });
            },
            onPointerMove: (e) {
              if (_pointer != e.pointer || width <= 0) return;
              final p = e.localPosition / width;
              setState(() {
                _cursor = e.localPosition;
                _strokes.last.path.lineTo(p.dx, p.dy);
              });
            },
            onPointerCancel: _finish,
            onPointerUp: _finish,
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              child: CustomPaint(
                painter: _HairPainter(widget.image, _edit),
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    if (_cursor case final point?)
                      Positioned(
                        left: point.dx - _diameter / 2,
                        top: point.dy - _diameter / 2,
                        width: _diameter,
                        height: _diameter,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );

  Widget _controls() => SingleChildScrollView(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Brush over the hair to select it manually.'),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final shade in _shades.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: ChoiceChip(
                    avatar: CircleAvatar(backgroundColor: shade.value),
                    selected: _color == shade.value,
                    showCheckmark: false,
                    label: Text(shade.key),
                    onSelected: (_) => setState(() => _color = shade.value),
                  ),
                ),
            ],
          ),
        ),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Paint')),
            ButtonSegment(value: true, label: Text('Erase')),
          ],
          selected: {_erase},
          onSelectionChanged: (v) => setState(() => _erase = v.first),
        ),
        Row(
          children: [
            const SizedBox(width: 74, child: Text('Brush')),
            Expanded(
              child: Slider(
                min: 4,
                max: 96,
                value: _diameter,
                onChanged: (v) => setState(() => _diameter = v),
              ),
            ),
            Text('${_diameter.round()}'),
          ],
        ),
        Row(
          children: [
            const SizedBox(width: 74, child: Text('Strength')),
            Expanded(
              child: Slider(
                value: _strength,
                onChanged: (v) => setState(() => _strength = v),
              ),
            ),
            Text('${(_strength * 100).round()}%'),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final idle = _pointer == null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hair color'),
        actions: [
          IconButton(
            tooltip: 'Undo stroke',
            icon: const Icon(Icons.undo),
            onPressed: idle && _strokes.isNotEmpty
                ? () => setState(_strokes.removeLast)
                : null,
          ),
          TextButton(
            onPressed: idle && _strength > 0 && _strokes.any((s) => !s.erase)
                ? () => Navigator.pop(context, _edit)
                : null,
            child: const Text('Apply'),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth > box.maxHeight && box.maxWidth >= 560) {
              return Row(
                children: [
                  Expanded(child: _canvas()),
                  SizedBox(width: 280, child: _controls()),
                ],
              );
            }
            return Column(
              children: [
                Expanded(child: _canvas()),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: box.maxHeight * .55),
                  child: _controls(),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _HairPainter extends CustomPainter {
  const _HairPainter(this.image, this.edit);
  final ui.Image image;
  final _Tint edit;

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final dest = Offset.zero & size;
    final photo = Paint()..filterQuality = FilterQuality.medium;
    if (edit.strokes.isEmpty || edit.strength == 0) {
      canvas.drawImageRect(image, src, dest, photo);
      return;
    }

    // Blend against opaque RGB for consistent tint on translucent hair.
    // Reapply source alpha once, so a cutout never grows an opaque halo.
    canvas.saveLayer(dest, Paint());
    photo.colorFilter = const ColorFilter.matrix([
      1,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      0,
      0,
      255,
    ]);
    canvas.drawImageRect(image, src, dest, photo);
    canvas.saveLayer(
      dest,
      Paint()
        ..blendMode = BlendMode.color
        ..color = Colors.white.withValues(alpha: edit.strength),
    );
    canvas.scale(size.width);
    final brush = Paint()
      ..color = edit.color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final stroke in edit.strokes) {
      brush
        ..blendMode = stroke.erase ? BlendMode.clear : BlendMode.srcOver
        ..strokeWidth = stroke.diameter;
      canvas.drawPath(stroke.path, brush);
    }
    canvas.restore();
    photo
      ..colorFilter = null
      ..blendMode = BlendMode.dstIn;
    canvas.drawImageRect(image, src, dest, photo);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HairPainter oldDelegate) => true;
}
