import 'dart:typed_data';

import '../models/puzzle_models.dart';

/// Result returned by [HamiltonianSolver.solveFromPrefix].
class SolverResult {
  const SolverResult({
    required this.solution,
    required this.nodesVisited,
    required this.hitBudget,
  });

  final List<GridCoord>? solution;
  final int nodesVisited;
  final bool hitBudget;

  bool get isSolved => solution != null;
}

/// Detailed result returned by [HamiltonianSolver.countSolutionsDetailed].
class SolutionCountResult {
  const SolutionCountResult({
    required this.count,
    required this.nodesVisited,
    required this.hitBudget,
  });

  final int count;
  final int nodesVisited;
  final bool hitBudget;
}

/// Fast exact backtracking solver for Hamiltonian Path number-connect puzzles.
///
/// Uses three exact (zero false-negative) pruning techniques:
/// 1. Checkerboard parity check at root.
/// 2. Unvisited-region single-component connectivity pruning (BFS seeded from
///    a single unvisited neighbor of the head, so the visited head cannot act
///    as a false bridge between disconnected unvisited regions).
/// 3. Degree-0 / forced-degree-1 dead-end pruning + Warnsdorff move ordering.
class HamiltonianSolver {
  const HamiltonianSolver._();

  static const int defaultMaxNodes = 200000;
  static const int largeBoardMaxNodes = 80000;

  /// Returns a UI-responsive node-visit budget scaled by board size
  /// (`200k` for `<= 5x5`, `80k` for `6x6` and `7x7`).
  static int recommendedMaxNodesForLevel(PuzzleLevel level) =>
      level.totalCells > 25 ? largeBoardMaxNodes : defaultMaxNodes;

  /// Validates board dimensions and checkpoint integrity (`1..maxNumber` on
  /// distinct in-bounds coordinates) without requiring [PuzzleLevel.canonicalSolution].
  static bool hasValidBoardLayout(PuzzleLevel level) {
    if (level.rows < 2 || level.cols < 2 || level.maxNumber < 2) {
      return false;
    }
    if (level.checkpoints.length != level.maxNumber ||
        level.coordByNumber.length != level.maxNumber) {
      return false;
    }
    for (var n = 1; n <= level.maxNumber; n++) {
      final coord = level.coordByNumber[n];
      if (coord == null ||
          !level.isInBounds(coord) ||
          level.checkpoints[coord] != n) {
        return false;
      }
    }
    return true;
  }

  /// Validates whether [prefix] is a legal partial (or complete) path for [level].
  ///
  /// Checks layout integrity, non-empty start at checkpoint `1`, bounds,
  /// uniqueness, orthogonal adjacency, strict ascending checkpoint order, and
  /// ensures no cells extend past checkpoint `maxNumber`.
  static bool isValidPrefix(PuzzleLevel level, List<GridCoord> prefix) {
    if (!hasValidBoardLayout(level)) {
      return false;
    }
    if (prefix.isEmpty || prefix.length > level.totalCells) {
      return false;
    }
    if (prefix.first != level.startCoord) {
      return false;
    }

    final seen = <GridCoord>{};
    var highestCheckpoint = 0;
    for (var i = 0; i < prefix.length; i++) {
      final cell = prefix[i];
      if (!level.isInBounds(cell) || !seen.add(cell)) {
        return false;
      }
      if (i > 0 && !prefix[i - 1].isOrthogonallyAdjacentTo(cell)) {
        return false;
      }
      if (highestCheckpoint == level.maxNumber) {
        // Cannot extend past the final checkpoint.
        return false;
      }
      final cp = level.checkpointAt(cell);
      if (cp != null) {
        if (cp != highestCheckpoint + 1) {
          return false;
        }
        highestCheckpoint = cp;
      }
    }
    return true;
  }

  /// Validates whether [path] is a complete winning Hamiltonian path for [level].
  static bool isValidFullSolution(PuzzleLevel level, List<GridCoord> path) {
    if (!hasValidBoardLayout(level) || path.length != level.totalCells) {
      return false;
    }
    if (!isValidPrefix(level, path)) {
      return false;
    }
    return path.last == level.endCoord;
  }

  /// Attempts to complete [prefix] into a full valid Hamiltonian solution.
  ///
  /// Respects [maxNodes] (defaulting to [recommendedMaxNodesForLevel]) so even
  /// adversarial `6x6`/`7x7` partial states return quickly without hanging.
  static SolverResult solveFromPrefix(
    PuzzleLevel level,
    List<GridCoord> prefix, {
    int? maxNodes,
  }) {
    final effectiveMaxNodes = maxNodes ?? recommendedMaxNodesForLevel(level);
    if (!isValidPrefix(level, prefix)) {
      return const SolverResult(
        solution: null,
        nodesVisited: 0,
        hitBudget: false,
      );
    }

    final totalCells = level.totalCells;
    if (prefix.length == totalCells) {
      if (prefix.last == level.endCoord) {
        return SolverResult(
          solution: List<GridCoord>.unmodifiable(prefix),
          nodesVisited: 0,
          hitBudget: false,
        );
      }
      return const SolverResult(
        solution: null,
        nodesVisited: 0,
        hitBudget: false,
      );
    }

    // If we already landed on the final checkpoint with cells remaining,
    // no further extension is legal.
    if (prefix.last == level.endCoord) {
      return const SolverResult(
        solution: null,
        nodesVisited: 0,
        hitBudget: false,
      );
    }

    final runner = _SolverRunner(level: level, maxNodes: effectiveMaxNodes);
    return runner.solve(prefix);
  }

  /// Counts distinct full valid solutions up to [limit], reporting whether the
  /// [maxNodes] search budget was hit.
  static SolutionCountResult countSolutionsDetailed(
    PuzzleLevel level, {
    int limit = 2,
    int? maxNodes,
  }) {
    final effectiveMaxNodes = maxNodes ?? recommendedMaxNodesForLevel(level);
    if (limit <= 0 || !hasValidBoardLayout(level)) {
      return const SolutionCountResult(
        count: 0,
        nodesVisited: 0,
        hitBudget: false,
      );
    }
    final runner = _SolverRunner(level: level, maxNodes: effectiveMaxNodes);
    return runner.countAllDetailed(limit);
  }

  /// Counts distinct full valid solutions up to [limit].
  static int countSolutions(
    PuzzleLevel level, {
    int limit = 2,
    int? maxNodes,
  }) {
    return countSolutionsDetailed(
      level,
      limit: limit,
      maxNodes: maxNodes,
    ).count;
  }
}

class _SolverRunner {
  _SolverRunner({
    required this.level,
    required this.maxNodes,
  })  : rows = level.rows,
        cols = level.cols,
        totalCells = level.totalCells,
        maxNumber = level.maxNumber,
        endCell = level.endCoord.toIndex(level.cols),
        checkpointAt = Int32List(level.totalCells),
        checkpointCell = Int32List(level.maxNumber + 1),
        visited = Uint8List(level.totalCells),
        path = Int32List(level.totalCells),
        bfsQueue = Int32List(level.totalCells),
        bfsStamp = Int32List(level.totalCells),
        neighbors = List<List<int>>.generate(level.totalCells, (index) {
          final r = index ~/ level.cols;
          final c = index % level.cols;
          final list = <int>[];
          if (r > 0) list.add((r - 1) * level.cols + c);
          if (c + 1 < level.cols) list.add(r * level.cols + (c + 1));
          if (r + 1 < level.rows) list.add((r + 1) * level.cols + c);
          if (c > 0) list.add(r * level.cols + (c - 1));
          return list;
        }, growable: false) {
    for (final entry in level.checkpoints.entries) {
      final idx = entry.key.toIndex(cols);
      checkpointAt[idx] = entry.value;
      checkpointCell[entry.value] = idx;
    }
  }

  static const int _maxStamp = 0x7FFFFFFE;

  final PuzzleLevel level;
  final int maxNodes;
  final int rows;
  final int cols;
  final int totalCells;
  final int maxNumber;
  final int endCell;

  final Int32List checkpointAt;
  final Int32List checkpointCell;
  final Uint8List visited;
  final Int32List path;
  final Int32List bfsQueue;
  final Int32List bfsStamp;
  final List<List<int>> neighbors;

  int _stampCounter = 0;
  int _nodesVisited = 0;
  bool _hitBudget = false;
  int _solutionsFound = 0;
  int _solutionLimit = 1;
  List<GridCoord>? _firstSolution;

  SolverResult solve(List<GridCoord> prefix) {
    _solutionLimit = 1;
    final initHighest = _seedPrefix(prefix);
    if (!_passesParityCheck(
      curr: path[prefix.length - 1],
      remaining: totalCells - prefix.length,
    )) {
      return const SolverResult(
        solution: null,
        nodesVisited: 0,
        hitBudget: false,
      );
    }

    _dfs(
      curr: path[prefix.length - 1],
      depth: prefix.length,
      nextExpected: initHighest + 1,
    );

    return SolverResult(
      solution: _firstSolution,
      nodesVisited: _nodesVisited,
      hitBudget: _hitBudget,
    );
  }

  SolutionCountResult countAllDetailed(int limit) {
    _solutionLimit = limit;
    final start = <GridCoord>[level.startCoord];
    final initHighest = _seedPrefix(start);
    if (!_passesParityCheck(
      curr: path[0],
      remaining: totalCells - 1,
    )) {
      return const SolutionCountResult(
        count: 0,
        nodesVisited: 0,
        hitBudget: false,
      );
    }

    _dfs(
      curr: path[0],
      depth: 1,
      nextExpected: initHighest + 1,
    );
    return SolutionCountResult(
      count: _solutionsFound,
      nodesVisited: _nodesVisited,
      hitBudget: _hitBudget,
    );
  }

  int _seedPrefix(List<GridCoord> prefix) {
    var highestCp = 0;
    for (var i = 0; i < prefix.length; i++) {
      final idx = prefix[i].toIndex(cols);
      visited[idx] = 1;
      path[i] = idx;
      final cp = checkpointAt[idx];
      if (cp > highestCp) {
        highestCp = cp;
      }
    }
    return highestCp;
  }

  /// Checkerboard parity invariant:
  /// Every orthogonal step flips `(row + col) % 2`.
  bool _passesParityCheck({required int curr, required int remaining}) {
    final currParity = ((curr ~/ cols) + (curr % cols)) & 1;
    final endParity = ((endCell ~/ cols) + (endCell % cols)) & 1;
    if (((currParity + remaining) & 1) != endParity) {
      return false;
    }

    var needOpposite = (remaining + 1) >> 1;
    var needSame = remaining >> 1;
    for (var i = 0; i < totalCells; i++) {
      if (visited[i] == 0) {
        final p = ((i ~/ cols) + (i % cols)) & 1;
        if (p == currParity) {
          needSame--;
        } else {
          needOpposite--;
        }
      }
    }
    return needSame == 0 && needOpposite == 0;
  }

  bool _isNeighbor(int a, int b) {
    final list = neighbors[a];
    for (var i = 0; i < list.length; i++) {
      if (list[i] == b) return true;
    }
    return false;
  }

  bool _isLegalMove(int next, int depth, int nextExpected) {
    if (visited[next] != 0) {
      return false;
    }
    final cp = checkpointAt[next];
    if (cp != 0) {
      if (cp != nextExpected) {
        return false;
      }
      if (cp == maxNumber && depth + 1 != totalCells) {
        return false;
      }
    }
    return true;
  }

  int _unvisitedDegree(int cell) {
    var deg = 0;
    final list = neighbors[cell];
    for (var i = 0; i < list.length; i++) {
      if (visited[list[i]] == 0) {
        deg++;
      }
    }
    return deg;
  }

  /// Checks connectivity of all unvisited cells without passing back through
  /// [curr], and identifies dead-ends or a unique forced next cell.
  ///
  /// Returns:
  /// - `-2` when the state is provably unsolvable (prune!).
  /// - `-1` when solvable with no single forced neighbor.
  /// - `>= 0` when [curr] is mathematically forced to step into that cell next.
  int _pruneAndFindForced(int curr, int remaining) {
    // 1. Connectivity BFS seeded from a SINGLE unvisited neighbor of [curr].
    // All remaining unvisited cells must form one connected component in G[U]
    // (since curr is already visited and cannot be re-entered as a bridge).
    var seed = -1;
    final currNeighbors = neighbors[curr];
    for (var i = 0; i < currNeighbors.length; i++) {
      final nb = currNeighbors[i];
      if (visited[nb] == 0) {
        seed = nb;
        break;
      }
    }
    if (seed == -1) {
      return -2;
    }

    if (_stampCounter >= _maxStamp) {
      bfsStamp.fillRange(0, totalCells, 0);
      _stampCounter = 0;
    }
    final stamp = ++_stampCounter;

    var qHead = 0;
    var qTail = 0;
    bfsStamp[seed] = stamp;
    bfsQueue[qTail++] = seed;

    var reachable = 0;
    while (qHead < qTail) {
      final u = bfsQueue[qHead++];
      reachable++;
      final nbs = neighbors[u];
      for (var i = 0; i < nbs.length; i++) {
        final v = nbs[i];
        if (visited[v] == 0 && bfsStamp[v] != stamp) {
          bfsStamp[v] = stamp;
          bfsQueue[qTail++] = v;
        }
      }
    }

    if (reachable != remaining) {
      return -2;
    }

    // 2. Exact degree-0 & forced-degree-1 pruning.
    var forcedCell = -1;
    for (var u = 0; u < totalCells; u++) {
      if (visited[u] != 0) continue;

      final deg = _unvisitedDegree(u);
      if (u == endCell) {
        // When more than 1 cell remains, endCell must be entered from an
        // unvisited cell later, so it needs at least 1 unvisited neighbor.
        if (remaining > 1 && deg == 0) {
          return -2;
        }
        continue;
      }

      if (deg == 0) {
        return -2;
      }
      if (deg == 1) {
        if (!_isNeighbor(curr, u)) {
          // Non-end unvisited cell not adjacent to head has <= 1 unvisited
          // neighbor -> cannot both enter and exit it.
          return -2;
        }
        if (forcedCell != -1) {
          // Two distinct cells both require being the immediate next step.
          return -2;
        }
        forcedCell = u;
      }
    }

    return forcedCell;
  }

  void _dfs({
    required int curr,
    required int depth,
    required int nextExpected,
  }) {
    if (_solutionsFound >= _solutionLimit || _hitBudget) {
      return;
    }

    _nodesVisited++;
    if (_nodesVisited > maxNodes) {
      _hitBudget = true;
      return;
    }

    final remaining = totalCells - depth;
    if (remaining == 0) {
      if (curr == endCell && nextExpected == maxNumber + 1) {
        _solutionsFound++;
        _firstSolution ??= List<GridCoord>.generate(
          totalCells,
          (i) => GridCoord.fromIndex(path[i], cols),
          growable: false,
        );
      }
      return;
    }

    // Fast path for the very last step.
    if (remaining == 1) {
      if (_isNeighbor(curr, endCell) &&
          _isLegalMove(endCell, depth, nextExpected)) {
        visited[endCell] = 1;
        path[depth] = endCell;
        _solutionsFound++;
        _firstSolution ??= List<GridCoord>.generate(
          totalCells,
          (i) => GridCoord.fromIndex(path[i], cols),
          growable: false,
        );
        visited[endCell] = 0;
      }
      return;
    }

    final forced = _pruneAndFindForced(curr, remaining);
    if (forced == -2) {
      return;
    }

    if (forced >= 0) {
      if (!_isLegalMove(forced, depth, nextExpected)) {
        return;
      }
      final cp = checkpointAt[forced];
      final nextExp = cp == nextExpected ? nextExpected + 1 : nextExpected;
      visited[forced] = 1;
      path[depth] = forced;
      _dfs(curr: forced, depth: depth + 1, nextExpected: nextExp);
      visited[forced] = 0;
      return;
    }

    // Collect legal neighbors and order with Warnsdorff (lowest unvisited degree
    // first, breaking ties toward the next required checkpoint).
    final currNeighbors = neighbors[curr];
    final targetCell = checkpointCell[nextExpected];
    final targetR = targetCell ~/ cols;
    final targetC = targetCell % cols;

    // Max 4 orthogonal neighbors -> lightweight fixed-size insertion sort.
    final candCells = Int32List(4);
    final candScores = Int32List(4);
    var candCount = 0;

    for (var i = 0; i < currNeighbors.length; i++) {
      final nb = currNeighbors[i];
      if (!_isLegalMove(nb, depth, nextExpected)) {
        continue;
      }
      final deg = _unvisitedDegree(nb);
      final dist =
          ((nb ~/ cols) - targetR).abs() + ((nb % cols) - targetC).abs();
      // Prioritize lower degree; break ties by closer Manhattan distance to next checkpoint.
      final score = (deg << 8) + dist;

      var pos = candCount;
      while (pos > 0 && candScores[pos - 1] > score) {
        candScores[pos] = candScores[pos - 1];
        candCells[pos] = candCells[pos - 1];
        pos--;
      }
      candScores[pos] = score;
      candCells[pos] = nb;
      candCount++;
    }

    for (var i = 0; i < candCount; i++) {
      final next = candCells[i];
      final cp = checkpointAt[next];
      final nextExp = cp == nextExpected ? nextExpected + 1 : nextExpected;
      visited[next] = 1;
      path[depth] = next;
      _dfs(curr: next, depth: depth + 1, nextExpected: nextExp);
      visited[next] = 0;
      if (_solutionsFound >= _solutionLimit || _hitBudget) {
        return;
      }
    }
  }
}
