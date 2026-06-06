import 'package:flutter/material.dart';

class ModrixBrandMark extends StatelessWidget {
  const ModrixBrandMark({super.key, this.size = 96, this.color});

  final double size;
  final Color? color;

  static const Color accentColor = Color(0xFF00FF88);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseColor = color ?? theme.colorScheme.primary;

    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _DisplayBrandMarkPainter(
          color: baseColor,
          accentColor: accentColor,
        ),
      ),
    );
  }
}

class _DisplayBrandMarkPainter extends CustomPainter {
  const _DisplayBrandMarkPainter({
    required this.color,
    required this.accentColor,
  });

  final Color color;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.055
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fillPaint = Paint()
      ..color = color.withValues(alpha: 0.12)
      ..style = PaintingStyle.fill;

    final outer = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        size.width * 0.12,
        size.height * 0.18,
        size.width * 0.76,
        size.height * 0.56,
      ),
      Radius.circular(size.width * 0.08),
    );
    canvas.drawRRect(outer, fillPaint);
    canvas.drawRRect(outer, paint);

    final screen = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        size.width * 0.21,
        size.height * 0.29,
        size.width * 0.58,
        size.height * 0.29,
      ),
      Radius.circular(size.width * 0.045),
    );
    canvas.drawRRect(screen, paint);

    canvas.drawLine(
      Offset(size.width * 0.28, size.height * 0.39),
      Offset(size.width * 0.63, size.height * 0.39),
      paint,
    );
    canvas.drawLine(
      Offset(size.width * 0.28, size.height * 0.50),
      Offset(size.width * 0.57, size.height * 0.50),
      paint,
    );

    final standPath = Path()
      ..moveTo(size.width * 0.36, size.height * 0.74)
      ..lineTo(size.width * 0.32, size.height * 0.86)
      ..moveTo(size.width * 0.64, size.height * 0.74)
      ..lineTo(size.width * 0.68, size.height * 0.86)
      ..moveTo(size.width * 0.28, size.height * 0.86)
      ..lineTo(size.width * 0.72, size.height * 0.86);
    canvas.drawPath(standPath, paint);

    canvas.drawCircle(
      Offset(size.width * 0.72, size.height * 0.50),
      size.width * 0.035,
      Paint()..color = accentColor,
    );
  }

  @override
  bool shouldRepaint(covariant _DisplayBrandMarkPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.accentColor != accentColor;
  }
}
