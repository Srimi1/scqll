import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'studio_hero_art.dart';
import 'ui.dart';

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

bool studioMotion(BuildContext context) =>
    !MediaQuery.disableAnimationsOf(context) &&
    !MediaQuery.accessibleNavigationOf(context);

class StudioHero extends StatefulWidget {
  final StudioGrid grid;
  final ValueNotifier<double> scrollProgress;
  final ui.Image? photograph;
  final VoidCallback onCreate;
  const StudioHero({
    super.key,
    required this.grid,
    required this.scrollProgress,
    this.photograph,
    required this.onCreate,
  });

  @override
  State<StudioHero> createState() => _StudioHeroState();
}

class _StudioHeroState extends State<StudioHero>
    with SingleTickerProviderStateMixin {
  late final _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 530),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!studioMotion(context)) {
      _entrance.value = 1;
    } else if (_entrance.isDismissed) {
      _entrance.forward();
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  Widget reveal(double start, double end, Widget child) => _revealMotion(
    _entrance.drive(
      CurveTween(curve: Interval(start, end, curve: Curves.easeOutCubic)),
    ),
    child,
    .12,
  );

  @override
  Widget build(BuildContext context) {
    final grid = widget.grid;
    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        reveal(
          0,
          .58,
          Semantics(
            header: true,
            child: const Text('Rollfold', style: StudioType.display),
          ),
        ),
        const SizedBox(height: 5),
        reveal(
          .16,
          .72,
          const Text('One story. Any length.', style: StudioType.body),
        ),
        const SizedBox(height: 20),
        reveal(
          .34,
          1,
          FilledButton.icon(
            onPressed: widget.onCreate,
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 20),
            label: const Text(
              'Create from photos',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
    final art = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: grid.compact ? (grid.width * .57).clamp(145, 245) : 266,
        child: StudioHeroArt(
          scrollProgress: widget.scrollProgress,
          motion: studioMotion(context),
          photograph: widget.photograph,
        ),
      ),
    );
    if (grid.compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [copy, const SizedBox(height: 24), art],
      );
    }
    return Row(
      children: [
        SizedBox(width: grid.span(5), child: copy),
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
    duration: const Duration(milliseconds: 330),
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
      final viewport = Scrollable.maybeOf(context)?.context.findRenderObject();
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
      CurveTween(
        curve: Interval(widget.column * .09, 1, curve: Curves.easeOutCubic),
      ),
    ),
    widget.child,
    .026,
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
    final duration = motion ? const Duration(milliseconds: 130) : Duration.zero;
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(13)),
    );
    return AnimatedSlide(
      duration: duration,
      curve: Curves.easeOut,
      offset: motion && hovering && !pressing
          ? const Offset(0, -.015)
          : Offset.zero,
      child: AnimatedScale(
        duration: duration,
        curve: Curves.easeOut,
        scale: motion && pressing ? .985 : 1,
        child: Material(
          color: studioRaised,
          shape: shape.copyWith(
            side: BorderSide(color: focused ? accent : studioOutline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0x16ffffff), Color(0x02ffffff)],
              ),
            ),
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
      ),
    );
  }
}
