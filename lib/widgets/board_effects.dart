import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../models/puzzle_models.dart';
import '../theme/dots_motion.dart';

/// Physics-driven scale pop for a single checkpoint tile (`DotsMotion.tilePop`).
class TilePopEffect {
  TilePopEffect({
    required this.coord,
    this.initialVelocity = 3.2,
  }) : _simulation = SpringSimulation(
          DotsMotion.tilePop,
          -0.06,
          0.0,
          initialVelocity,
        );

  final GridCoord coord;
  final double initialVelocity;
  final SpringSimulation _simulation;
  double elapsedSeconds = 0.0;

  double get scale => (1.0 + _simulation.x(elapsedSeconds)).clamp(0.88, 1.24);

  bool get isDone =>
      elapsedSeconds > 0.65 || _simulation.isDone(elapsedSeconds);
}

/// Expanding soft translucent pastel ring emitted when reaching a checkpoint.
class RingRippleEffect {
  RingRippleEffect({
    required this.coord,
    required this.color,
    this.durationSeconds = 0.44,
  });

  final GridCoord coord;
  final Color color;
  final double durationSeconds;
  double elapsedSeconds = 0.0;

  double get progress => (elapsedSeconds / durationSeconds).clamp(0.0, 1.0);

  bool get isDone => elapsedSeconds >= durationSeconds;
}

/// Tiny warm matte sparkle bursting gently outward from a hit checkpoint.
class SparkleParticle {
  SparkleParticle({
    required this.originCoord,
    required this.angle,
    required this.maxDistanceFactor,
    required this.radius,
    required this.color,
    this.durationSeconds = 0.46,
  });

  final GridCoord originCoord;
  final double angle;
  final double maxDistanceFactor;
  final double radius;
  final Color color;
  final double durationSeconds;
  double elapsedSeconds = 0.0;

  double get progress => (elapsedSeconds / durationSeconds).clamp(0.0, 1.0);

  bool get isDone => elapsedSeconds >= durationSeconds;
}

/// Rubbery damped horizontal wiggle on wrong-order checkpoint attempt.
class TileWiggleEffect {
  TileWiggleEffect({
    required this.coord,
  }) : _simulation = SpringSimulation(
          DotsMotion.gentleBump,
          1.0,
          0.0,
          -14.0,
        );

  final GridCoord coord;
  final SpringSimulation _simulation;
  double elapsedSeconds = 0.0;

  /// Horizontal offset in pixels (amplitude ~5.5px).
  double get dx => _simulation.x(elapsedSeconds) * 5.5;

  bool get isDone =>
      elapsedSeconds > 0.48 || _simulation.isDone(elapsedSeconds);
}

/// Friendly golden double-pulse halo guiding the player's eye to the expected tile.
class ExpectedPulseEffect {
  ExpectedPulseEffect({
    required this.coord,
    this.durationSeconds = 0.92,
  });

  final GridCoord coord;
  final double durationSeconds;
  double elapsedSeconds = 0.0;

  double get intensity {
    final double p = (elapsedSeconds / durationSeconds).clamp(0.0, 1.0);
    // Two calm sine waves that smoothly decay to zero.
    final double wave = math.sin(p * math.pi * 2.0).abs();
    return wave * (1.0 - p * 0.45);
  }

  bool get isDone => elapsedSeconds >= durationSeconds;
}

/// Soft rubber-band tug of the leading ribbon tip toward a blocked edge.
class BlockedNudgeEffect {
  BlockedNudgeEffect({
    required this.direction,
  }) : _simulation = SpringSimulation(
          DotsMotion.gentleBump,
          0.0,
          0.0,
          18.0,
        );

  /// Normalized unit vector from head toward blocked target.
  final Offset direction;
  final SpringSimulation _simulation;
  double elapsedSeconds = 0.0;

  Offset get offset => direction * (_simulation.x(elapsedSeconds) * 4.5);

  bool get isDone =>
      elapsedSeconds > 0.34 || _simulation.isDone(elapsedSeconds);
}

/// Gentle warm paper confetti petal released during the victory cascade.
class VictoryPetal {
  VictoryPetal({
    required this.originNormalized,
    required this.velocityNormalized,
    required this.color,
    required this.width,
    required this.height,
    required this.rotation,
    required this.spinRate,
    required this.swayPhase,
    required this.delaySeconds,
    this.durationSeconds = 1.65,
  });

  /// Starting point in board-normalized `[0..1, 0..1]` space.
  final Offset originNormalized;
  final Offset velocityNormalized;
  final Color color;
  final double width;
  final double height;
  final double rotation;
  final double spinRate;
  final double swayPhase;
  final double delaySeconds;
  final double durationSeconds;

  double elapsedSeconds = 0.0;

  double get activeTime => elapsedSeconds - delaySeconds;

  bool get isStarted => activeTime >= 0.0;

  double get progress =>
      isStarted ? (activeTime / durationSeconds).clamp(0.0, 1.0) : 0.0;

  bool get isDone => activeTime >= durationSeconds;
}
