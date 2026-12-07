import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Small mark for the "Binance" QR option, in Binance yellow. The same as
/// Nexora POS's.
///
/// Placeholder: swap for the official logo from Binance's brand kit once
/// it's added (in both SDKs and the POS).
class BinanceMark extends StatelessWidget {
  const BinanceMark({super.key, this.size = 18});

  final double size;

  static const yellow = Color(0xFFF0B90B);

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: Center(
          child: Transform.rotate(
            angle: math.pi / 4,
            child: Container(
              width: size * 0.62,
              height: size * 0.62,
              decoration: BoxDecoration(
                color: yellow,
                borderRadius: BorderRadius.circular(size * 0.08),
              ),
              alignment: Alignment.center,
              child: Container(
                width: size * 0.22,
                height: size * 0.22,
                color: Colors.black,
              ),
            ),
          ),
        ),
      );
}
