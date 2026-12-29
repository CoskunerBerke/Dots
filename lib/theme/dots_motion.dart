import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

/// Second-order harmonic oscillator springs and timing choreography from
/// `docs/DESIGN_RESEARCH.md` (c = 2 * zeta * sqrt(m * k)).
abstract final class DotsMotion {
  /// Playful crisp tactile pop on checkpoint hit (zeta=0.62, ~8.4% overshoot).
  static const SpringDescription tilePop = SpringDescription(
    mass: 1.0,
    stiffness: 420.0,
    damping: 25.41,
  );

  /// Smooth liquid ribbon extension & retract (zeta=0.78, ~2.0% overshoot).
  static const SpringDescription pathElastic = SpringDescription(
    mass: 1.0,
    stiffness: 340.0,
    damping: 28.76,
  );

  /// Lush joyful ripple wave on level victory (zeta=0.58, ~10.7% overshoot).
  static const SpringDescription celebrationWave = SpringDescription(
    mass: 1.0,
    stiffness: 260.0,
    damping: 18.70,
  );

  /// Playful rubbery horizontal snap-back on wrong order / blocked move (zeta=0.50).
  static const SpringDescription gentleBump = SpringDescription(
    mass: 1.0,
    stiffness: 520.0,
    damping: 22.80,
  );

  /// Crisp 3D keycap depression & rebound (zeta=0.82, ~1.1% overshoot).
  static const SpringDescription buttonPress = SpringDescription(
    mass: 1.0,
    stiffness: 480.0,
    damping: 35.93,
  );

  /// Calm critically-leaning modal / win card glide (zeta=0.88, ~0.3% overshoot).
  static const SpringDescription sheetModal = SpringDescription(
    mass: 1.0,
    stiffness: 280.0,
    damping: 29.45,
  );

  // Durations & staggers
  static const Duration cellTintFade = Duration(milliseconds: 160);
  static const Duration ribbonStepLerp = Duration(milliseconds: 95);
  static const Duration tilePopDuration = Duration(milliseconds: 360);
  static const Duration gentleBumpDuration = Duration(milliseconds: 320);
  static const Duration winWaveStagger = Duration(milliseconds: 42);
  static const Duration winModalDelay = Duration(milliseconds: 550);
  static const Duration activeHaloBreath = Duration(milliseconds: 1800);
  static const Duration ambientCloudDrift = Duration(seconds: 34);
  static const Duration toastVisibleDuration = Duration(milliseconds: 1900);

  // Standard fallback curves for implicit widgets
  static const Curve calmOut = Curves.easeOutCubic;
  static const Curve gentleInOut = Curves.easeInOutSine;
  static const Curve softPop = Curves.easeOutBack;
}

/// Bridges a [SpringDescription] into Flutter's [Curve] API for smooth
/// spring-based widget transitions.
class DotsSpringCurve extends Curve {
  DotsSpringCurve(
    this.spring, {
    double durationSeconds = 0.45,
  }) : _simulation = SpringSimulation(spring, 0.0, 1.0, 0.0),
       _durationSeconds = durationSeconds;

  final SpringDescription spring;
  final SpringSimulation _simulation;
  final double _durationSeconds;

  @override
  double transformInternal(double t) {
    if (t <= 0.0) {
      return 0.0;
    }
    if (t >= 1.0) {
      return 1.0;
    }
    return _simulation.x(t * _durationSeconds);
  }
}
