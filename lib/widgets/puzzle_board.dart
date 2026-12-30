import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';

import '../engine/game_controller.dart';
import '../models/puzzle_models.dart';
import '../theme/dots_motion.dart';
import '../theme/dots_theme.dart';
import '../theme/dots_tokens.dart';
import 'board_effects.dart';

/// Interactive 60-120fps Dots puzzle board featuring a 3D beveled frame,
/// 22% pastel cell tint washes, continuous rainbow gradient ribbon, live
/// elastic finger-follow tip, 3D-extruded checkpoint blocks, spring physics,
/// smart hint illumination, and victory cascade celebration.
class PuzzleBoard extends StatefulWidget {
  const PuzzleBoard({
    super.key,
    required this.controller,
    required this.boardSize,
    this.enableAmbientAnimations = true,
    this.onInteractionStart,
  });

  final GameController controller;
  final double boardSize;
  final bool enableAmbientAnimations;
  final VoidCallback? onInteractionStart;

  @override
  State<PuzzleBoard> createState() => _PuzzleBoardState();
}

class _PuzzleBoardState extends State<PuzzleBoard>
    with TickerProviderStateMixin {
  static const double _framePadding = 10.0;
  static const double _frameBorderWidth = 1.2;
  static const double _frameLipHeight = 4.5;
  static const double _frameRadius = 22.0;
  static const double _trayRadius = 14.0;

  late final AnimationController _ambientController;
  late final Ticker _effectTicker;
  StreamSubscription<MoveEvent>? _eventSub;

  Duration? _lastTickElapsed;

  // Pointer & drag tracking (single-finger zero-slop input)
  int? _activePointerId;
  Offset? _lastPointerLocal;
  Offset? _liveDragLocal;
  GridCoord? _lastSubmittedCoord;
  GridCoord? _beganBlockedOnCoord;

  // Smooth visual interpolators & physics effects
  final Map<GridCoord, double> _cellTintAlphas = <GridCoord, double>{};
  final Map<GridCoord, Color> _lastCellColors = <GridCoord, Color>{};
  final List<TilePopEffect> _tilePops = <TilePopEffect>[];
  final List<RingRippleEffect> _ringRipples = <RingRippleEffect>[];
  final List<SparkleParticle> _sparkles = <SparkleParticle>[];
  final List<TileWiggleEffect> _wiggles = <TileWiggleEffect>[];
  final List<ExpectedPulseEffect> _expectedPulses = <ExpectedPulseEffect>[];
  BlockedNudgeEffect? _blockedNudge;

  // Elastic ribbon head (in normalized grid cell coordinates: col+0.5, row+0.5)
  Offset? _visualTipGrid;
  Offset _elasticPullPixels = Offset.zero;

  // Victory cascade wave & paper confetti
  double? _victoryWaveElapsed;
  final List<VictoryPetal> _victoryPetals = <VictoryPetal>[];

  // Cached TextPainters for numerals to keep 120fps painting allocation-free
  final Map<String, TextPainter> _numeralCache = <String, TextPainter>{};

  // Monotonic paint version counter for CustomPainter diffing
  int _paintVersion = 0;

  final math.Random _rng = math.Random(42);

  @override
  void initState() {
    super.initState();
    _ambientController = AnimationController(
      vsync: this,
      duration: DotsMotion.activeHaloBreath,
    );

    _effectTicker = createTicker(_onEffectTick);
    _attachController(widget.controller);
    _syncVisualsFromController(snap: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAmbientAnimation();
  }

  @override
  void didUpdateWidget(covariant PuzzleBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _detachController(oldWidget.controller);
      _attachController(widget.controller);
      _resetAllEffects(snapToStart: true);
      _paintVersion++;
    }
    _syncAmbientAnimation();
  }

  void _syncAmbientAnimation() {
    final bool reducedMotion = MediaQuery.disableAnimationsOf(context);
    final bool shouldAnimate =
        widget.enableAmbientAnimations &&
        !reducedMotion &&
        !widget.controller.isCompleted;
    if (shouldAnimate && !_ambientController.isAnimating) {
      _ambientController.repeat();
    } else if (!shouldAnimate && _ambientController.isAnimating) {
      _ambientController.stop();
    }
  }

  @override
  void dispose() {
    _detachController(widget.controller);
    _effectTicker.dispose();
    _ambientController.dispose();
    for (final TextPainter painter in _numeralCache.values) {
      painter.dispose();
    }
    _numeralCache.clear();
    super.dispose();
  }

  void _attachController(GameController controller) {
    controller.addListener(_onControllerChanged);
    _eventSub = controller.events.listen(_onMoveEvent);
  }

  void _detachController(GameController controller) {
    controller.removeListener(_onControllerChanged);
    unawaited(_eventSub?.cancel());
    _eventSub = null;
  }

  void _onControllerChanged() {
    if (!mounted) return;
    _syncVisualsFromController(snap: false);
    if (widget.controller.isCompleted) {
      _activePointerId = null;
      _liveDragLocal = null;
      _lastPointerLocal = null;
    }
    _syncAmbientAnimation();
    _ensureTickerActive();
    setState(() {
      _paintVersion++;
    });
  }

  void _onMoveEvent(MoveEvent event) {
    if (!mounted) return;
    final GameController ctrl = widget.controller;
    final PuzzleLevel level = ctrl.level;

    switch (event.type) {
      case MoveEventType.levelLoaded:
      case MoveEventType.reset:
        _resetAllEffects(snapToStart: true);
      case MoveEventType.checkpointHit:
        final GridCoord? coord = event.coord;
        final int cpNum = event.checkpointNumber ?? 1;
        if (coord != null) {
          final Color color = DotsColors.checkpoint(cpNum).face;
          _spawnCheckpointCelebration(coord, color, intensity: 1.0);
        }
      case MoveEventType.wrongOrder:
        final GridCoord? coord = event.coord;
        if (coord != null) {
          _wiggles.removeWhere((TileWiggleEffect w) => w.coord == coord);
          _wiggles.add(TileWiggleEffect(coord: coord));
        }
        final int? expected = event.expectedCheckpoint;
        if (expected != null &&
            expected >= 1 &&
            expected <= level.maxNumber) {
          final GridCoord expectedCoord = level.coordOf(expected);
          _expectedPulses.removeWhere(
            (ExpectedPulseEffect e) => e.coord == expectedCoord,
          );
          _expectedPulses.add(ExpectedPulseEffect(coord: expectedCoord));
        }
      case MoveEventType.blocked:
        final GridCoord? target = event.coord;
        if (target != null) {
          final GridCoord head = ctrl.head;
          final double dx = (target.col - head.col).toDouble();
          final double dy = (target.row - head.row).toDouble();
          final double mag = math.sqrt(dx * dx + dy * dy);
          if (mag > 0.001) {
            _blockedNudge = BlockedNudgeEffect(
              direction: Offset(dx / mag, dy / mag),
            );
          }
        }
      case MoveEventType.reachedEndIncomplete:
        final GridCoord? coord = event.coord;
        if (coord != null) {
          _tilePops.add(TilePopEffect(coord: coord, initialVelocity: 1.8));
        }
      case MoveEventType.levelWon:
        final GridCoord? coord = event.coord;
        final int cpNum = event.checkpointNumber ?? level.maxNumber;
        if (coord != null) {
          final Color color = DotsColors.checkpoint(cpNum).face;
          _spawnCheckpointCelebration(coord, color, intensity: 1.35);
        }
        _startVictoryCelebration(ctrl);
      case MoveEventType.stepForward:
      case MoveEventType.stepBack:
      case MoveEventType.hintApplied:
        break;
    }

    _ensureTickerActive();
    setState(() {
      _paintVersion++;
    });
  }

  void _spawnCheckpointCelebration(
    GridCoord coord,
    Color color, {
    required double intensity,
  }) {
    _tilePops.removeWhere((TilePopEffect p) => p.coord == coord);
    _tilePops.add(
      TilePopEffect(coord: coord, initialVelocity: 3.1 * intensity),
    );
    _ringRipples.add(
      RingRippleEffect(
        coord: coord,
        color: color,
        durationSeconds: 0.44,
      ),
    );

    final int count = intensity > 1.1 ? 8 : 6;
    final double baseOffset = _rng.nextDouble() * math.pi * 2.0;
    for (var i = 0; i < count; i++) {
      final double angle =
          baseOffset + (i * math.pi * 2.0 / count) + (_rng.nextDouble() - 0.5) * 0.35;
      _sparkles.add(
        SparkleParticle(
          originCoord: coord,
          angle: angle,
          maxDistanceFactor: (0.42 + _rng.nextDouble() * 0.22) * intensity,
          radius: (2.6 + _rng.nextDouble() * 1.8) * (intensity > 1.1 ? 1.15 : 1.0),
          color: i.isEven ? color : DotsColors.hintGlow,
          durationSeconds: 0.42 + _rng.nextDouble() * 0.14,
        ),
      );
    }
  }

  void _startVictoryCelebration(GameController controller) {
    _victoryWaveElapsed = 0.0;
    _victoryPetals.clear();

    final PuzzleLevel level = controller.level;
    final List<Color> palette = <Color>[
      for (var n = 1; n <= level.maxNumber; n++) DotsColors.checkpoint(n).face,
    ];

    const int petalCount = 34;
    for (var i = 0; i < petalCount; i++) {
      final double startX = 0.10 + _rng.nextDouble() * 0.80;
      final double startY = 0.22 + _rng.nextDouble() * 0.56;
      final double vx = (_rng.nextDouble() - 0.5) * 0.44;
      final double vy = -(0.32 + _rng.nextDouble() * 0.42);
      _victoryPetals.add(
        VictoryPetal(
          originNormalized: Offset(startX, startY),
          velocityNormalized: Offset(vx, vy),
          color: palette[i % palette.length],
          width: 6.0 + _rng.nextDouble() * 4.5,
          height: 3.4 + _rng.nextDouble() * 2.8,
          rotation: _rng.nextDouble() * math.pi * 2.0,
          spinRate: (_rng.nextDouble() - 0.5) * 6.5,
          swayPhase: _rng.nextDouble() * math.pi * 2.0,
          delaySeconds: 0.08 + _rng.nextDouble() * 0.34,
          durationSeconds: 1.45 + _rng.nextDouble() * 0.55,
        ),
      );
    }
  }

  void _resetAllEffects({required bool snapToStart}) {
    _activePointerId = null;
    _lastPointerLocal = null;
    _liveDragLocal = null;
    _lastSubmittedCoord = null;
    _beganBlockedOnCoord = null;
    _tilePops.clear();
    _ringRipples.clear();
    _sparkles.clear();
    _wiggles.clear();
    _expectedPulses.clear();
    _blockedNudge = null;
    _victoryWaveElapsed = null;
    _victoryPetals.clear();
    _cellTintAlphas.clear();
    _lastCellColors.clear();
    _syncVisualsFromController(snap: snapToStart);
  }

  void _syncVisualsFromController({required bool snap}) {
    final GameController ctrl = widget.controller;
    final List<GridCoord> path = ctrl.path;
    final List<Color> pathColors = _computePathColors(ctrl.level, path);

    for (var i = 0; i < path.length; i++) {
      final GridCoord coord = path[i];
      _lastCellColors[coord] = pathColors[i];
      if (snap) {
        _cellTintAlphas[coord] = 1.0;
      } else {
        _cellTintAlphas.putIfAbsent(coord, () => 0.0);
      }
    }

    if (snap) {
      _cellTintAlphas.removeWhere((GridCoord c, double _) => !ctrl.visitedCells.contains(c));
      final GridCoord head = ctrl.head;
      _visualTipGrid = Offset(head.col + 0.5, head.row + 0.5);
      _elasticPullPixels = Offset.zero;
    } else if (_visualTipGrid == null) {
      final GridCoord head = ctrl.head;
      _visualTipGrid = Offset(head.col + 0.5, head.row + 0.5);
    }
  }

  void _ensureTickerActive() {
    if (!_effectTicker.isActive && _hasActiveEffects()) {
      _lastTickElapsed = null;
      _effectTicker.start();
    }
  }

  bool _hasActiveEffects() {
    if (_tilePops.isNotEmpty ||
        _ringRipples.isNotEmpty ||
        _sparkles.isNotEmpty ||
        _wiggles.isNotEmpty ||
        _expectedPulses.isNotEmpty ||
        _blockedNudge != null ||
        _victoryPetals.isNotEmpty) {
      return true;
    }

    if (_victoryWaveElapsed != null) {
      final double waveEnd =
          widget.controller.path.length *
              (DotsMotion.winWaveStagger.inMilliseconds / 1000.0) +
          0.65;
      if (_victoryWaveElapsed! < waveEnd) {
        return true;
      }
    }

    final Set<GridCoord> visited = widget.controller.visitedCells;
    for (final MapEntry<GridCoord, double> entry in _cellTintAlphas.entries) {
      final double target = visited.contains(entry.key) ? 1.0 : 0.0;
      if ((entry.value - target).abs() > 0.008) {
        return true;
      }
    }

    final GridCoord head = widget.controller.head;
    final Offset headGrid = Offset(head.col + 0.5, head.row + 0.5);
    if (_visualTipGrid != null && (_visualTipGrid! - headGrid).distance > 0.004) {
      return true;
    }
    final Offset targetElastic = _computeTargetElasticPull();
    if ((_elasticPullPixels - targetElastic).distance > 0.25) {
      return true;
    }
    return false;
  }

  void _onEffectTick(Duration elapsed) {
    final double dt = _lastTickElapsed == null
        ? 1 / 60
        : ((elapsed - _lastTickElapsed!).inMicroseconds / 1000000.0)
            .clamp(0.001, 0.05);
    _lastTickElapsed = elapsed;

    // 1. Advance cell pastel tint fades (160ms fade-in, 140ms fade-out)
    final Set<GridCoord> visited = widget.controller.visitedCells;
    final List<GridCoord> toRemove = <GridCoord>[];
    for (final GridCoord coord in _cellTintAlphas.keys.toList()) {
      final double current = _cellTintAlphas[coord] ?? 0.0;
      final bool isVisited = visited.contains(coord);
      if (isVisited) {
        final double next = (current + dt / 0.16).clamp(0.0, 1.0);
        _cellTintAlphas[coord] = next;
      } else {
        final double next = (current - dt / 0.14).clamp(0.0, 1.0);
        if (next <= 0.004) {
          toRemove.add(coord);
        } else {
          _cellTintAlphas[coord] = next;
        }
      }
    }
    for (final GridCoord coord in toRemove) {
      _cellTintAlphas.remove(coord);
      _lastCellColors.remove(coord);
    }

    // 2. Smoothly interpolate visual ribbon head toward logical head
    final GridCoord head = widget.controller.head;
    final Offset targetGrid = Offset(head.col + 0.5, head.row + 0.5);
    if (_visualTipGrid == null) {
      _visualTipGrid = targetGrid;
    } else {
      final double alpha = 1.0 - math.exp(-dt * 24.0);
      _visualTipGrid = Offset.lerp(_visualTipGrid!, targetGrid, alpha);
      if ((_visualTipGrid! - targetGrid).distance < 0.004) {
        _visualTipGrid = targetGrid;
      }
    }

    // 3. Smoothly pull/release magnetic elastic drag tip
    final Offset targetElastic = _computeTargetElasticPull();
    final double pullRate = _activePointerId != null ? 24.0 : 18.0;
    final double pullAlpha = 1.0 - math.exp(-dt * pullRate);
    _elasticPullPixels =
        Offset.lerp(_elasticPullPixels, targetElastic, pullAlpha) ??
            Offset.zero;
    if (_activePointerId == null && _elasticPullPixels.distance < 0.2) {
      _elasticPullPixels = Offset.zero;
    }

    // 4. Advance spring & particle effects
    for (final TilePopEffect pop in _tilePops) {
      pop.elapsedSeconds += dt;
    }
    _tilePops.removeWhere((TilePopEffect p) => p.isDone);

    for (final RingRippleEffect ripple in _ringRipples) {
      ripple.elapsedSeconds += dt;
    }
    _ringRipples.removeWhere((RingRippleEffect r) => r.isDone);

    for (final SparkleParticle s in _sparkles) {
      s.elapsedSeconds += dt;
    }
    _sparkles.removeWhere((SparkleParticle s) => s.isDone);

    for (final TileWiggleEffect w in _wiggles) {
      w.elapsedSeconds += dt;
    }
    _wiggles.removeWhere((TileWiggleEffect w) => w.isDone);

    for (final ExpectedPulseEffect e in _expectedPulses) {
      e.elapsedSeconds += dt;
    }
    _expectedPulses.removeWhere((ExpectedPulseEffect e) => e.isDone);

    if (_blockedNudge != null) {
      _blockedNudge!.elapsedSeconds += dt;
      if (_blockedNudge!.isDone) {
        _blockedNudge = null;
      }
    }

    // 5. Victory cascade wave & paper petals
    if (_victoryWaveElapsed != null) {
      _victoryWaveElapsed = _victoryWaveElapsed! + dt;
    }
    for (final VictoryPetal petal in _victoryPetals) {
      petal.elapsedSeconds += dt;
    }
    _victoryPetals.removeWhere((VictoryPetal p) => p.isDone);

    if (!_hasActiveEffects()) {
      _effectTicker.stop();
      _lastTickElapsed = null;
    }

    if (mounted) {
      setState(() {
        _paintVersion++;
      });
    }
  }

  double get _innerGridDimension =>
      (widget.boardSize - (_framePadding + _frameBorderWidth) * 2)
          .clamp(120.0, 640.0);

  double _cellSizeFor(PuzzleLevel level) {
    final int maxDim = math.max(level.rows, level.cols);
    return _innerGridDimension / maxDim;
  }

  Offset _boardOriginFor(PuzzleLevel level) {
    final double cellSize = _cellSizeFor(level);
    final double gridW = cellSize * level.cols;
    final double gridH = cellSize * level.rows;
    return Offset(
      (_innerGridDimension - gridW) / 2.0,
      (_innerGridDimension - gridH) / 2.0,
    );
  }

  Offset _computeTargetElasticPull() {
    if (_activePointerId == null ||
        _liveDragLocal == null ||
        widget.controller.isCompleted) {
      return Offset.zero;
    }
    final PuzzleLevel level = widget.controller.level;
    final double cellSize = _cellSizeFor(level);
    final Offset origin = _boardOriginFor(level);
    final GridCoord head = widget.controller.head;
    final Offset headPx = Offset(
      origin.dx + (head.col + 0.5) * cellSize,
      origin.dy + (head.row + 0.5) * cellSize,
    );
    final Offset delta = _liveDragLocal! - headPx;
    final double dist = delta.distance;
    if (dist < 1.5) {
      return Offset.zero;
    }
    final double maxPull = cellSize * 0.21;
    // Soft rubbery asymptote so pulling feels elastic and magnetic
    final double pullMag = maxPull * (1.0 - math.exp(-dist / (cellSize * 0.55)));
    return (delta / dist) * pullMag;
  }

  GridCoord? _hitTestCell(
    Offset localPosition, {
    required bool allowEdgeSlop,
    required bool applyCornerDeadzone,
  }) {
    final PuzzleLevel level = widget.controller.level;
    final double cellSize = _cellSizeFor(level);
    final Offset origin = _boardOriginFor(level);
    final double gridW = cellSize * level.cols;
    final double gridH = cellSize * level.rows;

    final double slop = allowEdgeSlop ? 12.0 : 4.0;
    final double relX = localPosition.dx - origin.dx;
    final double relY = localPosition.dy - origin.dy;

    if (relX < -slop ||
        relY < -slop ||
        relX > gridW + slop ||
        relY > gridH + slop) {
      return null;
    }

    final double clampedX = relX.clamp(0.0, gridW - 0.001);
    final double clampedY = relY.clamp(0.0, gridH - 0.001);
    final int col = (clampedX / cellSize).floor().clamp(0, level.cols - 1);
    final int row = (clampedY / cellSize).floor().clamp(0, level.rows - 1);
    final GridCoord candidate = GridCoord(row, col);

    if (applyCornerDeadzone && _lastSubmittedCoord != null) {
      final GridCoord head = widget.controller.head;
      final double fx = (clampedX - col * cellSize) / cellSize;
      final double fy = (clampedY - row * cellSize) / cellSize;

      // Only guard interior grid seams so outer board perimeter swipes are
      // never blocked. Orthogonal moves stay ultra-responsive (ignoring outer
      // edges and only softening exact interior corner vertices); diagonal
      // corner-cuts require stepping slightly clear of interior seams.
      final bool isOrthogonal = head.isOrthogonallyAdjacentTo(candidate);
      final double margin = isOrthogonal ? 0.06 : 0.15;
      final bool nearInteriorX =
          (col > 0 && fx < margin) || (col < level.cols - 1 && fx > 1.0 - margin);
      final bool nearInteriorY =
          (row > 0 && fy < margin) || (row < level.rows - 1 && fy > 1.0 - margin);

      if (isOrthogonal) {
        if (nearInteriorX && nearInteriorY) {
          return null;
        }
      } else {
        if (nearInteriorX || nearInteriorY) {
          return null;
        }
      }
    }

    return candidate;
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (_activePointerId != null || widget.controller.isCompleted) {
      return;
    }
    widget.onInteractionStart?.call();
    _activePointerId = event.pointer;
    _lastPointerLocal = event.localPosition;
    _liveDragLocal = event.localPosition;
    _beganBlockedOnCoord = null;

    final GridCoord? coord = _hitTestCell(
      event.localPosition,
      allowEdgeSlop: true,
      applyCornerDeadzone: false,
    );
    if (coord != null) {
      _lastSubmittedCoord = coord;
      final int? prevSeq = widget.controller.lastEvent?.sequence;
      final MoveOutcome outcome = widget.controller.beginDragAt(coord);
      // Only defer a tapCell fallback on pointer-up when beginDragAt did not
      // already emit an event (avoids duplicate blocked events on early-end taps).
      if (outcome == MoveOutcome.blocked &&
          widget.controller.lastEvent?.sequence == prevSeq) {
        _beganBlockedOnCoord = coord;
      }
    }
    _ensureTickerActive();
    setState(() {
      _paintVersion++;
    });
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointerId || widget.controller.isCompleted) {
      return;
    }
    final Offset prev = _lastPointerLocal ?? event.localPosition;
    final Offset curr = event.localPosition;
    _liveDragLocal = curr;

    final double cellSize = _cellSizeFor(widget.controller.level);
    final double distance = (curr - prev).distance;
    final int steps = (distance / (cellSize * 0.36)).ceil().clamp(1, 16);

    for (var s = 1; s <= steps; s++) {
      final Offset sample = Offset.lerp(prev, curr, s / steps)!;
      final GridCoord? coord = _hitTestCell(
        sample,
        allowEdgeSlop: false,
        applyCornerDeadzone: true,
      );
      if (coord != null && coord != _lastSubmittedCoord) {
        _beganBlockedOnCoord = null;
        _lastSubmittedCoord = coord;
        widget.controller.dragEnter(coord);
        if (widget.controller.isCompleted) {
          break;
        }
      }
    }

    _lastPointerLocal = curr;
    _ensureTickerActive();
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (event.pointer != _activePointerId) {
      return;
    }
    final GridCoord? blockedCoord = _beganBlockedOnCoord;
    if (blockedCoord != null && !widget.controller.isCompleted) {
      final GridCoord? upCoord = _hitTestCell(
        event.localPosition,
        allowEdgeSlop: true,
        applyCornerDeadzone: false,
      );
      if (upCoord == blockedCoord) {
        widget.controller.tapCell(blockedCoord);
      }
    }
    _finishPointer();
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (event.pointer != _activePointerId) {
      return;
    }
    _finishPointer();
  }

  void _finishPointer() {
    _activePointerId = null;
    _lastPointerLocal = null;
    _liveDragLocal = null;
    _lastSubmittedCoord = null;
    _beganBlockedOnCoord = null;
    widget.controller.endDrag();
    _ensureTickerActive();
    if (mounted) {
      setState(() {
        _paintVersion++;
      });
    }
  }

  /// Computes smooth rainbow color for every index along [path] interpolating
  /// between consecutive checkpoints, plus a subtle leading preview toward the
  /// next checkpoint.
  static List<Color> _computePathColors(
    PuzzleLevel level,
    List<GridCoord> path,
  ) {
    if (path.isEmpty) {
      return const <Color>[];
    }

    final List<({int index, int checkpoint})> cpStops =
        <({int index, int checkpoint})>[];
    for (var i = 0; i < path.length; i++) {
      final int? cp = level.checkpointAt(path[i]);
      if (cp != null) {
        cpStops.add((index: i, checkpoint: cp));
      }
    }

    if (cpStops.isEmpty) {
      final Color fallback = DotsColors.checkpoint(1).face;
      return List<Color>.filled(path.length, fallback);
    }

    final List<Color> result = List<Color>.filled(
      path.length,
      DotsColors.checkpoint(cpStops.first.checkpoint).face,
    );

    // Fill spans between consecutive visited checkpoints
    for (var s = 0; s < cpStops.length - 1; s++) {
      final int startIdx = cpStops[s].index;
      final int endIdx = cpStops[s + 1].index;
      final Color startColor = DotsColors.checkpoint(cpStops[s].checkpoint).face;
      final Color endColor =
          DotsColors.checkpoint(cpStops[s + 1].checkpoint).face;
      final int span = endIdx - startIdx;
      for (var i = startIdx; i <= endIdx; i++) {
        final double t = span == 0 ? 0.0 : (i - startIdx) / span;
        result[i] = Color.lerp(startColor, endColor, t) ?? startColor;
      }
    }

    // Active tail after the latest visited checkpoint: gently preview next hue
    final ({int index, int checkpoint}) lastStop = cpStops.last;
    final Color baseColor = DotsColors.checkpoint(lastStop.checkpoint).face;
    final bool hasNextCp = lastStop.checkpoint < level.maxNumber;
    final Color nextColor = hasNextCp
        ? DotsColors.checkpoint(lastStop.checkpoint + 1).face
        : baseColor;
    final int tailLen = (path.length - 1) - lastStop.index;

    for (var i = lastStop.index; i < path.length; i++) {
      if (!hasNextCp || tailLen == 0) {
        result[i] = baseColor;
      } else {
        final double denom = math.max(tailLen.toDouble(), 3.0);
        final double u = ((i - lastStop.index) / denom).clamp(0.0, 1.0);
        result[i] = Color.lerp(baseColor, nextColor, 0.22 * u) ?? baseColor;
      }
    }

    return result;
  }

  TextPainter _getNumeralPainter(int number, double baseFontSize) {
    final int quantized = (baseFontSize * 2.0).round();
    final String key = '${number}_$quantized';
    final TextPainter? cached = _numeralCache[key];
    if (cached != null) {
      return cached;
    }
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: '$number',
        style: DotsTypography.tileNumeral(
          fontSize: quantized / 2.0,
          isTwoDigit: number >= 10,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();
    if (_numeralCache.length > 64) {
      for (final TextPainter old in _numeralCache.values) {
        old.dispose();
      }
      _numeralCache.clear();
    }
    _numeralCache[key] = painter;
    return painter;
  }

  @override
  Widget build(BuildContext context) {
    final bool reducedMotion = MediaQuery.disableAnimationsOf(context);
    final double innerSize = _innerGridDimension;

    return SizedBox(
      width: widget.boardSize,
      height: widget.boardSize + _frameLipHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          // 3D bottom extrusion lip beneath the board frame
          Positioned(
            left: 0,
            right: 0,
            top: _frameLipHeight,
            height: widget.boardSize,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: DotsColors.boardFrameLip,
                borderRadius: BorderRadius.circular(_frameRadius),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: Color(0x1E4A3F35),
                    offset: Offset(0, 8),
                    blurRadius: 18,
                  ),
                ],
              ),
            ),
          ),

          // Main warm beveled outer frame + interactive grid tray
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: widget.boardSize,
            child: Container(
              padding: const EdgeInsets.all(_framePadding),
              decoration: BoxDecoration(
                color: DotsColors.boardFrame,
                borderRadius: BorderRadius.circular(_frameRadius),
                border: Border.all(
                  color: const Color(0xFFEEE5D4),
                  width: _frameBorderWidth,
                ),
              ),
              child: Semantics(
                label:
                    '${widget.controller.level.rows}x${widget.controller.level.cols} bulmaca tahtası',
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _handlePointerDown,
                  onPointerMove: _handlePointerMove,
                  onPointerUp: _handlePointerUp,
                  onPointerCancel: _handlePointerCancel,
                  // Claim pan gesture arena so scroll views / web browsers
                  // never steal vertical drags from the puzzle board.
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onPanStart: (_) {},
                    onPanUpdate: (_) {},
                    onPanEnd: (_) {},
                    child: AnimatedBuilder(
                      animation: _ambientController,
                      builder: (BuildContext context, Widget? _) {
                        final double ambientPhase =
                            reducedMotion || !widget.enableAmbientAnimations
                                ? 0.0
                                : _ambientController.value;
                        return CustomPaint(
                          key: const ValueKey<String>('dots_puzzle_canvas'),
                          size: Size(innerSize, innerSize),
                          painter: _PuzzleBoardPainter(
                            controller: widget.controller,
                            paintVersion: _paintVersion,
                            ambientPhase: ambientPhase,
                            trayRadius: _trayRadius,
                            cellTintAlphas: _cellTintAlphas,
                            lastCellColors: _lastCellColors,
                            tilePops: _tilePops,
                            ringRipples: _ringRipples,
                            sparkles: _sparkles,
                            wiggles: _wiggles,
                            expectedPulses: _expectedPulses,
                            blockedNudge: _blockedNudge,
                            visualTipGrid: _visualTipGrid,
                            elasticPullPixels: _elasticPullPixels,
                            isDragging: _activePointerId != null,
                            victoryWaveElapsed: _victoryWaveElapsed,
                            victoryPetals: _victoryPetals,
                            getNumeralPainter: _getNumeralPainter,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PuzzleBoardPainter extends CustomPainter {
  _PuzzleBoardPainter({
    required this.controller,
    required this.paintVersion,
    required this.ambientPhase,
    required this.trayRadius,
    required this.cellTintAlphas,
    required this.lastCellColors,
    required this.tilePops,
    required this.ringRipples,
    required this.sparkles,
    required this.wiggles,
    required this.expectedPulses,
    required this.blockedNudge,
    required this.visualTipGrid,
    required this.elasticPullPixels,
    required this.isDragging,
    required this.victoryWaveElapsed,
    required this.victoryPetals,
    required this.getNumeralPainter,
  });

  final GameController controller;
  final int paintVersion;
  final double ambientPhase;
  final double trayRadius;
  final Map<GridCoord, double> cellTintAlphas;
  final Map<GridCoord, Color> lastCellColors;
  final List<TilePopEffect> tilePops;
  final List<RingRippleEffect> ringRipples;
  final List<SparkleParticle> sparkles;
  final List<TileWiggleEffect> wiggles;
  final List<ExpectedPulseEffect> expectedPulses;
  final BlockedNudgeEffect? blockedNudge;
  final Offset? visualTipGrid;
  final Offset elasticPullPixels;
  final bool isDragging;
  final double? victoryWaveElapsed;
  final List<VictoryPetal> victoryPetals;
  final TextPainter Function(int number, double fontSize) getNumeralPainter;

  @override
  void paint(Canvas canvas, Size size) {
    final PuzzleLevel level = controller.level;
    final List<GridCoord> path = controller.path;
    final int maxDim = math.max(level.rows, level.cols);
    final double cellSize = size.width / maxDim;
    final double gridW = cellSize * level.cols;
    final double gridH = cellSize * level.rows;
    final Offset origin = Offset(
      (size.width - gridW) / 2.0,
      (size.height - gridH) / 2.0,
    );
    final Rect trayRect = Rect.fromLTWH(origin.dx, origin.dy, gridW, gridH);
    final RRect trayRRect = RRect.fromRectAndRadius(
      trayRect,
      Radius.circular(trayRadius),
    );

    final List<Color> pathColors =
        _PuzzleBoardState._computePathColors(level, path);
    final Map<GridCoord, int> pathIndexByCoord = <GridCoord, int>{
      for (var i = 0; i < path.length; i++) path[i]: i,
    };

    // Clip cells, tints, grid lines, and ribbon neatly inside the recessed tray.
    canvas.save();
    canvas.clipRRect(trayRRect);

    // Layer 1: Base sand tray & empty cell fills
    canvas.drawRect(
      trayRect,
      Paint()..color = DotsColors.cellEmpty,
    );

    // Pulse unfilled cells gently when player reaches N with empty cells left
    if (controller.reachedEndWithEmptyCells && !controller.isCompleted) {
      final double pulse =
          0.5 + 0.5 * math.sin(ambientPhase * math.pi * 2.0 * 2.0);
      final Color pulseFill = Color.lerp(
            DotsColors.cellEmpty,
            DotsColors.cellEmptyPulse,
            0.45 + 0.55 * pulse,
          ) ??
          DotsColors.cellEmptyPulse;
      final Paint fillPaint = Paint()..color = pulseFill;
      final Paint outlinePaint = Paint()
        ..color = DotsColors.hintGlow.withOpacity(0.28 + 0.34 * pulse)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;

      for (final GridCoord empty in controller.unfilledCells) {
        final Rect rect = _cellRect(origin, cellSize, empty);
        canvas.drawRect(rect, fillPaint);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            rect.deflate(3.0),
            Radius.circular(cellSize * 0.14),
          ),
          outlinePaint,
        );
      }
    }

    // Layer 2: Soft 22% pastel cell tint wash behind visited cells
    for (final MapEntry<GridCoord, double> entry in cellTintAlphas.entries) {
      final double alpha = entry.value;
      if (alpha <= 0.005) continue;
      final GridCoord coord = entry.key;
      final int? idx = pathIndexByCoord[coord];
      final Color faceColor = idx != null
          ? pathColors[idx]
          : (lastCellColors[coord] ?? DotsColors.checkpoint(1).face);
      final Rect rect = _cellRect(origin, cellSize, coord);

      double waveSheen = 0.0;
      if (victoryWaveElapsed != null && idx != null) {
        waveSheen = _victoryWavePulseForIndex(idx);
      }

      final Color tintColor = DotsColors.cellTintFromFace(
        faceColor,
        strength: alpha * (1.0 + waveSheen * 0.28),
      );
      canvas.drawRect(rect, Paint()..color = tintColor);

      if (waveSheen > 0.02) {
        canvas.drawRect(
          rect,
          Paint()..color = Colors.white.withOpacity(0.20 * waveSheen),
        );
      }
    }

    // Layer 3: Subtle crisp grid lines
    final Paint gridPaint = Paint()
      ..color = DotsColors.gridLine.withOpacity(0.75)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    for (var c = 1; c < level.cols; c++) {
      final double x = origin.dx + c * cellSize;
      canvas.drawLine(
        Offset(x, origin.dy),
        Offset(x, origin.dy + gridH),
        gridPaint,
      );
    }
    for (var r = 1; r < level.rows; r++) {
      final double y = origin.dy + r * cellSize;
      canvas.drawLine(
        Offset(origin.dx, y),
        Offset(origin.dx + gridW, y),
        gridPaint,
      );
    }

    // Layer 4: Smart visual hint breadcrumb guide
    final HintSuggestion? hint = controller.activeHint;
    if (hint != null &&
        hint.suggestedNextCells.isNotEmpty &&
        !controller.isCompleted) {
      _paintHintGuide(canvas, origin, cellSize, path.last, hint);
    }

    // Layer 5: Continuous rainbow gradient ribbon + specular sheen + magnetic head halo
    _paintRainbowRibbon(canvas, origin, cellSize, path, pathColors);

    // Subtle recessed inner border on tray edge
    canvas.drawRRect(
      trayRRect.deflate(0.6),
      Paint()
        ..color = DotsColors.gridLine
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    canvas.restore();

    // Layer 6: Expanding checkpoint ring ripples (unclipped for smooth grace)
    for (final RingRippleEffect ripple in ringRipples) {
      final Offset center = _cellCenter(origin, cellSize, ripple.coord);
      final double p = Curves.easeOutCubic.transform(ripple.progress);
      final double radius = cellSize * (0.34 + 0.44 * p);
      final double alpha = (1.0 - p) * 0.42;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = ripple.color.withOpacity(alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (3.5 * (1.0 - p * 0.65)).clamp(1.0, 3.5),
      );
    }

    // Layer 7: 3D-Extruded Tactile Number Tiles (1..N)
    _paintCheckpointTiles(
      canvas,
      origin,
      cellSize,
      level,
      pathIndexByCoord,
    );

    // Layer 8: Sparkles & Victory Paper Petals (allowed to float over frame!)
    _paintSparkles(canvas, origin, cellSize);
    if (victoryPetals.isNotEmpty) {
      _paintVictoryPetals(canvas, trayRect);
    }
  }

  Rect _cellRect(Offset origin, double cellSize, GridCoord coord) {
    return Rect.fromLTWH(
      origin.dx + coord.col * cellSize,
      origin.dy + coord.row * cellSize,
      cellSize,
      cellSize,
    );
  }

  Offset _cellCenter(Offset origin, double cellSize, GridCoord coord) {
    return Offset(
      origin.dx + (coord.col + 0.5) * cellSize,
      origin.dy + (coord.row + 0.5) * cellSize,
    );
  }

  static final SpringSimulation _victoryWaveSim = SpringSimulation(
    DotsMotion.celebrationWave,
    0.0,
    0.0,
    2.6,
  );

  double _victoryWaveScaleForIndex(int pathIndex) {
    final double? elapsed = victoryWaveElapsed;
    if (elapsed == null) return 1.0;
    final double delay =
        pathIndex * (DotsMotion.winWaveStagger.inMilliseconds / 1000.0);
    final double localT = elapsed - delay;
    if (localT <= 0.0 || localT > 0.72) return 1.0;
    return (1.0 + _victoryWaveSim.x(localT)).clamp(0.95, 1.18);
  }

  double _victoryWavePulseForIndex(int pathIndex) {
    final double? elapsed = victoryWaveElapsed;
    if (elapsed == null) return 0.0;
    final double delay =
        pathIndex * (DotsMotion.winWaveStagger.inMilliseconds / 1000.0);
    final double localT = elapsed - delay;
    if (localT <= 0.0 || localT > 0.45) return 0.0;
    return math.sin((localT / 0.45) * math.pi).clamp(0.0, 1.0);
  }

  void _paintHintGuide(
    Canvas canvas,
    Offset origin,
    double cellSize,
    GridCoord head,
    HintSuggestion hint,
  ) {
    final List<Offset> points = <Offset>[
      _cellCenter(origin, cellSize, head),
      for (final GridCoord c in hint.suggestedNextCells)
        _cellCenter(origin, cellSize, c),
    ];

    final double breath = 0.5 + 0.5 * math.sin(ambientPhase * math.pi * 2.0);
    final Path guidePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      guidePath.lineTo(points[i].dx, points[i].dy);
    }

    // Soft golden ambient aura
    canvas.drawPath(
      guidePath,
      Paint()
        ..color = DotsColors.hintGlow.withOpacity(0.18 + 0.12 * breath)
        ..style = PaintingStyle.stroke
        ..strokeWidth = cellSize * 0.28
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Animated flowing dotted beacons from head toward suggested cells
    for (final ui.PathMetric metric in guidePath.computeMetrics()) {
      final double totalLen = metric.length;
      if (totalLen <= 0.5) continue;
      final double spacing = cellSize * 0.24;
      final double shift = ambientPhase * spacing * 2.0;

      for (double dist = shift % spacing; dist <= totalLen; dist += spacing) {
        final ui.Tangent? tangent = metric.getTangentForOffset(dist);
        if (tangent == null) continue;
        final double t = (dist / totalLen).clamp(0.0, 1.0);
        final double dotRadius = cellSize * (0.055 + 0.02 * (1.0 - t));
        canvas.drawCircle(
          tangent.position,
          dotRadius,
          Paint()
            ..color = DotsColors.hintGlow.withOpacity(0.75 + 0.20 * breath),
        );
      }
    }

    // Gentle glowing ring on suggested destination cells
    for (var i = 0; i < hint.suggestedNextCells.length; i++) {
      final Offset center =
          _cellCenter(origin, cellSize, hint.suggestedNextCells[i]);
      final bool isLast = i == hint.suggestedNextCells.length - 1;
      canvas.drawCircle(
        center,
        cellSize * (isLast ? 0.26 + 0.04 * breath : 0.16),
        Paint()
          ..color = DotsColors.hintGlow.withOpacity(isLast ? 0.34 : 0.22)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isLast ? 2.6 : 1.8,
      );
    }
  }

  void _paintRainbowRibbon(
    Canvas canvas,
    Offset origin,
    double cellSize,
    List<GridCoord> path,
    List<Color> pathColors,
  ) {
    if (path.isEmpty) return;

    final int gridDim = math.max(controller.level.rows, controller.level.cols);
    final double strokeRatio = gridDim <= 2
        ? 0.24
        : (gridDim == 3 ? 0.28 : (gridDim <= 5 ? 0.30 : 0.32));
    final double strokeWidth = cellSize * strokeRatio;
    final List<Offset> points = <Offset>[
      for (var i = 0; i < path.length; i++) _cellCenter(origin, cellSize, path[i]),
    ];

    // Smoothly interpolate the leading ribbon tip & add magnetic pull + nudge
    final Offset tipBase = visualTipGrid != null
        ? Offset(
            origin.dx + visualTipGrid!.dx * cellSize,
            origin.dy + visualTipGrid!.dy * cellSize,
          )
        : points.last;
    final Offset nudgeOffset = blockedNudge?.offset ?? Offset.zero;
    final Offset liveTip = tipBase + elasticPullPixels + nudgeOffset;

    if (points.length == 1) {
      if ((liveTip - points.first).distance > 1.5) {
        points.add(liveTip);
      }
    } else {
      points[points.length - 1] = liveTip;
    }

    if (points.length >= 2) {
      // Build single continuous Path for shadow and specular sheen (zero corner seams!)
      final Path fullPath = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < points.length; i++) {
        fullPath.lineTo(points[i].dx, points[i].dy);
      }

      // 5a: Grounded soft ribbon shadow
      canvas.save();
      canvas.translate(0, 2.2);
      canvas.drawPath(
        fullPath,
        Paint()
          ..color = DotsColors.ribbonShadow
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 1.04
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.restore();

      // 5b: Seamless continuous rainbow gradient ribbon segments
      for (var i = 0; i < points.length - 1; i++) {
        final Offset a = points[i];
        final Offset b = points[i + 1];
        final Color cA =
            i < pathColors.length ? pathColors[i] : pathColors.last;
        final Color cB =
            (i + 1) < pathColors.length ? pathColors[i + 1] : pathColors.last;

        final Paint segPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;

        if ((b - a).distance > 0.5) {
          segPaint.shader = ui.Gradient.linear(a, b, <Color>[cA, cB]);
        } else {
          segPaint.color = cB;
        }
        canvas.drawLine(a, b, segPaint);
      }

      // 5c: Soft volumetric satin core (no harsh center stripe on vertical turns)
      canvas.drawPath(
        fullPath,
        Paint()
          ..color = Colors.white.withOpacity(0.09)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 0.16
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.0),
      );
    }

    // 5d: Soft magnetic halo around the leading ribbon head while dragging
    final Color headColor = pathColors.last;
    if (isDragging && !controller.isCompleted) {
      final double haloRadius = cellSize * 0.42;
      canvas.drawCircle(
        points.last,
        haloRadius,
        Paint()
          ..shader = ui.Gradient.radial(
            points.last,
            haloRadius,
            <Color>[
              headColor.withOpacity(0.32),
              headColor.withOpacity(0.0),
            ],
          ),
      );
    }
  }

  void _paintCheckpointTiles(
    Canvas canvas,
    Offset origin,
    double cellSize,
    PuzzleLevel level,
    Map<GridCoord, int> pathIndexByCoord,
  ) {
    final int gridDim = math.max(level.rows, level.cols);
    final double tileRatio = gridDim <= 2
        ? 0.62
        : (gridDim == 3
            ? 0.72
            : (gridDim <= 5 ? 0.76 : (gridDim == 6 ? 0.79 : 0.81)));
    final double baseTileSize = cellSize * tileRatio;
    final double breath = 0.5 + 0.5 * math.sin(ambientPhase * math.pi * 2.0);
    final int nextExpected = controller.nextExpectedCheckpoint;
    final bool isFreshBoard = controller.path.length == 1 && !controller.isCompleted;

    // Sort checkpoints numerically for deterministic layering
    final List<MapEntry<GridCoord, int>> entries = level.checkpoints.entries
        .toList()
      ..sort(
        (MapEntry<GridCoord, int> a, MapEntry<GridCoord, int> b) =>
            a.value.compareTo(b.value),
      );

    for (final MapEntry<GridCoord, int> entry in entries) {
      final GridCoord coord = entry.key;
      final int number = entry.value;
      final CheckpointColorSet colors = DotsColors.checkpoint(number);
      final Offset center = _cellCenter(origin, cellSize, coord);

      // Compute combined spring scale (pop + victory cascade wave)
      double scale = 1.0;
      for (final TilePopEffect pop in tilePops) {
        if (pop.coord == coord) {
          scale *= pop.scale;
        }
      }
      final int? pathIdx = pathIndexByCoord[coord];
      if (pathIdx != null && victoryWaveElapsed != null) {
        scale *= _victoryWaveScaleForIndex(pathIdx);
      }

      // Horizontal rubbery wiggle on wrong-order attempt
      double wiggleDx = 0.0;
      for (final TileWiggleEffect w in wiggles) {
        if (w.coord == coord) {
          wiggleDx += w.dx;
        }
      }

      final Offset tileCenter = center + Offset(wiggleDx, 0);
      final double tileSize = baseTileSize * scale;
      final double cornerRadius = tileSize * 0.24;
      final double lipHeight = (tileSize * 0.10).clamp(2.2, 8.0);

      // Calm breathing guide halo on next expected checkpoint (or tile 1 on fresh board)
      final bool isStartGuide = isFreshBoard && number == 1;
      final bool isNextTarget =
          !controller.isCompleted &&
          !isFreshBoard &&
          number == nextExpected &&
          !controller.visitedCells.contains(coord);

      if (isStartGuide || isNextTarget) {
        final double expand = (cellSize * 0.045) + (cellSize * 0.055) * breath;
        final Rect haloRect = Rect.fromCenter(
          center: tileCenter,
          width: tileSize + expand * 2,
          height: tileSize + expand * 2,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            haloRect,
            Radius.circular(cornerRadius + expand * 0.45),
          ),
          Paint()
            ..color = colors.face.withOpacity(0.14 + 0.22 * (1.0 - breath))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4,
        );
      }

      // Friendly warm golden double-pulse when player tried a wrong checkpoint
      for (final ExpectedPulseEffect pulse in expectedPulses) {
        if (pulse.coord == coord) {
          final double intensity = pulse.intensity;
          final double expand = cellSize * (0.06 + 0.08 * intensity);
          final Rect haloRect = Rect.fromCenter(
            center: tileCenter,
            width: tileSize + expand * 2,
            height: tileSize + expand * 2,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              haloRect,
              Radius.circular(cornerRadius + expand * 0.4),
            ),
            Paint()
              ..color = DotsColors.hintGlow.withOpacity(0.65 * intensity)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3.2,
          );
        }
      }

      // Tile geometry: face sits slightly above lip for authentic 3D depth
      final Rect lipRect = Rect.fromCenter(
        center: tileCenter + Offset(0, lipHeight * 0.45),
        width: tileSize,
        height: tileSize,
      );
      final Rect faceRect = Rect.fromCenter(
        center: tileCenter - Offset(0, lipHeight * 0.45),
        width: tileSize,
        height: tileSize,
      );
      final RRect lipRRect = RRect.fromRectAndRadius(
        lipRect,
        Radius.circular(cornerRadius),
      );
      final RRect faceRRect = RRect.fromRectAndRadius(
        faceRect,
        Radius.circular(cornerRadius),
      );

      // Soft warm grounded shadow beneath tile
      canvas.drawRRect(
        lipRRect.shift(const Offset(0, 2.8)),
        Paint()
          ..color = DotsColors.tileDropShadow
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5),
      );

      // 3D bottom extrusion lip
      canvas.drawRRect(
        lipRRect,
        Paint()..color = colors.lip,
      );

      // Main satin face with subtle sunlit top lift
      final Color topLift = Color.lerp(colors.face, Colors.white, 0.08) ?? colors.face;
      canvas.drawRRect(
        faceRRect,
        Paint()
          ..shader = ui.Gradient.linear(
            faceRect.topCenter,
            faceRect.bottomCenter,
            <Color>[topLift, colors.face],
          ),
      );

      // Subtle top-only sunlit sheen & delicate top bevel rim (no horizontal line across center)
      canvas.save();
      canvas.clipRRect(faceRRect);
      final Rect topSheenRect = Rect.fromLTWH(
        faceRect.left,
        faceRect.top,
        faceRect.width,
        faceRect.height * 0.24,
      );
      canvas.drawRect(
        topSheenRect,
        Paint()
          ..shader = ui.Gradient.linear(
            topSheenRect.topCenter,
            topSheenRect.bottomCenter,
            <Color>[
              Colors.white.withOpacity(0.20),
              Colors.white.withOpacity(0.0),
            ],
          ),
      );
      canvas.clipRect(
        Rect.fromLTWH(
          faceRect.left,
          faceRect.top,
          faceRect.width,
          cornerRadius * 0.55,
        ),
      );
      canvas.drawRRect(
        faceRRect.deflate(0.9),
        Paint()
          ..color = Colors.white.withOpacity(0.30)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      canvas.restore();

      // Crisp centered Fredoka white numeral cached at base size & canvas-scaled.
      // Auto-scale 2-digit numerals (10..16) so 6x6 and 7x7 tiles keep generous breathing room.
      final double fontRatio = gridDim <= 2
          ? 0.36
          : (gridDim == 3
              ? 0.44
              : (gridDim == 4
                  ? 0.43
                  : (gridDim == 5 ? 0.42 : (gridDim == 6 ? 0.41 : 0.40))));
      final double twoDigitFactor = number >= 10 ? 0.83 : 1.0;
      final double baseFontSize =
          (cellSize * fontRatio * twoDigitFactor).clamp(13.0, 64.0);
      final TextPainter textPainter = getNumeralPainter(number, baseFontSize);
      // Compare unscaled TextPainter width against unscaled baseTileSize so
      // animated pop/wave `scale` is applied once cleanly without double-scaling.
      final double maxAllowedWidth = baseTileSize * 0.78;
      final double fitScale = textPainter.width > maxAllowedWidth &&
              textPainter.width > 0
          ? maxAllowedWidth / textPainter.width
          : 1.0;
      final double finalScale = scale * fitScale;
      canvas.save();
      canvas.translate(faceRect.center.dx, faceRect.center.dy + 0.5);
      if ((finalScale - 1.0).abs() > 0.001) {
        canvas.scale(finalScale);
      }
      textPainter.paint(
        canvas,
        Offset(-textPainter.width / 2.0, -textPainter.height / 2.0),
      );
      canvas.restore();
    }
  }

  void _paintSparkles(Canvas canvas, Offset origin, double cellSize) {
    for (final SparkleParticle s in sparkles) {
      final double p = Curves.easeOutCubic.transform(s.progress);
      final Offset start = _cellCenter(origin, cellSize, s.originCoord);
      final double dist = cellSize * s.maxDistanceFactor * p;
      final Offset pos = start +
          Offset(math.cos(s.angle) * dist, math.sin(s.angle) * dist);
      final double fade = (1.0 - s.progress).clamp(0.0, 1.0);
      final double radius = s.radius * (0.45 + 0.55 * (1.0 - p * 0.5));
      canvas.drawCircle(
        pos,
        radius,
        Paint()..color = s.color.withOpacity(0.85 * fade),
      );
    }
  }

  void _paintVictoryPetals(Canvas canvas, Rect trayRect) {
    for (final VictoryPetal petal in victoryPetals) {
      if (!petal.isStarted || petal.isDone) continue;
      final double t = petal.activeTime;
      final double p = petal.progress;
      // Gentle buoyancy + soft gravity flutter
      const double gravity = 0.42;
      final double sway = math.sin(t * 4.5 + petal.swayPhase) * 0.025;
      final double normX =
          petal.originNormalized.dx + petal.velocityNormalized.dx * t + sway;
      final double normY =
          petal.originNormalized.dy +
          petal.velocityNormalized.dy * t +
          0.5 * gravity * t * t;

      final Offset pos = Offset(
        trayRect.left + normX * trayRect.width,
        trayRect.top + normY * trayRect.height,
      );

      final double fadeIn = (p / 0.12).clamp(0.0, 1.0);
      final double fadeOut = ((1.0 - p) / 0.30).clamp(0.0, 1.0);
      final double opacity = (fadeIn * fadeOut * 0.92).clamp(0.0, 1.0);

      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(petal.rotation + petal.spinRate * t);
      final RRect shape = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset.zero,
          width: petal.width,
          height: petal.height,
        ),
        Radius.circular(petal.height * 0.48),
      );
      canvas.drawRRect(
        shape,
        Paint()..color = petal.color.withOpacity(opacity),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _PuzzleBoardPainter oldDelegate) {
    return oldDelegate.paintVersion != paintVersion ||
        oldDelegate.ambientPhase != ambientPhase ||
        oldDelegate.controller.level != controller.level;
  }
}
