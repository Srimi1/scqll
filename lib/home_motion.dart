import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'scene.dart';
import 'studio_theme.dart';
import 'studio_layout.dart' show StudioRail;

class HomeCategoryStrip extends StatelessWidget {
  const HomeCategoryStrip({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  final List<String> labels;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final direction = Directionality.of(context);
    final style = StudioType.label;
    final scaler = MediaQuery.textScalerOf(context);
    const gap = 8.0;
    final widths = <double>[];
    var height = 48.0;
    for (final label in labels) {
      final text = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      widths.add(math.max(48.0, text.width.ceilToDouble() + 20));
      height = math.max(height, text.height.ceilToDouble() + 14);
      text.dispose();
    }
    final selectedIndex = math.max(0, labels.indexOf(selected));
    var total = 0.0;
    var selectedStart = 0.0;
    for (var i = 0; i < widths.length; i++) {
      if (i == selectedIndex) selectedStart = total;
      total += widths[i] + (i < widths.length - 1 ? gap : 0);
    }
    final selectedWidth = widths[selectedIndex];
    final left = direction == TextDirection.ltr
        ? selectedStart
        : total - selectedStart - selectedWidth;
    final indicator = Rect.fromLTWH(
      left + 8,
      height - 3,
      selectedWidth - 16,
      2,
    );
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(8)),
    );

    return StudioRail(
      child: SizedBox(
        width: total,
        height: height,
        child: Material(
          color: Colors.transparent,
          child: Stack(
            children: [
              TweenAnimationBuilder<Rect>(
                tween: _LeadingEdgeTween(begin: indicator, end: indicator),
                duration: motionDuration(context),
                builder: (_, rect, _) => Positioned.fromRect(
                  rect: rect,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      key: const ValueKey('template-tab-highlight'),
                      decoration: ShapeDecoration(
                        color: scheme.primary,
                        shape: shape,
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < labels.length; i++) ...[
                    if (i > 0) const SizedBox(width: gap),
                    SizedBox(
                      width: widths[i],
                      height: height,
                      child: Semantics(
                        button: true,
                        selected: i == selectedIndex,
                        child: InkWell(
                          customBorder: shape,
                          onTap: () => onSelect(labels[i]),
                          child: Center(
                            child: Text(
                              labels[i],
                              maxLines: 1,
                              style: style.copyWith(
                                color: i == selectedIndex
                                    ? scheme.onPrimaryContainer
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LeadingEdgeTween extends Tween<Rect> {
  _LeadingEdgeTween({required super.begin, required super.end});

  @override
  Rect lerp(double t) {
    final from = begin!;
    final to = end!;
    final lead = studioSpring.transform(t).clamp(0.0, 1.0);
    final tail = studioSpring
        .transform(((t - .16) / .84).clamp(0.0, 1.0))
        .clamp(0.0, 1.0);
    final rightward = to.center.dx >= from.center.dx;
    final left = lerpDouble(from.left, to.left, rightward ? tail : lead)!;
    final right = lerpDouble(from.right, to.right, rightward ? lead : tail)!;
    return Rect.fromLTRB(
      left,
      lerpDouble(from.top, to.top, lead)!,
      math.max(left + 1, right),
      lerpDouble(from.bottom, to.bottom, lead)!,
    );
  }
}

/// The toolbar keeps its height while its search control opens from the edge.
class HomeSearchBar extends StatefulWidget {
  const HomeSearchBar({
    super.key,
    required this.toolbar,
    required this.onChanged,
  });

  final Widget toolbar;
  final ValueChanged<String> onChanged;

  @override
  State<HomeSearchBar> createState() => _HomeSearchBarState();
}

class _HomeSearchBarState extends State<HomeSearchBar>
    with SingleTickerProviderStateMixin {
  final _text = TextEditingController();
  final _focus = FocusNode();
  late final _reveal = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status != AnimationStatus.completed || !_open) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _open && _focus.canRequestFocus) _focus.requestFocus();
      });
    });
  bool _open = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reveal.duration = motionDuration(context, 340);
    if (_reveal.duration == Duration.zero) _reveal.value = _open ? 1 : 0;
  }

  void _setOpen(bool open) {
    setState(() => _open = open);
    if (open) {
      _reveal.forward();
    } else {
      _focus.unfocus();
      _text.clear();
      widget.onChanged('');
      _reveal.reverse();
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const target = 48.0;
      final scheme = Theme.of(context).colorScheme;
      final width = constraints.maxWidth;
      final closedWidth = math.min(width, target);
      return Stack(
        alignment: AlignmentDirectional.centerEnd,
        children: [
          ExcludeSemantics(
            excluding: _open,
            child: IgnorePointer(
              ignoring: _open,
              child: Padding(
                padding: EdgeInsetsDirectional.only(end: closedWidth),
                child: widget.toolbar,
              ),
            ),
          ),
          PositionedDirectional(
            end: 0,
            child: AnimatedBuilder(
              animation: _reveal,
              builder: (_, _) {
                final progress = studioSpring
                    .transform(_reveal.value)
                    .clamp(0.0, 1.0);
                final span = lerpDouble(closedWidth, width, progress)!;
                final showField = _open && span >= 144;
                return SizedBox(
                  key: const ValueKey('home-search-shell'),
                  width: span,
                  height: target,
                  child: Material(
                    clipBehavior: Clip.hardEdge,
                    color: _reveal.isDismissed
                        ? Colors.transparent
                        : scheme.surfaceContainerHigh,
                    shape: StadiumBorder(
                      side: _reveal.isDismissed
                          ? BorderSide.none
                          : BorderSide(color: scheme.outline),
                    ),
                    child: showField
                        ? Row(
                            children: [
                              const SizedBox(
                                width: 40,
                                child: Icon(Icons.search, size: 21),
                              ),
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('home-search-input'),
                                  controller: _text,
                                  focusNode: _focus,
                                  onChanged: widget.onChanged,
                                  textInputAction: TextInputAction.search,
                                  onSubmitted: (_) => _focus.unfocus(),
                                  maxLines: 1,
                                  decoration: const InputDecoration(
                                    filled: false,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    hintText: 'Search templates and drafts',
                                    contentPadding: EdgeInsets.zero,
                                    isCollapsed: true,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Close search',
                                icon: const Icon(Icons.close, size: 20),
                                onPressed: () => _setOpen(false),
                              ),
                            ],
                          )
                        : Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: IconButton(
                              tooltip: 'Search templates and drafts',
                              icon: const Icon(Icons.search, size: 21),
                              onPressed: _open ? null : () => _setOpen(true),
                            ),
                          ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    },
  );
}

class TemplateArtwork extends StatelessWidget {
  const TemplateArtwork({
    super.key,
    required this.project,
    required this.loading,
    required this.child,
  });

  final Project project;
  final bool loading;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final target = loading ? 0.0 : 1.0;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: target, end: target),
      duration: motionDuration(context, 340),
      curve: studioSpring,
      child: child,
      builder: (_, animation, child) {
        final progress = animation.clamp(0.0, 1.0);
        return Stack(
          fit: StackFit.expand,
          children: [
            Opacity(opacity: progress, child: child),
            if (progress < 1)
              IgnorePointer(
                child: CustomPaint(
                  key: const ValueKey('template-artwork-skeleton'),
                  painter: _TemplateSkeleton(
                    project: project,
                    progress: progress,
                    background: scheme.surfaceContainer,
                    blocks: scheme.surfaceContainerHighest,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _TemplateSkeleton extends CustomPainter {
  const _TemplateSkeleton({
    required this.project,
    required this.progress,
    required this.background,
    required this.blocks,
  });

  final Project project;
  final double progress;
  final Color background, blocks;

  @override
  void paint(Canvas canvas, Size size) {
    final viewport = Offset.zero & size;
    final opacity = 1 - progress;
    final scale = size.height / project.height;
    if (scale <= 0) return;
    final artBounds = Rect.fromLTWH(0, 0, size.width / scale, project.height);
    canvas.save();
    canvas.clipRect(viewport);
    canvas.drawRect(
      viewport,
      Paint()..color = background.withValues(alpha: opacity),
    );
    canvas.scale(scale);
    final paint = Paint()..color = blocks.withValues(alpha: opacity);
    for (final layer in project.layers.where(
      (p) => p.bounds.overlaps(artBounds),
    )) {
      if (!const {
        'sample',
        'image',
        'video',
        'slot',
        'text',
      }.contains(layer.kind)) {
        continue;
      }
      final text = layer.kind == 'text';
      final width = text ? layer.w * .62 : layer.w;
      final height = text ? layer.h * .25 : layer.h;
      final startRadius = text ? height / 2 : 23.0;
      final endRadius = text ? height / 2 : layer.radius;
      canvas.save();
      canvas.translate(layer.box.center.dx, layer.box.center.dy);
      canvas.rotate(layer.angle);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: width, height: height),
          Radius.circular(lerpDouble(startRadius, endRadius, progress)!),
        ),
        paint,
      );
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TemplateSkeleton oldDelegate) =>
      oldDelegate.project != project ||
      oldDelegate.progress != progress ||
      oldDelegate.background != background ||
      oldDelegate.blocks != blocks;
}

class FavoriteHeart extends StatelessWidget {
  const FavoriteHeart({
    super.key,
    required this.favorite,
    required this.onPressed,
  });

  final bool favorite;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final target = favorite ? 1.0 : 0.0;
    return IconButton(
      tooltip: favorite ? 'Remove from favorites' : 'Save favorite',
      isSelected: favorite,
      onPressed: onPressed,
      icon: TweenAnimationBuilder<double>(
        tween: Tween(begin: target, end: target),
        duration: motionDuration(context, favorite ? 390 : 290),
        curve: favorite ? studioBounce : studioSpring,
        builder: (_, motion, _) => Transform.scale(
          scale: favorite ? 1 + math.max(0.0, motion - 1) * 1.3 : 1,
          child: CustomPaint(
            size: const Size.square(21),
            painter: _LiquidHeart(
              fill: motion.clamp(0.0, 1.0),
              ink: scheme.onSurfaceVariant,
              liquid: scheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}

class _LiquidHeart extends CustomPainter {
  const _LiquidHeart({
    required this.fill,
    required this.ink,
    required this.liquid,
  });

  final double fill;
  final Color ink, liquid;

  static final _heart = Path()
    ..moveTo(12, 21.5)
    ..cubicTo(10.9, 20.6, 2, 15.4, 2, 8.2)
    ..cubicTo(2, 3.4, 7.7, 1.5, 12, 5.7)
    ..cubicTo(16.3, 1.5, 22, 3.4, 22, 8.2)
    ..cubicTo(22, 15.4, 13.1, 20.6, 12, 21.5)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    if (fill > 0) {
      final top = lerpDouble(22, 2, fill)!;
      final wave = math.sin(fill * math.pi) * 2;
      canvas.save();
      canvas.clipPath(_heart);
      canvas.drawPath(
        Path()
          ..moveTo(1, top)
          ..cubicTo(6, top - wave, 17, top + wave, 23, top)
          ..lineTo(23, 23)
          ..lineTo(1, 23)
          ..close(),
        Paint()..color = liquid,
      );
      canvas.restore();
    }
    canvas.drawPath(
      _heart,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.65
        ..strokeJoin = StrokeJoin.round
        ..color = Color.lerp(ink, liquid, fill)!,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LiquidHeart oldDelegate) =>
      oldDelegate.fill != fill ||
      oldDelegate.ink != ink ||
      oldDelegate.liquid != liquid;
}

/// A live contact sheet. Preserve the selected aspect ratio at every count.
class SlideStrip extends StatelessWidget {
  const SlideStrip({super.key, required this.count, required this.aspect});
  final int count;
  final double aspect;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox(
        height: 72,
        child: LayoutBuilder(
          builder: (context, box) {
            const gap = 4.0;
            final width = math
                .min(64 * aspect, (box.maxWidth + gap) / count - gap)
                .clamp(1.0, 112.0);
            return Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < count; i++) ...[
                    if (i > 0) const SizedBox(width: gap),
                    StudioEntrance(
                      key: ValueKey((aspect, i)),
                      child: Container(
                        width: width,
                        height: width / aspect,
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(
                            math.min(5, width / 5),
                          ),
                          border: Border.all(color: colors.outline),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
