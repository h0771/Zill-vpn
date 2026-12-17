import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'theme.dart';

enum RingMode { off, connecting, on }

/// الحلقة الملوّنة الدوّارة حول زر التشغيل (مثل التصميم).
class PowerRing extends StatefulWidget {
  final RingMode mode;
  final Widget child;
  const PowerRing({super.key, required this.mode, required this.child});

  @override
  State<PowerRing> createState() => _PowerRingState();
}

class _PowerRingState extends State<PowerRing> with TickerProviderStateMixin {
  late final AnimationController _spin =
      AnimationController(vsync: this, duration: const Duration(seconds: 4));
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2400));
  late final AnimationController _breathe = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void initState() {
    super.initState();
    _apply();
  }

  @override
  void didUpdateWidget(covariant PowerRing old) {
    super.didUpdateWidget(old);
    if (old.mode != widget.mode) _apply();
  }

  void _apply() {
    switch (widget.mode) {
      case RingMode.off:
        _spin.stop();
        _pulse.reset();
        _breathe.reset();
      case RingMode.connecting:
        _spin.duration = const Duration(milliseconds: 1300);
        _spin.repeat();
        _pulse.reset();
        _breathe.reset();
      case RingMode.on:
        _spin.duration = const Duration(seconds: 4);
        _spin.repeat();
        _pulse.repeat();
        _breathe.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    _pulse.dispose();
    _breathe.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 262,
      height: 262,
      child: AnimatedBuilder(
        animation: Listenable.merge([_spin, _pulse, _breathe]),
        builder: (context, child) {
          final mode = widget.mode;
          final angle = _spin.value * 2 * math.pi;
          final glow = switch (mode) {
            RingMode.off => 0.0,
            RingMode.connecting => 0.55,
            RingMode.on => 0.45 + 0.4 * _breathe.value,
          };
          final p = _pulse.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              // الهالة المضيئة خلف الحلقة
              AnimatedOpacity(
                opacity: glow,
                duration: const Duration(milliseconds: 500),
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                  child: Transform.rotate(
                    angle: angle,
                    child: Container(
                      width: 258,
                      height: 258,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: SweepGradient(colors: Zc.glowColors),
                      ),
                    ),
                  ),
                ),
              ),
              // الحلقة الملوّنة
              CustomPaint(
                size: const Size(230, 230),
                painter: _RingPainter(angle: angle, mode: mode),
              ),
              // النبضة
              if (mode == RingMode.on)
                Opacity(
                  opacity: 0.7 * (1 - p),
                  child: Transform.scale(
                    scale: 0.92 + 0.26 * p,
                    child: Container(
                      width: 202,
                      height: 202,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: Zc.accent.withValues(alpha: .35)),
                      ),
                    ),
                  ),
                ),
              child!,
            ],
          );
        },
        child: widget.child,
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double angle;
  final RingMode mode;
  _RingPainter({required this.angle, required this.mode});

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 11.0;
    final c = size.center(Offset.zero);
    final r = size.width / 2 - stroke / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    final off = mode == RingMode.off;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..shader = SweepGradient(
        colors: (off ? Zc.offColors : Zc.ringColors)
            .map((x) => x.withValues(alpha: off ? .6 : 1))
            .toList(),
        transform: GradientRotation(off ? 210 * math.pi / 180 : angle),
      ).createShader(rect);
    canvas.drawCircle(c, r, paint);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.angle != angle || o.mode != mode;
}
