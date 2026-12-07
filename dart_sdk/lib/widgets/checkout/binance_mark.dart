import 'package:flutter/material.dart';

/// The Binance logo for the "Binance" QR option, painted from the same shapes
/// as the JS SDK's SVG (the SDK has no SVG renderer).
class BinanceMark extends StatelessWidget {
  const BinanceMark({super.key, this.size = 18});

  final double size;

  static const yellow = Color(0xFFF3BA2F);

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: const CustomPaint(painter: _BinancePainter()),
      );
}

class _BinancePainter extends CustomPainter {
  const _BinancePainter();

  /// The logo's polygons on its 1024 x 1024 grid.
  static const _shapes = <List<Offset>>[
    // Top chevron.
    [
      Offset(404.9, 468),
      Offset(512, 360.9),
      Offset(619.1, 468.1),
      Offset(681.4, 405.8),
      Offset(512, 236.3),
      Offset(342.6, 405.7),
    ],
    // Bottom chevron.
    [
      Offset(404.9, 556),
      Offset(512, 663.1),
      Offset(619.1, 555.9),
      Offset(681.5, 618.2),
      Offset(512, 787.7),
      Offset(342.6, 618.3),
    ],
    // Left, right and center diamonds.
    [
      Offset(236.3, 512),
      Offset(298.6, 449.7),
      Offset(360.9, 512),
      Offset(298.6, 574.3),
    ],
    [
      Offset(663.1, 512),
      Offset(725.4, 449.7),
      Offset(787.7, 512),
      Offset(725.4, 574.3),
    ],
    [
      Offset(448.8, 512),
      Offset(512, 448.7),
      Offset(575.2, 512),
      Offset(512, 575.3),
    ],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 1024;
    canvas.scale(scale);
    canvas.drawCircle(
      const Offset(512, 512),
      512,
      Paint()..color = BinanceMark.yellow,
    );
    final white = Paint()..color = Colors.white;
    for (final shape in _shapes) {
      canvas.drawPath(Path()..addPolygon(shape, true), white);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
