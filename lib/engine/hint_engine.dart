import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../models/puzzle_models.dart';
import 'hamiltonian_solver.dart';

/// Computes smart, player-respecting hints for Nokto (`2x2` through `7x7`).
///
/// Strategy:
/// 1. O(n) fast path when [currentPath] matches a prefix of [PuzzleLevel.canonicalSolution].
/// 2. Solves from [currentPath] via [HamiltonianSolver] so creative alternate routes
///    are respected rather than forced back onto the canonical path.
/// 3. If [currentPath] is a dead-end, finds the longest solvable prefix via
///    binary search with a budget-aware downward scan fallback while capping
///    total node visits across all probes so even adversarial `6x6`/`7x7` boards
///    return within milliseconds and always fall back safely to [PuzzleLevel.canonicalSolution].
class HintEngine {
  const HintEngine._();

  static HintSuggestion computeHint(
    PuzzleLevel level,
    List<GridCoord> currentPath, {
    int maxSteps = 3,
    int? maxNodes,
  }) {
    final clampedMaxSteps = maxSteps < 1 ? 1 : maxSteps;
    final perProbeBudget =
        maxNodes ?? HamiltonianSolver.recommendedMaxNodesForLevel(level);
    var totalBudgetRemaining = maxNodes != null
        ? math.max(maxNodes * 8, 64)
        : (level.totalCells > 25 ? 120000 : 300000);

    final canonical = level.canonicalSolution;
    final hasValidCanonical = canonical.isNotEmpty &&
        HamiltonianSolver.isValidFullSolution(level, canonical);

    // Already solved.
    if (HamiltonianSolver.isValidFullSolution(level, currentPath)) {
      return HintSuggestion(
        requiresRewind: false,
        rewindToIndex: currentPath.length - 1,
        suggestedNextCells: const <GridCoord>[],
        fullSolutionFromPrefix: currentPath,
        isFromCanonical: hasValidCanonical && listEquals(currentPath, canonical),
      );
    }

    SolverResult runBoundedSolve(List<GridCoord> prefix) {
      if (totalBudgetRemaining <= 0) {
        return const SolverResult(
          solution: null,
          nodesVisited: 0,
          hitBudget: true,
        );
      }
      final probeLimit = math.min(perProbeBudget, totalBudgetRemaining);
      final res = HamiltonianSolver.solveFromPrefix(
        level,
        prefix,
        maxNodes: probeLimit,
      );
      totalBudgetRemaining -= res.nodesVisited;
      return res;
    }

    // Resolve a verified fallback base solution (canonical when present, else solver).
    List<GridCoord>? baseSolution = hasValidCanonical ? canonical : null;
    if (baseSolution == null && HamiltonianSolver.hasValidBoardLayout(level)) {
      final solvedBase = runBoundedSolve(<GridCoord>[level.startCoord]);
      baseSolution = solvedBase.solution;
    }

    // Defensive fallback for an empty path.
    if (currentPath.isEmpty) {
      if (baseSolution == null) {
        return HintSuggestion(
          requiresRewind: false,
          rewindToIndex: 0,
          suggestedNextCells: const <GridCoord>[],
          isFromCanonical: false,
        );
      }
      return HintSuggestion(
        requiresRewind: false,
        rewindToIndex: 0,
        suggestedNextCells: _safeSlice(baseSolution, 0, clampedMaxSteps),
        fullSolutionFromPrefix: baseSolution,
        isFromCanonical: identical(baseSolution, canonical),
      );
    }

    // 1. O(n) fast path: currentPath is a prefix of the base/canonical solution.
    final baseMatchLen = baseSolution == null
        ? 0
        : _longestCommonPrefixLength(currentPath, baseSolution);
    if (baseSolution != null && baseMatchLen == currentPath.length) {
      return HintSuggestion(
        requiresRewind: false,
        rewindToIndex: currentPath.length - 1,
        suggestedNextCells:
            _safeSlice(baseSolution, currentPath.length, clampedMaxSteps),
        fullSolutionFromPrefix: baseSolution,
        isFromCanonical: identical(baseSolution, canonical),
      );
    }

    // 2. Check if the player's creative alternate route is still solvable.
    if (HamiltonianSolver.isValidPrefix(level, currentPath) &&
        currentPath.last != level.endCoord) {
      final solved = runBoundedSolve(currentPath);
      if (solved.isSolved) {
        final full = solved.solution!;
        return HintSuggestion(
          requiresRewind: false,
          rewindToIndex: currentPath.length - 1,
          suggestedNextCells:
              _safeSlice(full, currentPath.length, clampedMaxSteps),
          fullSolutionFromPrefix: full,
          isFromCanonical: false,
        );
      }
    }

    // If no base solution exists at all (malformed/unsolvable level), fail safely.
    if (baseSolution == null) {
      return HintSuggestion(
        requiresRewind: false,
        rewindToIndex: currentPath.length - 1,
        suggestedNextCells: const <GridCoord>[],
        isFromCanonical: false,
      );
    }

    // 3. Path does not even start at startCoord -> suggest restarting from startCoord.
    if (baseMatchLen == 0) {
      return HintSuggestion(
        requiresRewind: true,
        rewindToIndex: 0,
        suggestedNextCells: _safeSlice(baseSolution, 0, clampedMaxSteps),
        fullSolutionFromPrefix: baseSolution,
        isFromCanonical: identical(baseSolution, canonical),
      );
    }

    // 4. Dead-end: find the longest solvable prefix via binary search, with a
    // budget-aware downward fallback if a mid-point hits maxNodes (since shorter
    // prefixes have larger search trees and may time out while longer solvable
    // prefixes still fit within budget).
    var loLen = baseMatchLen;
    var loSolution = baseSolution;
    var hiLen = currentPath.length - 1;

    while (loLen < hiLen && totalBudgetRemaining > 0) {
      final mid = (loLen + hiLen + 1) >> 1;
      final attempt = runBoundedSolve(currentPath.sublist(0, mid));
      if (attempt.isSolved) {
        loLen = mid;
        loSolution = attempt.solution!;
      } else if (!attempt.hitBudget) {
        // Proven unsolvable: all longer prefixes are also provably unsolvable.
        hiLen = mid - 1;
      } else {
        // Indeterminate under budget: scan downward from hiLen while budget remains.
        for (var k = hiLen; k > loLen && totalBudgetRemaining > 0; k--) {
          if (k == mid) continue;
          final probe = runBoundedSolve(currentPath.sublist(0, k));
          if (probe.isSolved) {
            loLen = k;
            loSolution = probe.solution!;
            break;
          }
        }
        break;
      }
    }

    final rewindToIndex = loLen - 1;
    return HintSuggestion(
      requiresRewind: true,
      rewindToIndex: rewindToIndex,
      suggestedNextCells: _safeSlice(loSolution, loLen, clampedMaxSteps),
      fullSolutionFromPrefix: loSolution,
      isFromCanonical: hasValidCanonical &&
          (identical(loSolution, canonical) ||
              listEquals(loSolution, canonical)),
    );
  }

  static List<GridCoord> _safeSlice(
    List<GridCoord> source,
    int start,
    int maxCount,
  ) {
    if (start < 0 || start >= source.length || maxCount <= 0) {
      return const <GridCoord>[];
    }
    final available = source.length - start;
    final take = maxCount < available ? maxCount : available;
    return source.sublist(start, start + take);
  }

  static int _longestCommonPrefixLength(
    List<GridCoord> a,
    List<GridCoord> b,
  ) {
    final limit = math.min(a.length, b.length);
    var i = 0;
    while (i < limit && a[i] == b[i]) {
      i++;
    }
    return i;
  }
}
