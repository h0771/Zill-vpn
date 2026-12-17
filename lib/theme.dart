import 'package:flutter/material.dart';

/// ألوان تصميم «Dark Luxe».
class Zc {
  static const bg = Color(0xFF070708);
  static const bg2 = Color(0xFF101014);
  static const card = Color(0xFF17161C);
  static const line = Color(0xFF2A2733);
  static const txt = Color(0xFFF4F1FB);
  static const sub = Color(0xFFA79FB8);
  static const gold = Color(0xFFE8C268);
  static const green = Color(0xFF34D399);
  static const red = Color(0xFFEF4444);
  static const accent = Color(0xFFA855F7);
  static const accent2 = Color(0xFF7C3AED);

  static const ringColors = [
    Color(0xFFA855F7),
    Color(0xFFEC4899),
    Color(0xFF38BDF8),
    Color(0xFFE8C268),
    Color(0xFF7C3AED),
    Color(0xFFA855F7),
  ];
  static const glowColors = [
    Color(0xFFA855F7),
    Color(0xFFEC4899),
    Color(0xFF38BDF8),
    Color(0xFFE8C268),
    Color(0xFFA855F7),
  ];
  static const offColors = [Color(0xFF2A2733), Color(0xFF17161C), Color(0xFF2A2733)];
}

/// الخلفية: ثلاث هالات بنفسجية وذهبية فوق الأسود.
class LuxeBackground extends StatelessWidget {
  final Widget child;
  const LuxeBackground({super.key, required this.child});

  Widget _halo(Alignment a, double r, Color c) => Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: a,
              radius: r,
              colors: [c, c.withValues(alpha: 0)],
              stops: const [0, .6],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(child: ColoredBox(color: Zc.bg)),
        _halo(const Alignment(0.64, -1.24), 1.4, const Color(0x38A855F7)),
        _halo(const Alignment(-1.24, -0.64), 1.2, const Color(0x2E7C3AED)),
        _halo(const Alignment(0, 1.2), 0.9, const Color(0x1AE8C268)),
        child,
      ],
    );
  }
}
