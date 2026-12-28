// Original vector illustrations stand in for user photos on template cards only.
import 'dart:math' as math;
import 'dart:ui';

void paintPoster(Canvas c, Rect frame, int seed) {
  c.save();
  c.clipRect(frame);
  c.scale(frame.width / 1000, frame.height / 1000);
  final random = math.Random(seed);
  final brush = Paint();
  final colors = const [
    [0xff75bcc5, 0xfff9dc9e, 0xffff6339, 0xff386e70, 0xff182e31],
    [0xff1b133b, 0xffde634d, 0xffffce89, 0xff452840, 0xff161126],
    [0xffede2cf, 0xffad9675, 0xffffebce, 0xff977457, 0xff402c25],
    [0xfff7abb0, 0xfffbe7cc, 0xffc62d24, 0xffc46958, 0xff6e302f],
    [0xffcfdde2, 0xff769abb, 0xffffd962, 0xff406093, 0xff122746],
  ][seed % 5].map(Color.new).toList();
  c.drawRect(
    const Rect.fromLTWH(0, 0, 1000, 1000),
    Paint()
      ..shader = Gradient.linear(
        Offset.zero,
        const Offset(0, 840),
        colors.take(2).toList(),
      ),
  );
  c.drawCircle(
    Offset(300 + random.nextDouble() * 370, 290 + random.nextDouble() * 100),
    140,
    brush..color = colors[2],
  );
  if (seed % 3 == 1) {
    for (int k = 0; k < 2; k++) {
      for (double x = -20; x < 1000; x += 105) {
        final y = 240 + k * 240 + random.nextDouble() * 305;
        c.drawRect(
          Rect.fromLTRB(x, y, x + 108, 1000),
          brush..color = colors[3 + k],
        );
        for (double r = y + 20; r < 1000; r += 38) {
          for (int n = 0; n < 3; n++) {
            if (random.nextDouble() < .41) {
              c.drawRect(
                Rect.fromLTWH(x + 19 + n * 26, r, 10, 18),
                brush..color = colors[2].withValues(alpha: .73),
              );
            }
          }
        }
      }
    }
  } else {
    for (int k = 0; k < 3; k++) {
      final y = 450 + k * 170.0;
      final path = Path()
        ..moveTo(0, 1000)
        ..lineTo(0, y);
      for (double x = 0; x <= 1000; x += 250) {
        path.quadraticBezierTo(
          x + 125,
          y - 220 + random.nextDouble() * 310,
          x + 250,
          y - 135 + random.nextDouble() * 260,
        );
      }
      c.drawPath(
        path
          ..lineTo(1000, 1000)
          ..close(),
        brush..color = k == 1 ? colors[1] : colors[k == 0 ? 3 : 4],
      );
    }
    for (int i = 0; i < 10; i++) {
      final p = Offset(
        60 + random.nextDouble() * 890,
        820 + random.nextDouble() * 180,
      );
      c.drawRect(
        Rect.fromLTWH(p.dx, p.dy, random.nextDouble() * 120, 4),
        brush..color = colors[0].withValues(alpha: .5),
      );
    }
  }
  c.restore();
}
