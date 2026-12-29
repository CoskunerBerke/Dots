import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/dots_motion.dart';
import '../theme/dots_tokens.dart';

/// Sunlit warm parchment backdrop with glacially drifting minimalist cloud
/// silhouettes and quiet 4-point horizon sparkles matching the mockup aesthetic.
class AmbientSkyBackground extends StatefulWidget {
  const AmbientSkyBackground({
    super.key,
    required this.child,
    this.animate = true,
  });

  final Widget child;
  final bool animate;

  @override
  State<AmbientSkyBackground> createState() => _AmbientSkyBackgroundState();
}

class _AmbientSkyBackgroundState extends State<AmbientSkyBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _driftController;

  @override
  void initState() {
    super.initState();
    _driftController = AnimationController(
      vsync: this,
      duration: DotsMotion.ambientCloudDrift,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimationState();
  }

  @override
  void didUpdateWidget(covariant AmbientSkyBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimationState();
  }

  void _syncAnimationState() {
    final bool reducedMotion = MediaQuery.disableAnimationsOf(context);
    final bool shouldAnimate = widget.animate && !reducedMotion;
    if (shouldAnimate && !_driftController.isAnimating) {
      _driftController.repeat();
    } else if (!shouldAnimate && _driftController.isAnimating) {
      _driftController.stop();
    }
  }

  @override
  void dispose() {
    _driftController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool reducedMotion = MediaQuery.disableAnimationsOf(context);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0xFFFDF8EB),
            DotsColors.canvasWarm,
            Color(0xFFFAF1DC),
          ],
          stops: <double>[0.0, 0.55, 1.0],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _driftController,
              builder: (BuildContext context, Widget? _) {
                final double phase =
                    reducedMotion || !widget.animate ? 0.0 : _driftController.value;
                return CustomPaint(
                  painter: _AmbientCloudsPainter(phase: phase),
                  isComplex: false,
                  willChange: widget.animate && !reducedMotion,
                );
              },
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _AmbientCloudsPainter extends CustomPainter {
  const _AmbientCloudsPainter({required this.phase});

  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final double angle = phase * math.pi * 2.0;
    final double driftA = math.sin(angle) * 7.0;
    final double driftB = math.cos(angle) * 5.5;

    final Paint softCloud = Paint()
      ..color = DotsColors.canvasCloudSoft.withOpacity(0.85)
      ..style = PaintingStyle.fill;

    final Paint lightCloud = Paint()
      ..color = DotsColors.canvasCloudLight.withOpacity(0.75)
      ..style = PaintingStyle.fill;

    // Upper-left quiet cloud silhouette
    _drawPuffCloud(
      canvas,
      center: Offset(size.width * 0.11 + driftA, size.height * 0.175),
      scale: (size.width / 390.0).clamp(0.75, 1.25),
      paint: softCloud,
    );

    // Upper-right distant cloud silhouette
    _drawPuffCloud(
      canvas,
      center: Offset(size.width * 0.90 - driftB, size.height * 0.215),
      scale: (size.width / 430.0).clamp(0.7, 1.15),
      paint: softCloud,
    );

    // Subtle upper sunlit accent cloud
    _drawPuffCloud(
      canvas,
      center: Offset(size.width * 0.74 + driftA * 0.6, size.height * 0.095),
      scale: (size.width / 540.0).clamp(0.55, 0.95),
      paint: lightCloud,
    );

    // Bottom rolling horizon clouds (matches mockup bottom cloud bank)
    final double bottomY = size.height;
    final Path backBank = Path()
      ..moveTo(-20, bottomY)
      ..lineTo(-20, bottomY - 72)
      ..quadraticBezierTo(
        size.width * 0.10 + driftB,
        bottomY - 122,
        size.width * 0.26 + driftB,
        bottomY - 82,
      )
      ..quadraticBezierTo(
        size.width * 0.42 + driftA * 0.5,
        bottomY - 108,
        size.width * 0.58 + driftA * 0.5,
        bottomY - 76,
      )
      ..quadraticBezierTo(
        size.width * 0.78 - driftB,
        bottomY - 128,
        size.width + 20,
        bottomY - 74,
      )
      ..lineTo(size.width + 20, bottomY)
      ..close();
    canvas.drawPath(backBank, softCloud);

    final Path frontBank = Path()
      ..moveTo(-20, bottomY)
      ..lineTo(-20, bottomY - 38)
      ..quadraticBezierTo(
        size.width * 0.16 - driftA * 0.5,
        bottomY - 74,
        size.width * 0.36 - driftA * 0.5,
        bottomY - 46,
      )
      ..quadraticBezierTo(
        size.width * 0.56 + driftB * 0.4,
        bottomY - 72,
        size.width * 0.76 + driftB * 0.4,
        bottomY - 44,
      )
      ..quadraticBezierTo(
        size.width * 0.90,
        bottomY - 62,
        size.width + 20,
        bottomY - 34,
      )
      ..lineTo(size.width + 20, bottomY)
      ..close();
    canvas.drawPath(frontBank, lightCloud);

    // Subtle 4-point warm sparkles resting quietly near the bottom clouds
    final Paint sparklePaint = Paint()
      ..color = DotsColors.canvasCloudLight.withOpacity(0.92)
      ..style = PaintingStyle.fill;

    final List<Offset> sparkles = <Offset>[
      Offset(size.width * 0.14, bottomY - 56),
      Offset(size.width * 0.25, bottomY - 26),
      Offset(size.width * 0.77, bottomY - 50),
      Offset(size.width * 0.87, bottomY - 28),
      Offset(size.width * 0.62, bottomY - 20),
    ];

    for (var i = 0; i < sparkles.length; i++) {
      final double twinkle =
          0.75 + 0.25 * math.sin(angle * 2.0 + i * 1.4);
      _drawFourPointSparkle(
        canvas,
        sparkles[i],
        (i.isEven ? 5.2 : 3.8) * twinkle,
        sparklePaint,
      );
    }
  }

  void _drawPuffCloud(
    Canvas canvas, {
    required Offset center,
    required double scale,
    required Paint paint,
  }) {
    final Path path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: center + Offset(0, 6 * scale),
            width: 72 * scale,
            height: 22 * scale,
          ),
          Radius.circular(11 * scale),
        ),
      )
      ..addOval(
        Rect.fromCircle(
          center: center + Offset(-16 * scale, 1 * scale),
          radius: 15 * scale,
        ),
      )
      ..addOval(
        Rect.fromCircle(
          center: center + Offset(2 * scale, -5 * scale),
          radius: 19 * scale,
        ),
      )
      ..addOval(
        Rect.fromCircle(
          center: center + Offset(18 * scale, 2 * scale),
          radius: 13 * scale,
        ),
      );
    canvas.drawPath(path, paint);
  }

  void _drawFourPointSparkle(
    Canvas canvas,
    Offset center,
    double radius,
    Paint paint,
  ) {
    final double inner = radius * 0.28;
    final Path path = Path()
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
  bool shouldRepaint(covariant _AmbientCloudsPainter oldDelegate) {
    return oldDelegate.phase != phase;
  }
}
