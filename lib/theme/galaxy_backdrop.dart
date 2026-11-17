import 'dart:math';

import 'package:flutter/material.dart';

/// Dark mode's background: deep space with a blue glow top left, a purple
/// glow on the right and small scattered stars. Painted once, no animation.
class GalaxyBackdrop extends StatelessWidget {
  const GalaxyBackdrop({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(color: Color(0xFF0A0818)),
    child: CustomPaint(painter: const _GalaxyPainter(), child: child),
  );
}

class _GalaxyPainter extends CustomPainter {
  const _GalaxyPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    void glow(Alignment at, double radius, Color color) => canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: at,
          radius: radius,
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(rect),
    );

    glow(const Alignment(-0.7, -0.9), 0.75, const Color(0x552A3A9E)); // blue
    glow(const Alignment(0.95, 0.15), 0.8, const Color(0x55642DB0)); // purple
    glow(const Alignment(0.1, 1.1), 0.7, const Color(0x332E1B6B)); // low haze

    // Fixed seed: the same sky every frame, scaled to the window.
    final random = Random(7);
    final star = Paint();
    for (var i = 0; i < 140; i++) {
      final at = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      final bright = random.nextDouble();
      star.color = Colors.white.withValues(alpha: 0.25 + bright * 0.55);
      canvas.drawCircle(at, bright > 0.9 ? 1.4 : 0.8, star);
    }
  }

  @override
  bool shouldRepaint(_GalaxyPainter oldDelegate) => false;
}
