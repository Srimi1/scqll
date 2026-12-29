import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'motion.dart';
import 'scene.dart';
import 'studio_activity.dart';
import 'studio_theme.dart';
import 'studio_layout.dart' show StudioRail;

export 'studio_theme.dart';

AnimationStyle? _motion(BuildContext context) => studioMotion(context)
    ? const AnimationStyle(
        duration: Duration(milliseconds: 240),
        reverseDuration: Duration(milliseconds: 180),
      )
    : AnimationStyle.noAnimation;

void message(BuildContext context, String text) {
  if (!context.mounted) return;
  if (StudioActivity.post(context, text)) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text)),
      snackBarAnimationStyle: _motion(context),
    );
}

Future<T?> sheet<T>(
  BuildContext context,
  String title,
  List<Widget> children,
) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  sheetAnimationStyle: _motion(context),
  builder: (ctx) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        24 + MediaQuery.viewInsetsOf(ctx).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: StudioType.heading),
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    ),
  ),
);
Future<String?> prompt(
  BuildContext context,
  String title, {
  String value = '',
  int limit = 120,
}) => showDialog<String>(
  context: context,
  animationStyle: _motion(context),
  builder: (_) => _TextPrompt(title, value, limit),
);

class _TextPrompt extends StatefulWidget {
  final String title;
  final String value;
  final int limit;

  const _TextPrompt(this.title, this.value, this.limit);

  @override
  State<_TextPrompt> createState() => _TextPromptState();
}

class _TextPromptState extends State<_TextPrompt> {
  late final controller = TextEditingController(text: widget.value);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: controller,
      autofocus: true,
      maxLength: widget.limit,
      maxLines: 3,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final value = controller.text.trim();
          if (value.isNotEmpty) Navigator.pop(context, value);
        },
        child: const Text('Done'),
      ),
    ],
  );
}

Future<bool> confirm(BuildContext context, String title, String detail) async =>
    await showDialog<bool>(
      context: context,
      animationStyle: _motion(context),
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    ) ??
    false;

Widget tool(
  IconData icon,
  String title,
  VoidCallback? tap, {
  bool active = false,
}) => Builder(
  builder: (context) {
    final colors = Theme.of(context).colorScheme;
    return TextButton(
      onPressed: tap,
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return colors.onSurfaceVariant;
          }
          return active || states.contains(WidgetState.focused)
              ? colors.primary
              : colors.onSurface;
        }),
        backgroundColor: active && tap != null
            ? WidgetStatePropertyAll(colors.secondaryContainer)
            : null,
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(64, 60)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        ),
      ),
      child: Semantics(
        selected: active,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22),
            const SizedBox(height: 5),
            Text(title, style: StudioType.label),
          ],
        ),
      ),
    );
  },
);
Widget rail(List<Widget> children) => StudioRail(
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 4,
      children: children,
    ),
  ),
);

class Art extends CustomPainter {
  final Project doc;
  final Map<String, ui.Image> images;
  final ui.Image? samples;
  final int slide;
  final bool guide;
  final Piece? selection;
  final List<Offset> stroke;
  Art(
    this.doc, {
    this.images = const {},
    this.samples,
    this.slide = 0,
    this.guide = false,
    this.selection,
    this.stroke = const [],
  });
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.clipRect(Offset.zero & size);
    final s = size.height / doc.height;
    c.scale(s);
    c.translate(-slide * 1080.0, 0);
    final rect = Rect.fromLTWH(slide * 1080.0, 0, size.width / s, doc.height);
    paintScene(c, doc, images, rect, preview: true, samples: samples);
    if (guide) {
      for (int i = 1; i < doc.slides; i++) {
        c.drawLine(
          Offset(1080.0 * i, 0),
          Offset(1080.0 * i, doc.height),
          Paint()
            ..color = const Color(0x88000000)
            ..strokeWidth = 2 / s,
        );
        c.drawLine(
          Offset(1080.0 * i, 0),
          Offset(1080.0 * i, doc.height),
          Paint()
            ..color = Colors.white
            ..strokeWidth = 1 / s,
        );
      }
      for (final p in doc.layers.where((p) => p.kind == 'video')) {
        c.drawCircle(
          p.box.center,
          54 / s * .3,
          Paint()..color = Colors.black54,
        );
        final o = p.box.center;
        c.drawPath(
          Path()
            ..moveTo(o.dx - 5 / s, o.dy - 8 / s)
            ..lineTo(o.dx + 8 / s, o.dy)
            ..lineTo(o.dx - 5 / s, o.dy + 8 / s)
            ..close(),
          Paint()..color = Colors.white,
        );
      }
    }
    if (stroke.isNotEmpty) {
      c.drawPoints(
        ui.PointMode.polygon,
        stroke,
        Paint()
          ..strokeWidth = 10
          ..color = Colors.black,
      );
    }
    final p = selection;
    if (p != null) {
      c.translate(p.box.center.dx, p.box.center.dy);
      c.rotate(p.angle);
      final box = Rect.fromCenter(center: Offset.zero, width: p.w, height: p.h);
      c.drawRect(
        box,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 / s
          ..color = Colors.black54,
      );
      c.drawRect(
        box,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6 / s
          ..color = accent,
      );
      for (final corner in [
        box.bottomRight,
        box.bottomLeft,
        box.topLeft,
        box.topRight,
      ]) {
        c.drawCircle(corner, 6.5 / s, Paint()..color = Colors.black54);
        c.drawCircle(corner, 5 / s, Paint()..color = Colors.white);
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(Art old) => true;
}

class SlideThumb extends StatelessWidget {
  final Project doc;
  final int slide;
  final Map<String, ui.Image> images;
  final ui.Image? samples;
  const SlideThumb(
    this.doc, {
    super.key,
    this.slide = 0,
    this.images = const {},
    this.samples,
  });
  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1080 / doc.height,
    child: CustomPaint(
      painter: Art(doc, slide: slide, images: images, samples: samples),
    ),
  );
}

class StudioProgress extends StatelessWidget {
  const StudioProgress({super.key});
  @override
  Widget build(BuildContext context) => studioMotion(context)
      ? const LinearProgressIndicator()
      : Semantics(
          liveRegion: true,
          label: 'Loading',
          child: SizedBox(
            height: 2,
            child: ColoredBox(color: Theme.of(context).colorScheme.primary),
          ),
        );
}
