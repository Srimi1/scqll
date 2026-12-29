import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

class StudioAppearance extends InheritedWidget {
  const StudioAppearance({
    super.key,
    required this.dark,
    required this.switching,
    required this.toggle,
    required super.child,
  });

  final bool dark, switching;
  final ValueChanged<Offset> toggle;

  static StudioAppearance? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StudioAppearance>();

  @override
  bool updateShouldNotify(StudioAppearance oldWidget) =>
      dark != oldWidget.dark || switching != oldWidget.switching;
}

class StudioThemeButton extends StatelessWidget {
  const StudioThemeButton({super.key});

  @override
  Widget build(BuildContext context) {
    final appearance = StudioAppearance.maybeOf(context);
    if (appearance == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: appearance.dark ? 'Switch to light mode' : 'Switch to dark mode',
      icon: Icon(
        appearance.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
      ),
      onPressed: appearance.switching
          ? null
          : () {
              final box = context.findRenderObject()! as RenderBox;
              appearance.toggle(
                box.localToGlobal(box.size.center(Offset.zero)),
              );
            },
    );
  }
}

/// Keep the outgoing theme above the new one until the circle passes it.
class ThemeSpread extends StatelessWidget {
  const ThemeSpread({
    super.key,
    required this.oldFrame,
    required this.origin,
    required this.progress,
  });

  final ui.Image oldFrame;
  final Offset origin;
  final Animation<double> progress;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: ClipPath(
        clipper: _ThemeIris(origin, progress),
        child: RawImage(image: oldFrame, fit: BoxFit.fill),
      ),
    ),
  );
}

class _ThemeIris extends CustomClipper<Path> {
  _ThemeIris(this.origin, this.progress) : super(reclip: progress);

  final Offset origin;
  final Animation<double> progress;

  @override
  Path getClip(Size size) {
    final center = Offset(size.width * origin.dx, size.height * origin.dy);
    final farX = math.max(center.dx, size.width - center.dx);
    final farY = math.max(center.dy, size.height - center.dy);
    final radius = (math.sqrt(farX * farX + farY * farY) + 1) * progress.value;
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: center, radius: radius));
  }

  @override
  bool shouldReclip(_ThemeIris oldClipper) =>
      origin != oldClipper.origin || progress != oldClipper.progress;
}
