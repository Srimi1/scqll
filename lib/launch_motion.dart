import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'escape_mark.dart';
import 'motion.dart';

/// Start content reveals only when the native launch surface has cleared.
class LaunchStage extends InheritedWidget {
  const LaunchStage({super.key, required this.timeline, required super.child});
  final Animation<double> timeline;
  static Animation<double> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LaunchStage>()?.timeline ??
      const AlwaysStoppedAnimation(1);
  @override
  bool updateShouldNotify(LaunchStage oldWidget) =>
      timeline != oldWidget.timeline;
}

/// Assemble the photo cards, then open their window into the live studio.
class LaunchMotion extends StatefulWidget {
  const LaunchMotion({super.key, this.firstFrame, required this.child});

  final Future<void>? firstFrame;
  final Widget child;

  @override
  State<LaunchMotion> createState() => _LaunchMotionState();
}

class _LaunchMotionState extends State<LaunchMotion>
    with SingleTickerProviderStateMixin {
  bool _waitingForFrame = false;
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 580),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!studioMotion(context)) {
      _motion.value = 1;
    } else if (_motion.isDismissed && !_waitingForFrame) {
      final firstFrame = widget.firstFrame;
      if (firstFrame == null) {
        _motion.forward();
      } else {
        _waitingForFrame = true;
        _startAfterHandoff(firstFrame);
      }
    }
  }

  Future<void> _startAfterHandoff(Future<void> firstFrame) async {
    // On cold start, the system can still be showing its launch snapshot.
    await firstFrame;
    if (mounted && _motion.isDismissed) _motion.forward();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _motion,
    child: widget.child,
    builder: (context, studio) {
      final covered = _motion.value < .65;
      return Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            excluding: covered,
            child: ExcludeFocus(
              excluding: covered,
              child: IgnorePointer(
                ignoring: covered,
                child: LaunchStage(timeline: _motion, child: studio!),
              ),
            ),
          ),
          if (_motion.value < .46)
            IgnorePointer(
              child: ExcludeSemantics(
                child: RepaintBoundary(
                  key: const ValueKey('launch-mark'),
                  child: _Opening(progress: _motion.value / .46),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _Opening extends StatelessWidget {
  const _Opening({required this.progress});

  final double progress;

  double phase(
    double start,
    double end, [
    Curve curve = Curves.easeInOutCubic,
  ]) => Interval(start, end, curve: curve).transform(progress);

  @override
  Widget build(BuildContext context) {
    final assembled = phase(.03, .37, Curves.linear);
    final reveal = phase(.48, 1);

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewport = constraints.biggest;
        if (viewport.isEmpty) return const SizedBox.shrink();

        return Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _WindowReveal(reveal: reveal)),
            if (progress < .70)
              Center(
                child: Opacity(
                  opacity: 1 - phase(.48, .70),
                  child: SizedBox.square(
                    dimension: 144,
                    child: CustomPaint(
                      painter: EscapeMarkPainter(progress: assembled),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _WindowReveal extends CustomPainter {
  const _WindowReveal({required this.reveal});

  final double reveal;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final aperture = Path()..addRect(bounds);
    if (reveal > 0) {
      const pivot = Offset(8, 3);
      final fullScale = 1 + math.max(size.width / 32, size.height / 31);
      final scale = math.pow(fullScale, reveal).toDouble();
      final origin = bounds.center + pivot * (1 - scale);
      final transform = Matrix4.diagonal3Values(scale, scale, 1)
        ..setTranslationRaw(origin.dx, origin.dy, 0);
      aperture
        ..fillType = PathFillType.evenOdd
        ..addPath(escapeWindow.transform(transform.storage), Offset.zero);
    }
    canvas.drawPath(aperture, Paint()..color = escapeBlack);
  }

  @override
  bool shouldRepaint(_WindowReveal oldDelegate) => oldDelegate.reveal != reveal;
}
