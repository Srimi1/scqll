import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'export.dart';
import 'media.dart';
import 'scene.dart';

typedef Dab = ({Offset point, double radius, bool restore});

class Refine extends StatefulWidget {
  final MediaPool pool;
  final Piece original, cut;
  const Refine(this.pool, this.original, this.cut, {super.key});
  @override
  State<Refine> createState() => _Refine();
}

class _Refine extends State<Refine> {
  bool restore = true;
  double radius = 18;
  final strokes = <List<Dab>>[];
  void dab(Offset point, Size size) {
    setState(
      () => strokes.last.add((
        point: point / size.width,
        radius: radius / size.width,
        restore: restore,
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.pool.images[widget.original.path]!;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Refine cutout'),
        actions: [
          IconButton(
            onPressed: strokes.isEmpty
                ? null
                : () => setState(strokes.removeLast),
            icon: const Icon(Icons.undo),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, strokes.expand((s) => s).toList()),
            child: const Text('Apply'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: image.width / image.height,
                  child: LayoutBuilder(
                    builder: (_, box) => GestureDetector(
                      onPanDown: (d) {
                        strokes.add([]);
                        dab(d.localPosition, box.biggest);
                      },
                      onPanUpdate: (d) => dab(d.localPosition, box.biggest),
                      child: ColoredBox(
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHigh,
                        child: CustomPaint(
                          painter: _Matte(
                            image,
                            widget.pool.images[widget.cut.path]!,
                            strokes.expand((s) => s),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Restore')),
                ButtonSegment(value: false, label: Text('Erase')),
              ],
              selected: {restore},
              onSelectionChanged: (v) => setState(() => restore = v.first),
            ),
            Slider(
              value: radius,
              min: 4,
              max: 64,
              onChanged: (v) => setState(() => radius = v),
            ),
          ],
        ),
      ),
    );
  }
}

class _Matte extends CustomPainter {
  final ui.Image original, cut;
  final Iterable<Dab> strokes;
  _Matte(this.original, this.cut, this.strokes);
  @override
  void paint(Canvas c, Size size) {
    final dest = Offset.zero & size;
    c.saveLayer(dest, Paint());
    void paint(ui.Image image) => c.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      dest,
      Paint()..blendMode = BlendMode.src,
    );
    paint(cut);
    for (final dab in strokes) {
      final circle = Rect.fromCircle(
        center: dab.point * size.width,
        radius: dab.radius * size.width,
      );
      if (dab.restore) {
        c.save();
        c.clipPath(Path()..addOval(circle));
        paint(original);
        c.restore();
      } else {
        c.drawOval(circle, Paint()..blendMode = BlendMode.clear);
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_Matte old) => true;
}

Future<Piece?> refine(BuildContext context, MediaPool pool, Piece p) async {
  final cut = await pool.cutout(p);
  bool retainCut = false;
  try {
    if (!context.mounted) return null;
    final route = MaterialPageRoute<List<Dab>>(
      builder: (_) => Refine(pool, p, cut),
    );
    final strokes = await Navigator.push(context, route);
    // Keep the mask alive until the route stops painting during dismissal.
    await route.completed;
    if (strokes == null || !context.mounted) return null;
    if (strokes.isEmpty) {
      retainCut = true;
      return cut;
    }
    final original = await decode(pool.file(p.path), 2160);
    try {
      final mask = await decode(pool.file(cut.path), 2160);
      try {
        final recorder = ui.PictureRecorder();
        _Matte(original, mask, strokes).paint(
          Canvas(recorder),
          Size(original.width.toDouble(), original.height.toDouble()),
        );
        final picture = recorder.endRecording();
        try {
          final result = await picture.toImage(original.width, original.height);
          final key = '${uniqueName()}.png';
          try {
            await writeImage(result, pool.file(key));
            final updated = cut.set(path: key);
            await pool.ensure(updated);
            return updated;
          } catch (_) {
            await pool.removeAsset(key);
            rethrow;
          }
        } finally {
          picture.dispose();
        }
      } finally {
        mask.dispose();
      }
    } finally {
      original.dispose();
    }
  } finally {
    if (!retainCut) await pool.discard(cut);
  }
}
