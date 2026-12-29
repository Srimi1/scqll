import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Decorative carousel. Pointer events pass through to the controls behind it.
class StudioHeroArt extends StatefulWidget {
  const StudioHeroArt({
    super.key,
    required this.scrollProgress,
    required this.motion,
    this.photograph,
  });

  final ValueListenable<double> scrollProgress;
  final bool motion;

  /// Owned by the caller. A missing photo shows the illustrated landscape.
  final ui.Image? photograph;

  @override
  State<StudioHeroArt> createState() => _StudioHeroArtState();
}

class _StudioHeroArtState extends State<StudioHeroArt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _settle =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 160),
      )..addListener(() {
        _hover.value = Offset.lerp(
          _from,
          _target,
          Curves.easeOutCubic.transform(_settle.value),
        )!;
      });
  Offset _from = Offset.zero, _target = Offset.zero;

  void _aim(Offset target) {
    if (target == _target) return;
    _target = target;
    // Coalesce high-frequency pointer events without restarting each frame.
    if (_settle.isAnimating && target != Offset.zero) return;
    _from = _hover.value;
    _settle.forward(from: 0);
  }

  final _hover = ValueNotifier(Offset.zero);

  @override
  void dispose() {
    _settle.dispose();
    _hover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final desktop = switch (defaultTargetPlatform) {
      TargetPlatform.linux ||
      TargetPlatform.macOS ||
      TargetPlatform.windows => true,
      _ => false,
    };
    final active =
        desktop &&
        widget.motion &&
        !(MediaQuery.maybeAccessibleNavigationOf(context) ?? false) &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    final art = ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _Carousel(
              active ? widget.scrollProgress : null,
              active ? _hover : null,
              widget.photograph,
            ),
          ),
        ),
      ),
    );
    if (!active) return art;
    return MouseRegion(
      opaque: false,
      hitTestBehavior: HitTestBehavior.translucent,
      onExit: (_) => _aim(Offset.zero),
      onHover: (event) {
        if (event.kind != ui.PointerDeviceKind.mouse) return;
        final size = context.size;
        if (size == null || size.isEmpty) return;
        _aim(
          Offset(
            2 * event.localPosition.dx / size.width - 1,
            2 * event.localPosition.dy / size.height - 1,
          ),
        );
      },
      child: art,
    );
  }
}

class _Carousel extends CustomPainter {
  _Carousel(this.scroll, this.hover, this.photograph)
    : super(
        repaint: hover == null ? scroll : Listenable.merge([scroll, hover]),
      );

  final ui.Image? photograph;

  final ValueListenable<double>? scroll;
  final ValueListenable<Offset>? hover;

  @override
  bool shouldRepaint(_Carousel old) =>
      old.scroll != scroll ||
      old.hover != hover ||
      old.photograph != photograph;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final pointer = hover?.value ?? Offset.zero;
    final progress = scroll?.value.clamp(0.0, 1.0) ?? 0.0;
    // Compress the deck on narrow screens without stretching the frames.
    final spacing = (size.aspectRatio * 122 - 72).clamp(57.0, 182.0);
    // The tilted leaves flatten into a single panorama as the user scrolls.
    final fold = 1 - progress;
    final stride = ui.lerpDouble(160, spacing, fold)!;
    final scale = math.min(
      size.width / (stride * (2 - .14 * fold) + 164),
      size.height / 232,
    );
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    canvas.transform(
      (Matrix4.identity()
            ..setEntry(3, 2, -1 / 670)
            ..rotateX(.045 * fold + pointer.dy * .08)
            ..rotateY(-pointer.dx * .105))
          .storage,
    );

    for (final i in const [-1, 1, 0]) {
      canvas.save();
      final front = i == 0;
      canvas.transform(
        (Matrix4.identity()
              ..translateByDouble(
                i * stride,
                (front ? -4 : 6) * fold,
                front ? 0 : -46 * fold,
                1,
              )
              ..rotateY(i * .44 * fold)
              ..rotateZ(i * .065 * fold))
            .storage,
      );
      // Thin offset outlines describe the glass edges in perspective.
      final light = pointer.dx * .8 + pointer.dy * .2;
      for (var layer = 2; layer >= 1; layer--) {
        final edge = Offset((i * 2 - light * 2) * layer, 3.0 * layer) * fold;
        canvas.drawRRect(
          _panel.shift(edge),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = .75
            ..color = const Color(
              0xff929292,
            ).withValues(alpha: .52 * fold / layer),
        );
      }
      _glass(canvas, i, front, light + progress * .65);
      canvas.restore();
    }
    canvas.restore();
  }

  static const _frame = Rect.fromLTRB(-80, -100, 80, 100);
  static final _panel = RRect.fromRectAndRadius(
    _frame,
    const Radius.circular(13),
  );

  void _glass(Canvas canvas, int index, bool front, double tilt) {
    final brush = Paint();
    // A narrow smoked edge and a contact shadow lift the front sheet.
    if (front) {
      canvas.drawRRect(
        _panel.shift(const Offset(0, 5)),
        Paint()
          ..color = const Color(0x88000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    canvas.drawRRect(
      _panel.shift(const Offset(0, 2)),
      brush..color = const Color(0x99494949),
    );
    canvas.save();
    canvas.clipRRect(_panel);
    brush.color = const Color(0xffffffff);
    if (photograph case final image?) {
      // Crop once for the entire 12:5 strip. The same source coordinates
      // continue across both joins, even on a portrait source image.
      const strip = Size(480, 200);
      final imageSize = Size(image.width.toDouble(), image.height.toDouble());
      final crop = applyBoxFit(BoxFit.cover, imageSize, strip).source;
      final source = Alignment.center.inscribe(crop, Offset.zero & imageSize);
      final slice = Rect.fromLTWH(
        source.left + (index + 1) * source.width / 3,
        source.top,
        source.width / 3,
        source.height,
      );
      canvas.drawImageRect(image, slice, _frame, _photoPaint);
    } else {
      _landscape(canvas, index, front, brush);
    }

    // A broad grazing reflection, with a much finer polished rim.
    final x = 26 * tilt + 18 * index;
    canvas.drawRect(
      _frame,
      brush
        ..shader = ui.Gradient.linear(
          Offset(-114 + x, -64),
          Offset(114 + x, 64),
          const [
            Color(0x42ffffff),
            Color(0x10ffffff),
            Color(0x00ffffff),
            Color(0x00ffffff),
            Color(0x1affffff),
          ],
          const [0, .42, .425, .76, 1],
        ),
    );
    if (!front) {
      canvas.drawRect(
        _frame,
        brush
          ..shader = null
          ..color = const Color(0x36000000),
      );
    }
    canvas.restore();
    canvas.drawRRect(
      _panel.deflate(.6),
      brush
        ..color = const Color(0xffffffff)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = ui.Gradient.linear(
          _frame.topLeft,
          _frame.bottomRight,
          const [
            Color(0xe6ffffff),
            Color(0x44ffffff),
            Color(0x12ffffff),
            Color(0xa6ffffff),
          ],
          const [0, .31, .65, 1],
        ),
    );
  }

  static final _photoPaint = Paint()..filterQuality = FilterQuality.medium;

  void _landscape(Canvas canvas, int index, bool front, Paint brush) {
    canvas.drawRect(
      _frame,
      brush
        ..shader = ui.Gradient.linear(
          _frame.topCenter,
          _frame.bottomCenter,
          [
            Color(front ? 0xf5525252 : 0xb9414141),
            Color(front ? 0xfde1e1e1 : 0xd3bdbdbd),
            const Color(0xeb565656),
          ],
          const [0, .54, 1],
        ),
    );

    // One continuous landscape, viewed through three adjacent windows.
    canvas.save();
    canvas.translate(-index * 160.0, 0);
    if (front) {
      const sun = Offset(28, -43);
      canvas.drawCircle(
        sun,
        64,
        brush
          ..shader = ui.Gradient.radial(sun, 64, const [
            Color(0xbfffffff),
            Color(0x00ffffff),
          ]),
      );
      canvas.drawCircle(
        sun,
        15,
        brush
          ..shader = null
          ..color = const Color(0xfff9f9f9),
      );
    }
    for (final ridge in _ridges) {
      canvas.drawPath(ridge.path, brush..shader = ridge.shade);
    }
    canvas.restore();
  }
}

// Art direction comes from the silhouettes. Subdivide the ridgelines once
// with seeded detail to keep the contours identical for every repaint.
final _ridges = [
  _ridge(7, [-19, -36, -4, -28, 1, -9, -2, -32, -6], 0xff777777, 0xffdedede),
  _ridge(2, [1, -10, 8, -17, 17, 4, 15, -11, -5], 0xff515151, 0xffbcbcbc),
  _ridge(8, [13, 25, 10, 17, 36, 18, 6, 11, 29], 0xff343434, 0xff9c9c9c),
  _ridge(5, [30, 37, 26, 46, 59, 31, 22, 45, 48], 0xff212121, 0xff626262),
  _ridge(3, [74, 58, 71, 67, 37, 62, 76, 64, 37], 0xff101010, 0xff383838),
];

({Path path, ui.Shader shade}) _ridge(
  int seed,
  List<double> heights,
  int top,
  int bottom,
) {
  final random = math.Random(seed);
  final path = Path()
    ..moveTo(-240, 102)
    ..lineTo(-240, heights.first);
  void edge(double x, double width, double a, double b) {
    if (width < 1) {
      path.lineTo(x + width, b);
      return;
    }
    final mid = (a + b) / 2 + (random.nextDouble() - .5) * width * .37;
    edge(x, width / 2, a, mid);
    edge(x + width / 2, width / 2, mid, b);
  }

  for (int i = 1; i < heights.length; i++) {
    edge(-240 + (i - 1) * 60.0, 60, heights[i - 1], heights[i]);
  }
  path
    ..lineTo(240, 102)
    ..close();
  final start = heights.reduce(math.min);
  return (
    path: path,
    shade: ui.Gradient.linear(Offset(0, start), Offset(0, start + 63), [
      Color(top),
      Color(bottom),
    ]),
  );
}
