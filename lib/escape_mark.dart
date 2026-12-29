import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'motion.dart';

const appName = 'Escape';
const escapeBlack = Color(0xff0b0b0b);
const escapeSilver = Color(0xff929292);
const escapeWhite = Color(0xfffafafa);
const escapeSun = Color(0xffffcd61);

// The same window is cut into the icon and used to reveal Home.
final escapeWindow = Path()
  ..moveTo(-19, 27)
  ..lineTo(-19, 3)
  ..arcToPoint(const Offset(35, 3), radius: const Radius.circular(27))
  ..lineTo(35, 27)
  ..quadraticBezierTo(35, 30, 32, 30)
  ..lineTo(-16, 30)
  ..quadraticBezierTo(-19, 30, -19, 27)
  ..close();

/// Two photo cards slide together around a sunrise.
class EscapeMarkPainter extends CustomPainter {
  const EscapeMarkPainter({required this.progress});

  final double progress;

  static final _back = RRect.fromLTRBR(
    -49,
    -37,
    27,
    38,
    const Radius.circular(9),
  );
  static final _front = RRect.fromLTRBR(
    -32,
    -41,
    48,
    42,
    const Radius.circular(10),
  );
  static final _hill = Path()
    ..moveTo(-20, 26)
    ..quadraticBezierTo(-1, 28, 12, 16)
    ..quadraticBezierTo(23, 6, 36, 10)
    ..lineTo(36, 31)
    ..lineTo(-20, 31)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.shortestSide / 144);

    final rear = const Interval(
      0,
      .76,
      curve: studioSpring,
    ).transform(progress);
    if (rear > 0) {
      canvas.save();
      canvas.translate(-14 * (1 - rear), 8 * (1 - rear));
      canvas.rotate(-math.pi / 12 * (1.6 - .6 * rear));
      canvas.scale(.86 + .14 * rear, .86 + .14 * rear);
      canvas.drawRRect(
        _back,
        Paint()..color = escapeSilver.withValues(alpha: rear),
      );
      canvas.restore();
    }

    final front = const Interval(
      .11,
      .92,
      curve: studioSpring,
    ).transform(progress);
    if (front > 0) {
      canvas.save();
      canvas.translate(16 * (1 - front), 9 * (1 - front));
      canvas.scale(.84 + .16 * front, .84 + .16 * front);
      canvas.drawRRect(
        _front,
        Paint()..color = escapeWhite.withValues(alpha: front),
      );
      canvas.clipPath(escapeWindow);
      canvas.drawPath(
        escapeWindow,
        Paint()..color = escapeBlack.withValues(alpha: front),
      );
      canvas.drawPath(
        _hill,
        Paint()..color = escapeSilver.withValues(alpha: front),
      );
      canvas.restore();
    }

    final sun = const Interval(.26, 1, curve: studioSpring).transform(progress);
    canvas.drawCircle(
      Offset(7 * sun, -4 * sun),
      12 - 3 * sun,
      Paint()..color = escapeSun,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(EscapeMarkPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
