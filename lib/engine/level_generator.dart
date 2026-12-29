import 'dart:math' as math;

import '../models/puzzle_models.dart';
import 'hamiltonian_solver.dart';

/// Deterministic, seeded procedural puzzle generator for Endless Mode.
///
/// Uses a Backbite Markov Chain to sample rich, winding Hamiltonian paths
/// (never repetitive zig-zags), then selects checkpoint placements on bends
/// and junctions scored for low solution ambiguity and visual balance.
class LevelGenerator {
  const LevelGenerator._();

  /// Defensive bounds preventing integer overflow or unbounded memory use.
  static const int maxDimension = 64;
  static const int maxTotalCells = 256;

  /// Generates a verified [PuzzleLevel] for [rows] x [cols] using [seed].
  static PuzzleLevel generate({
    required int rows,
    required int cols,
    required int seed,
    int? checkpointCount,
    int levelNumber = 1,
    String? title,
  }) {
    if (rows < 2 || cols < 2) {
      throw ArgumentError('Grid dimensions must be at least 2x2');
    }
    if (rows > maxDimension || cols > maxDimension) {
      throw ArgumentError(
        'Grid dimensions ($rows x $cols) exceed maxDimension ($maxDimension)',
      );
    }

    final totalCells = rows * cols;
    if (totalCells > maxTotalCells) {
      throw ArgumentError(
        'Total grid cells ($totalCells) exceed maxTotalCells ($maxTotalCells)',
      );
    }

    final targetCheckpoints =
        checkpointCount ?? _defaultCheckpoints(rows, cols, seed);
    if (targetCheckpoints < 2 || targetCheckpoints > totalCells) {
      throw ArgumentError(
        'checkpointCount ($targetCheckpoints) must be between 2 and $totalCells',
      );
    }

    final rng = math.Random(seed);
    final path = _generateTwistyHamiltonianPath(rows, cols, rng);
    final bestCheckpoints = _selectBestCheckpoints(
      rows: rows,
      cols: cols,
      path: path,
      checkpointCount: targetCheckpoints,
      rng: rng,
    );

    final level = PuzzleLevel(
      id: 'endless_${rows}x${cols}_$seed',
      levelNumber: levelNumber,
      title: title,
      rows: rows,
      cols: cols,
      checkpoints: bestCheckpoints,
      canonicalSolution: path,
      seed: seed,
    );

    assert(level.isValidStructure, 'Generated level failed structural check');
    return level;
  }

  /// Generates an Endless Mode level for a 1-based [endlessIndex].
  ///
  /// When [gridSize] is omitted, progresses naturally from 3x3 -> 4x4 -> 5x5.
  static PuzzleLevel generateForEndlessIndex(
    int endlessIndex, {
    int? gridSize,
    int? seed,
  }) {
    final safeIndex = endlessIndex < 1 ? 1 : endlessIndex;
    final resolvedSize = gridSize ??
        (safeIndex == 1
            ? 3
            : safeIndex <= 3
                ? 4
                : 5);
    final clampedSize = resolvedSize.clamp(3, 5);
    final resolvedSeed = seed ?? (safeIndex * 7919 + clampedSize * 104729);
    return generate(
      rows: clampedSize,
      cols: clampedSize,
      seed: resolvedSeed,
      checkpointCount: _defaultCheckpoints(
        clampedSize,
        clampedSize,
        resolvedSeed,
      ),
      levelNumber: safeIndex,
    );
  }

  static int _defaultCheckpoints(int rows, int cols, int seed) {
    final rng = math.Random(seed ^ 0x5A17);
    if (rows == 2 && cols == 2) {
      return 2 + rng.nextInt(2); // 2..3
    }
    if (rows == 3 && cols == 3) {
      return 5;
    }
    if (rows == 4 && cols == 4) {
      return 6 + rng.nextInt(3); // 6..8
    }
    if (rows == 5 && cols == 5) {
      return 7 + rng.nextInt(4); // 7..10
    }
    final total = rows * cols;
    final maxNonTrivial = math.max(2, total - 1);
    return (total * 0.35).round().clamp(2, maxNonTrivial);
  }

  /// Generates a winding Hamiltonian path by sampling candidate paths via
  /// Backbite Markov Chain mutations and picking the twistiest one.
  static List<GridCoord> _generateTwistyHamiltonianPath(
    int rows,
    int cols,
    math.Random rng,
  ) {
    final total = rows * cols;
    final neighbors = List<List<int>>.generate(total, (index) {
      final r = index ~/ cols;
      final c = index % cols;
      final list = <int>[];
      if (r > 0) list.add((r - 1) * cols + c);
      if (c + 1 < cols) list.add(r * cols + (c + 1));
      if (r + 1 < rows) list.add((r + 1) * cols + c);
      if (c > 0) list.add(r * cols + (c - 1));
      return list;
    }, growable: false);

    // Initialize with a serpentine Hamiltonian path.
    final path = List<int>.filled(total, 0);
    final pos = List<int>.filled(total, 0);
    var idx = 0;
    for (var r = 0; r < rows; r++) {
      if (r.isEven) {
        for (var c = 0; c < cols; c++) {
          final cell = r * cols + c;
          path[idx] = cell;
          pos[cell] = idx;
          idx++;
        }
      } else {
        for (var c = cols - 1; c >= 0; c--) {
          final cell = r * cols + c;
          path[idx] = cell;
          pos[cell] = idx;
          idx++;
        }
      }
    }

    List<int>? bestPath;
    var bestTurnScore = 0;

    // Run 4 sampling rounds of Backbite mutations and keep the path with the
    // richest internal bend structure.
    final stepsPerRound = total * 35;
    for (var round = 0; round < 4; round++) {
      for (var step = 0; step < stepsPerRound; step++) {
        _backbiteStep(path, pos, neighbors, rng);
      }

      final score = _turnQualityScore(path, cols);
      if (bestPath == null || score > bestTurnScore) {
        bestTurnScore = score;
        bestPath = List<int>.of(path);
      }
    }

    final chosen = bestPath!;
    return List<GridCoord>.generate(
      total,
      (i) => GridCoord.fromIndex(chosen[i], cols),
      growable: false,
    );
  }

  /// Single Backbite Markov Chain move: preserves a valid Hamiltonian path.
  static void _backbiteStep(
    List<int> path,
    List<int> pos,
    List<List<int>> neighbors,
    math.Random rng,
  ) {
    final len = path.length;
    if (rng.nextBool()) {
      // Randomly operate from the start endpoint by reversing the path.
      _reverseSublist(path, pos, 0, len - 1);
    }

    final tail = path[len - 1];
    final prev = path[len - 2];
    final nbs = neighbors[tail];

    // Pick a random orthogonal neighbor of tail other than prev.
    var candidateCount = 0;
    var chosenNb = -1;
    for (var i = 0; i < nbs.length; i++) {
      final nb = nbs[i];
      if (nb == prev) continue;
      candidateCount++;
      if (rng.nextInt(candidateCount) == 0) {
        chosenNb = nb;
      }
    }
    if (chosenNb == -1) return;

    final cutIdx = pos[chosenNb];
    // Add edge (tail, chosenNb) and remove edge (chosenNb, path[cutIdx + 1])
    // by reversing path[cutIdx + 1 .. len - 1].
    _reverseSublist(path, pos, cutIdx + 1, len - 1);
  }

  static void _reverseSublist(
    List<int> path,
    List<int> pos,
    int left,
    int right,
  ) {
    var l = left;
    var r = right;
    while (l < r) {
      final tmp = path[l];
      path[l] = path[r];
      path[r] = tmp;
      pos[path[l]] = l;
      pos[path[r]] = r;
      l++;
      r--;
    }
  }

  /// Scores how interesting/twisty a Hamiltonian path is (counts 90-degree
  /// turns and penalizes overly long straight runs).
  static int _turnQualityScore(List<int> path, int cols) {
    var turns = 0;
    var maxStraight = 1;
    var currentStraight = 1;

    for (var i = 1; i < path.length - 1; i++) {
      final r0 = path[i - 1] ~/ cols;
      final c0 = path[i - 1] % cols;
      final r1 = path[i] ~/ cols;
      final c1 = path[i] % cols;
      final r2 = path[i + 1] ~/ cols;
      final c2 = path[i + 1] % cols;

      final dr1 = r1 - r0;
      final dc1 = c1 - c0;
      final dr2 = r2 - r1;
      final dc2 = c2 - c1;

      if (dr1 != dr2 || dc1 != dc2) {
        turns++;
        currentStraight = 1;
      } else {
        currentStraight++;
        if (currentStraight > maxStraight) {
          maxStraight = currentStraight;
        }
      }
    }
    return turns * 3 - maxStraight;
  }

  /// Evaluates multiple checkpoint placements along [path] and picks the most
  /// deductive, well-spaced layout.
  static Map<GridCoord, int> _selectBestCheckpoints({
    required int rows,
    required int cols,
    required List<GridCoord> path,
    required int checkpointCount,
    required math.Random rng,
  }) {
    final total = path.length;
    final isTurn = List<bool>.filled(total, false);
    for (var i = 1; i < total - 1; i++) {
      final dr1 = path[i].row - path[i - 1].row;
      final dc1 = path[i].col - path[i - 1].col;
      final dr2 = path[i + 1].row - path[i].row;
      final dc2 = path[i + 1].col - path[i].col;
      isTurn[i] = dr1 != dr2 || dc1 != dc2;
    }

    Map<GridCoord, int>? bestMap;
    var bestScore = 0;

    final trials = total >= 25 ? 8 : 6;
    for (var t = 0; t < trials; t++) {
      final indices = _sampleCheckpointIndices(
        total: total,
        checkpointCount: checkpointCount,
        isTurn: isTurn,
        rng: rng,
      );

      final cpMap = <GridCoord, int>{};
      for (var i = 0; i < indices.length; i++) {
        cpMap[path[indices[i]]] = i + 1;
      }

      final candidate = PuzzleLevel(
        id: 'candidate',
        levelNumber: 0,
        rows: rows,
        cols: cols,
        checkpoints: cpMap,
        canonicalSolution: path,
      );

      // Prefer tightly constrained puzzles (proven unique > 2-3 > more),
      // penalizing search timeouts instead of mistaking truncation for uniqueness.
      final countResult = HamiltonianSolver.countSolutionsDetailed(
        candidate,
        limit: 6,
        maxNodes: 6000,
      );
      final solutions = countResult.count;
      final timedOut = countResult.hitBudget;

      var turnHits = 0;
      var adjacentPairs = 0;
      for (var i = 0; i < indices.length; i++) {
        if (isTurn[indices[i]]) {
          turnHits++;
        }
        if (i > 0 && indices[i] - indices[i - 1] == 1) {
          adjacentPairs++;
        }
      }

      final int uniquenessScore;
      if (solutions == 0) {
        // Timed out before confirming any solution -> heavy penalty.
        uniquenessScore = -50;
      } else if (timedOut) {
        // Truncated search cannot prove uniqueness -> modest score, no early exit.
        uniquenessScore = 15 - (solutions - 1) * 4;
      } else if (solutions == 1) {
        uniquenessScore = 120;
      } else if (solutions == 2) {
        uniquenessScore = 85;
      } else if (solutions == 3) {
        uniquenessScore = 55;
      } else {
        uniquenessScore = 35 - solutions * 4;
      }

      final score = uniquenessScore + turnHits * 6 - adjacentPairs * 10;

      if (bestMap == null || score > bestScore) {
        bestScore = score;
        bestMap = cpMap;
        if (!timedOut && solutions == 1 && adjacentPairs == 0) {
          break;
        }
      }
    }

    return bestMap!;
  }

  static List<int> _sampleCheckpointIndices({
    required int total,
    required int checkpointCount,
    required List<bool> isTurn,
    required math.Random rng,
  }) {
    if (checkpointCount == 2) {
      return <int>[0, total - 1];
    }

    final innerCount = checkpointCount - 2;
    final result = <int>[0];
    final segmentSpan = (total - 1) / (checkpointCount - 1);

    for (var slot = 1; slot <= innerCount; slot++) {
      final minAllowed = result.last + 1;
      final remainingAfter = innerCount - slot;
      final maxAllowed = (total - 2) - remainingAfter;

      final ideal = (slot * segmentSpan).round().clamp(minAllowed, maxAllowed);
      final windowLow = math.max(minAllowed, ideal - 2);
      final windowHigh = math.min(maxAllowed, ideal + 2);

      // Build weighted candidates inside the window favoring turns and spacing >= 2.
      var bestIdx = ideal;
      var bestWeight = -100;
      for (var idx = windowLow; idx <= windowHigh; idx++) {
        var weight = 10 - (idx - ideal).abs() * 2;
        if (isTurn[idx]) weight += 6;
        if (idx - result.last >= 2) weight += 4;
        weight += rng.nextInt(5);
        if (weight > bestWeight) {
          bestWeight = weight;
          bestIdx = idx;
        }
      }
      result.add(bestIdx);
    }

    result.add(total - 1);
    return result;
  }
}
