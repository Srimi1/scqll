import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'motion.dart';

Widget liftDraggedSlide(
  BuildContext context,
  Widget child,
  Animation<double> animation,
) {
  if (!studioMotion(context)) return child;
  return AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (_, card) {
      final lift = studioSpring.transform(animation.value);
      return Transform.translate(
        offset: Offset(0, -3 * lift),
        child: Transform.scale(
          scale: 1 + .045 * lift,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .32 * lift),
                  blurRadius: 4 + 12 * lift,
                  offset: Offset(0, 5 * lift),
                ),
              ],
            ),
            child: card,
          ),
        ),
      );
    },
  );
}

/// A page follows the finger and settles with the studio's short spring.
class PreviewPagePhysics extends PageScrollPhysics {
  const PreviewPagePhysics({super.parent});

  @override
  SpringDescription get spring =>
      const SpringDescription(mass: 1, stiffness: 420, damping: 35);

  @override
  PreviewPagePhysics applyTo(ScrollPhysics? ancestor) =>
      PreviewPagePhysics(parent: buildParent(ancestor));
}

Widget sideCard(Widget child, double distance) {
  final depth = distance.abs().clamp(0.0, 1.0);
  return Transform.translate(
    offset: Offset(0, 5 * depth),
    child: Transform.scale(
      scale: 1 - .10 * depth,
      child: Opacity(opacity: 1 - .27 * depth, child: child),
    ),
  );
}

/// A compact photo picker for the images already open in Magic Fold.
class MomentPhotoFan extends StatefulWidget {
  final List<ui.Image?> photos;
  final int selected;
  final ValueChanged<int> onPhoto;

  const MomentPhotoFan({
    super.key,
    required this.photos,
    required this.selected,
    required this.onPhoto,
  });

  @override
  State<MomentPhotoFan> createState() => _MomentPhotoFanState();
}

class _MomentPhotoFanState extends State<MomentPhotoFan> {
  final scroll = ScrollController();
  bool _pinned = false;
  bool _hovering = false;
  bool _closedOnHover = false;

  bool get _expanded => _pinned || (_hovering && !_closedOnHover);

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void _retractScroll() {
    if (!_expanded && scroll.hasClients && scroll.offset != 0) {
      scroll.jumpTo(0);
    }
  }

  void _toggle() {
    setState(() {
      if (_expanded) {
        _pinned = false;
        _closedOnHover = _hovering;
      } else {
        _pinned = true;
      }
    });
    _retractScroll();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.photos.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final expanded = _expanded;
    final count = widget.photos.length;
    const size = 48.0;
    return MouseRegion(
      onEnter: (event) {
        if (event.kind == ui.PointerDeviceKind.touch) return;
        setState(() => _hovering = true);
      },
      onExit: (_) {
        setState(() {
          _hovering = false;
          _closedOnHover = false;
        });
        _retractScroll();
      },
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 56,
              child: TweenAnimationBuilder<double>(
                duration: motionDuration(context),
                curve: studioSpring,
                tween: Tween(end: expanded ? 1.0 : 0.0),
                builder: (context, progress, _) {
                  final open = progress.clamp(0.0, 1.0);
                  final compactCount = math.min(count, 3);
                  const compactStride = 16.0;
                  const openStride = 54.0;
                  final width =
                      size +
                      (compactCount - 1) * compactStride * (1 - open) +
                      (count - 1) * openStride * open;
                  final visible = open > 0 ? count : compactCount;
                  final row = SingleChildScrollView(
                    controller: scroll,
                    scrollDirection: Axis.horizontal,
                    physics: expanded
                        ? null
                        : const NeverScrollableScrollPhysics(),
                    child: SizedBox(
                      width: width,
                      height: 56,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          for (var i = 0; i < visible; i++)
                            PositionedDirectional(
                              start:
                                  math.min(i, compactCount - 1) *
                                      compactStride *
                                      (1 - open) +
                                  i * openStride * open,
                              top: 4,
                              child: Opacity(
                                opacity: i < compactCount ? 1 : open,
                                child: Semantics(
                                  label: 'Select photo ${i + 1}',
                                  selected: i == widget.selected,
                                  child: Material(
                                    type: MaterialType.transparency,
                                    shape: const CircleBorder(),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: expanded
                                          ? () => widget.onPhoto(i)
                                          : null,
                                      child: Container(
                                        width: size,
                                        height: size,
                                        padding: const EdgeInsets.all(2),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color:
                                              expanded && i == widget.selected
                                              ? scheme.primary
                                              : scheme.surfaceContainerHighest,
                                        ),
                                        child: ClipOval(
                                          child: widget.photos[i] == null
                                              ? Icon(
                                                  Icons.photo_outlined,
                                                  size: 20,
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                )
                                              : RawImage(
                                                  image: widget.photos[i],
                                                  fit: BoxFit.cover,
                                                ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                  if (expanded) return row;
                  return Semantics(
                    label: 'Show $count photos',
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _toggle,
                      child: ExcludeSemantics(child: IgnorePointer(child: row)),
                    ),
                  );
                },
              ),
            ),
          ),
          IconButton(
            onPressed: _toggle,
            tooltip: expanded ? 'Collapse photos' : 'Expand photos',
            icon: Icon(expanded ? Icons.unfold_less : Icons.unfold_more),
          ),
        ],
      ),
    );
  }
}
