import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

bool studioMotion(BuildContext context) =>
    !MediaQuery.disableAnimationsOf(context) &&
    !MediaQuery.accessibleNavigationOf(context);

Duration motionDuration(BuildContext context, [int milliseconds = 320]) =>
    studioMotion(context)
    ? Duration(milliseconds: milliseconds)
    : Duration.zero;

const studioSpring = _StudioSpring(9, 0);
const studioBounce = _StudioSpring(8.8, 9.6);

/// A damped response fitted to the duration of its owning transition.
class _StudioSpring extends Curve {
  const _StudioSpring(this.damping, this.frequency);

  final double damping, frequency;

  double _position(double t) {
    final response = frequency == 0
        ? 1 + damping * t
        : math.cos(frequency * t) +
              damping / frequency * math.sin(frequency * t);
    return 1 - math.exp(-damping * t) * response;
  }

  @override
  double transformInternal(double t) => _position(t) / _position(1);
}

/// Replace contextual controls without keeping old actions tappable or focused.
class StudioEntrance extends StatelessWidget {
  const StudioEntrance({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!studioMotion(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (_, value, content) => Transform.translate(
        offset: Offset(0, 8 * (1 - value)),
        child: Opacity(opacity: value, child: content),
      ),
    );
  }
}

/// Preserve native back gestures. Desktop routes use a short depth transition.
class StudioTransitions extends PageTransitionsTheme {
  const StudioTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (!studioMotion(context)) return child;
    final platform = Theme.of(context).platform;
    if (platform == TargetPlatform.iOS || platform == TargetPlatform.android) {
      return super.buildTransitions(
        route,
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }
    final progress = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: progress,
      child: ScaleTransition(
        scale: Tween(begin: .982, end: 1.0).animate(progress),
        child: child,
      ),
    );
  }
}
