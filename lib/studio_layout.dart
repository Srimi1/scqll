import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'escape_mark.dart' show appName;
import 'motion.dart';
import 'launch_motion.dart';
import 'studio_hero_art.dart';
import 'studio_theme.dart';

export 'motion.dart' show studioMotion;

class StudioGrid {
  final double viewport;
  const StudioGrid(this.viewport);

  bool get compact => viewport < 600;
  bool get wide => viewport >= 1024;
  double get gutter => compact ? 12 : (wide ? 20 : 16);
  double get width =>
      math.min(1200.0, viewport - (compact ? 32 : (wide ? 80 : 48)));
  double get inset => (viewport - width) / 2;
  int get templateColumns => compact ? 2 : (wide ? 4 : 3);
  double span(int columns) => (width + gutter) * columns / 12 - gutter;
}

class StudioHero extends StatelessWidget {
  final StudioGrid grid;
  final ValueNotifier<double> scrollProgress;
  final ui.Image? photograph;
  final VoidCallback? onCreate;
  const StudioHero({
    super.key,
    required this.grid,
    required this.scrollProgress,
    this.photograph,
    required this.onCreate,
  });

  @override
  Widget build(BuildContext context) {
    final timeline = LaunchStage.of(context);
    final scheme = Theme.of(context).colorScheme;
    Widget reveal(double start, double end, Widget child) => _revealMotion(
      timeline.drive(
        CurveTween(curve: Interval(start, end, curve: Curves.easeOutCubic)),
      ),
      child,
      .16,
    );
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        reveal(
          .40,
          .77,
          Semantics(
            header: true,
            child: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(appName, style: StudioType.display),
            ),
          ),
        ),
        const SizedBox(height: 4),
        reveal(
          .5,
          .87,
          Text(
            'One story. Any length.',
            style: StudioType.body.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
    final action = reveal(
      .60,
      1,
      FilledButton.icon(
        onPressed: onCreate,
        icon: Icon(
          onCreate == null
              ? Icons.hourglass_top
              : Icons.add_photo_alternate_outlined,
          size: 20,
        ),
        label: const Text('Create from photos', textAlign: TextAlign.center),
      ),
    );
    final art = SizedBox(
      height: grid.compact
          ? (grid.width * .54).clamp(144, 248)
          : (grid.span(7) * .52).clamp(208, 348),
      child: StudioHeroArt(
        scrollProgress: scrollProgress,
        motion: studioMotion(context),
        photograph: photograph,
      ),
    );
    if (grid.compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading,
          const SizedBox(height: 12),
          art,
          const SizedBox(height: 16),
          action,
        ],
      );
    }
    return Row(
      children: [
        SizedBox(
          width: grid.span(5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [heading, const SizedBox(height: 24), action],
          ),
        ),
        SizedBox(width: grid.gutter),
        Expanded(child: art),
      ],
    );
  }
}

Widget _revealMotion(Animation<double> progress, Widget child, double rise) =>
    FadeTransition(
      opacity: progress,
      child: SlideTransition(
        position: Tween(
          begin: Offset(0, rise),
          end: Offset.zero,
        ).animate(progress),
        child: child,
      ),
    );

/// Lazy slivers can build ahead of the viewport. Wait for actual entry.
class StudioCardReveal extends StatefulWidget {
  final ScrollController controller;
  final int column;
  final Widget child;
  const StudioCardReveal({
    super.key,
    required this.controller,
    required this.column,
    required this.child,
  });

  @override
  State<StudioCardReveal> createState() => _StudioCardRevealState();
}

class _StudioCardRevealState extends State<StudioCardReveal>
    with SingleTickerProviderStateMixin {
  late final _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_checkAfterLayout);
    _checkAfterLayout();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reveal.isDismissed) _checkAfterLayout();
    if (!studioMotion(context)) {
      widget.controller.removeListener(_checkAfterLayout);
      _reveal.value = 1;
    }
  }

  void _checkAfterLayout() {
    if (_checking || !_reveal.isDismissed) return;
    _checking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checking = false;
      if (!mounted || !_reveal.isDismissed || !widget.controller.hasClients) {
        return;
      }
      final card = context.findRenderObject();
      final viewport = Scrollable.maybeOf(
        context,
        axis: Axis.vertical,
      )?.context.findRenderObject();
      if (card is! RenderBox ||
          viewport is! RenderBox ||
          !card.hasSize ||
          !viewport.hasSize) {
        return;
      }
      final top =
          card.localToGlobal(Offset.zero).dy -
          viewport.localToGlobal(Offset.zero).dy;
      if (top < viewport.size.height && top + card.size.height > 0) {
        widget.controller.removeListener(_checkAfterLayout);
        _reveal.forward();
      }
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_checkAfterLayout);
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _revealMotion(
    _reveal.drive(
      CurveTween(curve: Interval(widget.column * .12, 1, curve: studioSpring)),
    ),
    widget.child,
    .045,
  );
}

class StudioCard extends StatefulWidget {
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;
  const StudioCard({
    super.key,
    required this.onTap,
    this.onLongPress,
    required this.child,
  });

  @override
  State<StudioCard> createState() => _StudioCardState();
}

class _StudioCardState extends State<StudioCard> {
  bool hovering = false;
  bool pressing = false;
  bool focused = false;

  @override
  Widget build(BuildContext context) {
    final motion = studioMotion(context);
    final duration = motionDuration(context, pressing ? 90 : 180);
    final scheme = Theme.of(context).colorScheme;
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
    );
    return AnimatedSlide(
      duration: duration,
      curve: studioSpring,
      offset: motion && hovering && !pressing
          ? const Offset(0, -.015)
          : Offset.zero,
      child: AnimatedScale(
        duration: duration,
        curve: studioSpring,
        scale: motion && pressing ? .985 : 1,
        child: Material(
          color: scheme.surface,
          shape: shape.copyWith(
            side: BorderSide(
              color: focused
                  ? scheme.primary
                  : hovering
                  ? scheme.outline
                  : scheme.outlineVariant,
              width: focused ? 2 : 1,
            ),
          ),
          borderOnForeground: true,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: shape,
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            onHover: (value) => setState(() => hovering = value),
            onFocusChange: (value) => setState(() => focused = value),
            onHighlightChanged: (value) => setState(() => pressing = value),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Keep the canvas visible while controls scroll, even in landscape or at
/// large accessibility text sizes. Wide screens use adjacent 7/5 tracks.
class StudioWorkspace extends StatelessWidget {
  const StudioWorkspace({
    super.key,
    required this.stage,
    required this.controls,
  });
  final Widget stage, controls;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final grid = StudioGrid(bounds.maxWidth);
      final panel = SingleChildScrollView(primary: false, child: controls);
      if (!grid.wide) {
        return Column(
          children: [
            Expanded(child: stage),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: bounds.maxHeight * .60),
              child: panel,
            ),
          ],
        );
      }
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: grid.inset,
          vertical: grid.gutter,
        ),
        child: Row(
          children: [
            SizedBox(width: grid.span(7), child: stage),
            SizedBox(width: grid.gutter),
            Expanded(
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: panel,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Fade only the clipped ends of horizontal tools, including after resizing.
class StudioRail extends StatefulWidget {
  const StudioRail({super.key, required this.child});
  final Widget child;

  @override
  State<StudioRail> createState() => _StudioRailState();
}

class _StudioRailState extends State<StudioRail> {
  bool before = false, after = false;

  void _update(ScrollMetrics metrics) {
    final start = metrics.extentBefore > 1;
    final end = metrics.extentAfter > 1;
    if (before == start && after == end) return;
    setState(() {
      before = start;
      after = end;
    });
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final left = rtl ? after : before;
    final right = rtl ? before : after;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (event) {
        if (event.depth == 0) _update(event.metrics);
        return false;
      },
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (event) {
          if (event.depth == 0) _update(event.metrics);
          return false;
        },
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final fade = (24 / bounds.width).clamp(.0, .25);
            return LinearGradient(
              colors: [
                left ? Colors.transparent : Colors.white,
                Colors.white,
                Colors.white,
                right ? Colors.transparent : Colors.white,
              ],
              stops: [0, fade, 1 - fade, 1],
            ).createShader(bounds);
          },
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
