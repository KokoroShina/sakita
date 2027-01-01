import 'dart:math' as math;

import 'package:flutter/material.dart';

/// CustomPainter garis doodle organik halus (`#FFFFFF @ 8%`) pada sudut
/// kanan/bawah seluruh kartu Hero Nusantara Teal agar terasa hidup tanpa
/// mengganggu keterbacaan nominal Rupiah.
class HeroDoodlePainter extends CustomPainter {
  final Color color;
  final double opacity;

  const HeroDoodlePainter({
    this.color = Colors.white,
    this.opacity = 0.08,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final strokePaint = Paint()
      ..color = color.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fillPaint = Paint()
      ..color = color.withValues(alpha: opacity * 1.15)
      ..style = PaintingStyle.fill;

    // 1. Dashed concentric coin rings on top-right / bottom-right corner
    final ringCenter = Offset(size.width - 22, size.height * 0.24);
    _drawDashedCircle(canvas, ringCenter, 46, strokePaint, dashCount: 16);
    _drawDashedCircle(canvas, ringCenter, 28, strokePaint, dashCount: 10);

    // 2. Soft organic squiggle arc near bottom-right edge
    final squiggle = Path();
    final startX = size.width * 0.62;
    final baseY = size.height - 18;
    squiggle.moveTo(startX, baseY);
    squiggle.cubicTo(
      startX + 18,
      baseY - 12,
      startX + 32,
      baseY + 10,
      startX + 52,
      baseY - 6,
    );
    squiggle.cubicTo(
      startX + 68,
      baseY - 18,
      startX + 84,
      baseY + 6,
      size.width - 10,
      baseY - 10,
    );
    canvas.drawPath(squiggle, strokePaint);

    // 3. Two subtle 4-point sparkles on right half
    _drawSparkle(
      canvas,
      Offset(size.width - 78, 22),
      radius: 7.5,
      paint: fillPaint,
    );
    _drawSparkle(
      canvas,
      Offset(size.width - 28, size.height - 34),
      radius: 5.5,
      paint: fillPaint,
    );

    // 4. Tiny dotted accents
    canvas.drawCircle(
      Offset(size.width - 96, size.height * 0.52),
      2.4,
      fillPaint,
    );
    canvas.drawCircle(
      Offset(size.width - 54, size.height - 46),
      2.0,
      strokePaint,
    );
  }

  void _drawDashedCircle(
    Canvas canvas,
    Offset center,
    double radius,
    Paint paint, {
    required int dashCount,
  }) {
    final step = (2 * math.pi) / dashCount;
    final sweep = step * 0.52;
    final rect = Rect.fromCircle(center: center, radius: radius);
    for (var i = 0; i < dashCount; i++) {
      canvas.drawArc(rect, i * step, sweep, false, paint);
    }
  }

  void _drawSparkle(
    Canvas canvas,
    Offset center, {
    required double radius,
    required Paint paint,
  }) {
    final inner = radius * 0.28;
    final path = Path()
      ..moveTo(center.dx, center.dy - radius)
      ..quadraticBezierTo(
        center.dx + inner,
        center.dy - inner,
        center.dx + radius,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx + inner,
        center.dy + inner,
        center.dx,
        center.dy + radius,
      )
      ..quadraticBezierTo(
        center.dx - inner,
        center.dy + inner,
        center.dx - radius,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx - inner,
        center.dy - inner,
        center.dx,
        center.dy - radius,
      )
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant HeroDoodlePainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.opacity != opacity;
  }
}
