import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The shapes of the application's mark, in a 76 × 88 box: a frame, and a
/// door standing open in it.
///
/// It is drawn in two places that cannot share code — here, and on the page
/// the browser shows before the application has arrived (`web/index.html`) —
/// and is one mark; `test/app/the_logo_test.dart` holds the page to these.
abstract final class LogoShapes {
  static const box = Size(76, 88);

  static const frame = Rect.fromLTWH(4, 4, 68, 80);
  static const frameRound = 8.0;
  static const frameWidth = 6.0;

  /// The door, from the hinge round.
  static const door = [
    Offset(14, 14),
    Offset(47, 24),
    Offset(47, 64),
    Offset(14, 74),
  ];
}

/// The application's mark, painted.
class BrandLogoPainter extends CustomPainter {
  const BrandLogoPainter();

  static const frameColour = Color(0xFFFFFFFF);
  static const doorColour = AppTheme.accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(
        size.width / LogoShapes.box.width,
        size.height / LogoShapes.box.height,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          LogoShapes.frame,
          const Radius.circular(LogoShapes.frameRound),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = LogoShapes.frameWidth
          ..color = frameColour,
      )
      ..drawPath(
        Path()..addPolygon(LogoShapes.door, true),
        Paint()..color = doorColour,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(BrandLogoPainter old) => false;
}

/// The mark, [size] high.
class BrandLogo extends StatelessWidget {
  final double size;

  const BrandLogo({super.key, required this.size});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(size * LogoShapes.box.width / LogoShapes.box.height, size),
    painter: const BrandLogoPainter(),
  );
}
